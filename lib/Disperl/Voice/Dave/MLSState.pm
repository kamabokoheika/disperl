package Disperl::Voice::Dave::MLSState;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Digest::SHA qw(sha256 hmac_sha256);
use Disperl::UInt64 qw(u64_inc);

use Disperl::Voice::Dave::TLS qw(tls_u8 tls_u16 tls_u32 tls_u64 tls_opaqueV
                                 tls_varint Reader);
use Disperl::Voice::Dave::MLS qw(
    MLS_VERSION CIPHER_SUITE
    encode_leaf_node decode_leaf_node leaf_node_tbs
    encode_key_package decode_key_package key_package_tbs verify_key_package
    encode_group_context decode_group_context
    encode_sender decode_sender
    encode_proposal decode_proposal
    encode_commit decode_commit
    encode_framed_content decode_framed_content framed_content_tbs
    encode_framed_content_auth_data
    encode_public_message decode_public_message encode_mls_message
    encode_welcome decode_welcome
    encode_group_info decode_group_info group_info_tbs
    encode_group_secrets decode_group_secrets
    encode_extension decode_extensions encode_extensions
    make_key_package_ref make_proposal_ref
    sign_with_label verify_with_label encrypt_context ref_hash
    user_id_identity identity_user_id
);
use Disperl::Voice::Dave::MLSTree qw(
    tree_node_count tree_capacity node_level parent_index direct_path copath
    tree_root_hash
);
use Disperl::Voice::Dave::KeySchedule qw(
    key_schedule_next key_schedule_from_joiner initial_key_schedule
    confirmation_tag media_key_base_secret sender_ratchet_key welcome_keys
);
use Disperl::Voice::Dave::Hpke qw(hpke_seal hpke_open hpke_derive_keypair);
use Disperl::Voice::Dave::AesGcm qw(aes128_gcm_encrypt_oneshot aes128_gcm_decrypt_oneshot);
use Disperl::Voice::Dave::P256 qw(p256_uncompress p256_valid_public p256_pubkey
                                  p256_serialize);
use Disperl::Voice::Dave::Hkdf qw(derive_secret);
use Disperl::Voice::Dave::Util qw(random_bytes);

# MLS のグループ状態（DAVE 用サブセット）。
#
# ノードは index => { leaf => LeafNode } または { parent => ParentNode }。
# 葉は偶数 index、空のノードは存在しない（undef 扱い）。

my $ZERO32 = "\x00" x 32;

sub new {
    my ($class, %args) = @_;
    my $self = bless {
        user_id       => $args{user_id},
        signing_key   => $args{signing_key},        # 秘密鍵（hex 64）
        signature_pub => $args{signature_pub},      # 0x04||X||Y
        hpke_priv     => $args{hpke_priv},           # 秘密鍵（hex 64）
        hpke_pub      => $args{hpke_pub},            # 0x04||X||Y
        leaf_priv     => $args{hpke_priv},           # 現在の葉の HPKE 秘密鍵
        leaf_pub      => $args{hpke_pub},            # 現在の葉の HPKE 公開鍵
        priv_keys     => {},                         # node index => 秘密鍵（hex）
        last_added_nodes => [],                      # 直近の add で増えた葉のノード番号
        group_id      => $args{group_id} // '',
        epoch         => 0,
        leaf_count    => 1,
        nodes         => {},
        self_index    => 0,
        init_secret   => $ZERO32,
        epoch_secret  => '',
        exporter_secret => '',
        tree_hash     => '',
        confirmed_transcript_hash => '',
        interim_transcript_hash   => '',
        external_sender => undef,
        members       => {},
        key_packages  => {},        # user_id => 解釈済み KeyPackage
    }, $class;
    return $self;
}

sub epoch             { $_[0]->{epoch} }
sub self_index        { $_[0]->{self_index} }
sub leaf_count        { $_[0]->{leaf_count} }
sub group_id          { $_[0]->{group_id} }
sub tree_hash         { $_[0]->{tree_hash} }
sub exporter_secret   { $_[0]->{exporter_secret} }
sub confirmed_transcript_hash { $_[0]->{confirmed_transcript_hash} }
sub interim_transcript_hash   { $_[0]->{interim_transcript_hash} }
sub node { $_[0]->{nodes}{ $_[1] } }
sub external_sender { $_[0]->{external_sender} }
sub epoch_authenticator { ($_[0]->{key_schedule} || {})->{epoch_authenticator} }
sub init_secret { $_[0]->{init_secret} }

# ---------------------------------------------------------------- 外部送信者

# opaque SignaturePublicKey<V> || Credential
sub set_external_sender {
    my ($self, $bytes) = @_;
    my $r = Reader->new($bytes);
    my $sig_key = $r->reader_opaqueV;
    my $cred_type = $r->reader_u16;
    my $identity = $r->reader_opaqueV;

    $self->{external_sender} = {
        signature_key => $sig_key,
        credential    => { type => $cred_type, identity => $identity },
        raw           => $bytes,
    };
    return 1;
}

# ---------------------------------------------------------------- KeyPackage

sub _self_leaf_node {
    my ($self, %o) = @_;
    return {
        encryption_key   => $self->{hpke_pub},
        signature_key    => $self->{signature_pub},
        credential       => { identity => user_id_identity($self->{user_id}) },
        # libdave/davey と同じ値に揃える（extensions / proposals は空）
        capabilities     => $o{capabilities} // {
            versions      => [1],
            cipher_suites => [2],
            extensions    => [],
            proposals     => [],
            credentials   => [1],
        },
        leaf_node_source => 1,     # key_package
        lifetime         => { not_before => 0, not_after => '18446744073709551615' },
        extensions       => [],
    };
}

# LeafNode 自身の署名を付ける（encode_leaf_node は署名が無いと鍵を要求するため）
sub _sign_leaf {
    my ($self, $leaf) = @_;
    $leaf->{signature} = sign_with_label($self->{signing_key}, 'LeafNodeTBS',
                                         leaf_node_tbs($leaf));
    return $leaf;
}

# 自分の KeyPackage を作る（署名付き）。$user_id を渡すとその identity で作る。
sub create_key_package {
    my ($self, %args) = @_;

    my $leaf = $self->_self_leaf_node(capabilities => $args{capabilities});
    $leaf->{credential} = { identity => user_id_identity($args{user_id}) }
        if defined $args{user_id};
    $self->_sign_leaf($leaf);

    # RFC 9420 §10.1: init_key は leaf_node.encryption_key と別の鍵ペアを使う
    my $init_priv = hpke_derive_keypair(random_bytes(32));
    my $init_pub  = p256_serialize(p256_pubkey($init_priv));
    $self->{init_priv} = $init_priv;
    $self->{init_pub}  = $init_pub;

    my $kp = {
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        init_key     => $init_pub,
        leaf_node    => $leaf,
        extensions   => [],
        signing_key  => $self->{signing_key},
    };
    my $bytes = encode_key_package($kp);
    $self->{last_key_package} = $bytes;
    return $bytes;
}

sub key_package_ref { return make_key_package_ref($_[1]) }

# ---------------------------------------------------------------- GroupContext

# グループ拡張。DAVE は external_senders (type 5) を 1 つだけ要求する。
# data = ExternalSender<V>（op 25 で受け取った生バイトをそのまま入れる）
sub _group_extensions {
    my ($self) = @_;
    my $raw = $self->{external_sender} && $self->{external_sender}{raw};
    return [] unless defined $raw && length $raw;
    return [ { type => 5, data => tls_opaqueV($raw) } ];
}

sub _group_context_bytes {
    my ($self) = @_;
    return encode_group_context({
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        group_id     => $self->{group_id},
        epoch        => $self->{epoch},
        tree_hash    => $self->{tree_hash},
        confirmed_transcript_hash => $self->{confirmed_transcript_hash} // '',
        extensions   => $self->_group_extensions,
    });
}

sub _update_tree_hash {
    my ($self) = @_;
    my $node_count = tree_node_count($self->{leaf_count});
    # 根は配列の末尾ではなく (node_count-1)/2（末尾は右端の葉）。
    # （MLSTree::tree_root_hash は root=node_count-1 を使っており 1 葉以外で誤る）
    my $root = int(($node_count - 1) / 2);
    $self->{tree_hash} = $self->_subtree_hash($root);
    return $self->{tree_hash};
}

sub _apply_key_schedule {
    my ($self, $ks) = @_;
    $self->{epoch_secret}    = $ks->{epoch_secret};
    $self->{exporter_secret} = $ks->{exporter_secret};
    $self->{init_secret}     = $ks->{init_secret};
    $self->{key_schedule}    = $ks;
    return 1;
}

# ---------------------------------------------------------------- UpdatePath

# path_secret からノードの HPKE 鍵と署名鍵を導出する（RFC 9420 §7.5）。
#   node_secret = DeriveSecret(path_secret, "node")
sub _node_keys_from_path {
    my ($path_secret) = @_;
    my $node_secret = derive_secret($path_secret, 'node');
    my $priv = hpke_derive_keypair($node_secret);
    return ($priv, p256_serialize(p256_pubkey($priv)),
            sha256($node_secret));
}

# path_secret[0] は filtered direct path の最初の親、path_secret[n] = Derive(..., "path")
sub _derive_path_secrets {
    my ($self, $leaf_secret, $count) = @_;    # 要素数は $count + 1（最後が commit_secret）
    my @secrets;
    my $secret = $leaf_secret;
    for my $i (0 .. $count) {
        push @secrets, $secret;
        $secret = derive_secret($secret, 'path');
    }
    return \@secrets;
}

# ノード $idx の copath 側の resolution（§7.5: この commit で追加した葉は除く）。
sub _copath_resolution {
    my ($self, $idx) = @_;
    my $node_count = tree_node_count($self->{leaf_count});
    my $leaf_idx = $self->{self_index} * 2;    # direct_path/copath はノード番号
    my $dp = direct_path($leaf_idx, $node_count);
    my $cp = copath($leaf_idx, $node_count);
    my %new = map { $_ * 2 => 1 } @{ $self->{last_added_nodes} || [] };
    for my $i (0 .. $#$dp) {
        next unless $dp->[$i] == $idx;
        return [ grep { !$new{$_} } $self->_resolution($cp->[$i]) ];
    }
    die "copath resolution: node $idx is not on our direct path\n";
}

# 送信者の direct path 上で、$self の葉が属する copath 側の位置。
# EncryptedPathSecret[i] は copath[i] の resolution に届く。
sub _copath_position_for {
    my ($self, $sender_index) = @_;
    my $node_count = tree_node_count($self->{leaf_count});
    my $leaf = $self->{self_index} * 2;
    my $sender_leaf = $sender_index * 2;
    my $cp = copath($sender_index * 2, $node_count);
    for my $i (0 .. $#$cp) {
        my $level = node_level($cp->[$i]);
        my $mask  = (1 << ($level + 1)) - 1;
        next unless ($leaf & ~$mask) == ($cp->[$i] & ~$mask);
        next if $leaf == $sender_leaf;
        return $i;
    }
    die "no copath entry found for self\n";
}

# 葉を根方向に辿り、$anc がその祖先なら真。
# filtered direct path 上の最初の祖先が LCA（§12.4.3.1 の path_secret 用）。

# UpdatePath を生成する（Add 適用後のツリーに対して呼ぶ）。
# path secret の HPKE 封入は provisional GroupContext が必要なので _seal_update_path で行う。
# 戻り値: ($path, $secrets, $peers, $filtered_nodes, $commit_secret)
#   $peers->[k] = filtered direct path の k 番目に封をする相手ノード
sub _build_update_path {
    my ($self) = @_;

    my $node_count = tree_node_count($self->{leaf_count});
    my $leaf_idx   = $self->{self_index} * 2;
    my $dp = direct_path($leaf_idx, $node_count);
    my $cp = copath($leaf_idx, $node_count);
    die "create_commit: empty direct path\n" unless @$dp;

    # filtered direct path（copath 側の resolution が空のノードは含めない）
    my @keep = grep { @{ $self->_resolution_list($cp->[$_]) } } 0 .. $#$dp;
    die "create_commit: empty filtered direct path\n" unless @keep;
    my %kept = map { $keep[$_] => 1 } 0 .. $#keep;

    # direct path は一旦 blank にする（§7.5 step 1）
    for my $i (0 .. $#$dp) {
        next if $kept{$i};
        delete $self->{nodes}{ $dp->[$i] };
        delete $self->{priv_keys}{ $dp->[$i] };
    }

    # path_secret[0] は filtered direct path の最初の親。葉の鍵は別途 fresh。
    my $secret_seed = sha256(random_bytes(32));
    my $secrets = $self->_derive_path_secrets($secret_seed, scalar @keep);

    for my $k (0 .. $#keep) {
        my ($priv, $pub) = _node_keys_from_path($secrets->[$k]);
        my $idx = $dp->[ $keep[$k] ];
        $self->{nodes}{$idx} = { parent => {
            encryption_key  => $pub,
            parent_hash     => '',
            unmerged_leaves => [],
        } };
        $self->{priv_keys}{$idx} = $priv;
    }

    # parent_hash は鍵確定後に根から葉へ計算する
    my ($hashes, undef, $leaf_parent_hash) = $self->_parent_hashes($self->{self_index});
    for my $k (0 .. $#keep) {
        my $idx = $dp->[ $keep[$k] ];
        $self->{nodes}{$idx}{parent}{parent_hash} = $hashes->{$idx} // '';
    }

    # 自分の葉を新しい鍵で更新する（source=3 なので group_id/leaf_index が入る）
    my ($leaf_priv, $leaf_pub) = _node_keys_from_path(sha256(random_bytes(32)));
    my $leaf_node = { %{ $self->{nodes}{$leaf_idx}{leaf} } };
    $leaf_node->{encryption_key}   = $leaf_pub;
    $leaf_node->{leaf_node_source} = 3;    # commit
    $leaf_node->{parent_hash}      = $leaf_parent_hash;
    $leaf_node->{group_id}         = $self->{group_id};
    $leaf_node->{leaf_index}       = $self->{self_index};
    delete $leaf_node->{lifetime};
    $leaf_node->{signature} = sign_with_label(
        $self->{signing_key}, 'LeafNodeTBS', leaf_node_tbs($leaf_node));

    $self->{nodes}{$leaf_idx} = { leaf => $leaf_node };
    $self->{priv_keys}{$leaf_idx} = $leaf_priv;
    $self->{leaf_priv} = $leaf_priv;
    $self->{leaf_pub}  = $leaf_pub;

    # tree_hash は path 適用後のツリーで確定する
    $self->_update_tree_hash;

    my (@nodes, @peers, @filtered);
    for my $k (0 .. $#keep) {
        my $idx = $dp->[ $keep[$k] ];
        my $parent = $self->{nodes}{$idx}{parent};
        push @filtered, $idx;
        push @peers, [ @{ $self->_copath_resolution($idx) } ];
        push @nodes, {
            encryption_key        => $parent->{encryption_key},
            encrypted_path_secret => [],               # _seal_update_path で埋める
        };
    }

    return ({ leaf_node => $leaf_node, nodes => \@nodes },
            $secrets, \@peers, \@filtered, $secrets->[-1]);
}

# path secret を HPKE で封じる。
# label は "UpdatePathNode"、context は provisional GroupContext（§7.6, §12.4.1）。
sub _seal_update_path {
    my ($self, $path, $secrets, $peers, $ctx_bytes) = @_;

    my $info = encrypt_context('UpdatePathNode', $ctx_bytes // '');
    for my $k (0 .. $#{ $path->{nodes} }) {
        my @cts;
        for my $peer (@{ $peers->[$k] }) {
            my $pk = $self->_node_encryption_key($peer) // next;    # blank は飛ばす
            my ($kem, $ct) = hpke_seal(p256_uncompress($pk), $secrets->[$k],
                                       $info, '');
            push @cts, { kem_output => $kem, ciphertext => $ct };
        }
        $path->{nodes}[$k]{encrypted_path_secret} = \@cts;
    }
    return $path;
}

# 受信した UpdatePath を適用して commit_secret（root path secret の次）を返す。
# path secret の復号には provisional GroupContext（confirmed は旧 epoch）を使う。
sub _apply_update_path {
    my ($self, $path, $sender_index) = @_;

    my $node_count = tree_node_count($self->{leaf_count});
    my $dp = direct_path($sender_index * 2, $node_count);
    my $cp = copath($sender_index * 2, $node_count);
    die "commit path has no nodes\n" unless @$dp;

    my @keep = grep { @{ $self->_resolution_list($cp->[$_]) } } 0 .. $#$dp;
    die "commit path node count mismatch (" . scalar(@{ $path->{nodes} // [] })
      . " vs " . scalar(@keep) . ")\n"
        unless @{ $path->{nodes} // [] } == @keep;
    my %kept = map { $keep[$_] => 1 } 0 .. $#keep;

    # 直接経路のうち filtered でないノードは blank（§7.5 step 1）
    for my $i (0 .. $#$dp) {
        next if $kept{$i};
        delete $self->{nodes}{ $dp->[$i] };
        delete $self->{priv_keys}{ $dp->[$i] };
    }

    # 公開鍵をマージする（unmerged_leaves は空、parent_hash は後で計算）
    for my $k (0 .. $#keep) {
        my $idx = $dp->[ $keep[$k] ];
        $self->{nodes}{$idx} = { parent => {
            encryption_key  => $path->{nodes}[$k]{encryption_key},
            parent_hash     => '',
            unmerged_leaves => [],
        } };
    }

    # 送信者の葉を差し替える（署名を検証。group_id / leaf_index はコンテキストから補う）
    my $leaf = $path->{leaf_node} // die "commit path has no leaf node\n";
    my $sig_pub = p256_uncompress($leaf->{signature_key});
    my $leaf_tbs = leaf_node_tbs({
        %$leaf,
        group_id   => $self->{group_id},
        leaf_index => $sender_index,
    });
    die "commit path leaf signature invalid\n"
        unless verify_with_label($sig_pub, 'LeafNodeTBS',
                                 $leaf_tbs, $leaf->{signature});
    $self->{nodes}{ $sender_index * 2 } = { leaf => $leaf };

    # parent_hash を計算し、葉の parent_hash を検証する（§7.5 step 3）
    my ($hashes, undef, $leaf_parent_hash) = $self->_parent_hashes($sender_index);
    for my $k (0 .. $#keep) {
        my $idx = $dp->[ $keep[$k] ];
        $self->{nodes}{$idx}{parent}{parent_hash} = $hashes->{$idx} // '';
    }
    die "commit path leaf parent_hash mismatch\n"
        unless ($leaf->{parent_hash} // '') eq $leaf_parent_hash;

    $self->_update_tree_hash;

    # provisional GroupContext（epoch は新、confirmed は旧のまま）
    my $ctx = encode_group_context({
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        group_id     => $self->{group_id},
        epoch        => u64_inc($self->{epoch}),
        tree_hash    => $self->{tree_hash},
        confirmed_transcript_hash => $self->{confirmed_transcript_hash},
        extensions   => $self->_group_extensions,
    });
    my $info = encrypt_context('UpdatePathNode', $ctx);

    # 自分が属する copath 位置（filtered 内の添字）を決める
    my $pos = $self->_copath_position_for($sender_index);
    my $kpos;
    for my $k (0 .. $#keep) { $kpos = $k if $keep[$k] == $pos }
    die "commit path has no secret for us\n" unless defined $kpos;
    my $cts = $path->{nodes}[$kpos]{encrypted_path_secret} // [];
    die "commit path has no secret for us\n" unless @$cts;

    # 復号鍵: 自分の葉、または resolution に入っている祖先。
    # （相手が新規追加葉なら encrypted_path_secret は空なのでここに来ない）
    my $my_node = $self->{self_index} * 2;
    my @cand = ($my_node);
    push @cand, grep { $_ != $my_node } sort { $a <=> $b } keys %{ $self->{priv_keys} };

    my $secret;
    CAND: for my $idx (@cand) {
        my $priv = $self->{priv_keys}{$idx} // next;
        my $npub = $self->_node_encryption_key($idx) // next;
        my $point = eval { p256_uncompress($npub) };
        next unless $point;
        for my $ct (@$cts) {
            my $pt = eval {
                hpke_open($ct->{kem_output}, $priv, $point,
                          $ct->{ciphertext}, $info, '')
            };
            if (defined $pt && length $pt == 32) { $secret = $pt; last CAND }
        }
    }
    die "commit path: cannot open our path secret\n" unless defined $secret;

    # 自分が開けたのは filtered[kpos]。そこから上へ順に導出し公開鍵を検証する。
    my (@sec, $node_priv);
    $sec[0] = $secret;
    $sec[$_] = derive_secret($sec[$_ - 1], 'path') for 1 .. ($#keep - $kpos);
    for my $j ($kpos .. $#keep) {
        my $idx = $dp->[ $keep[$j] ];
        my ($priv, $pub) = _node_keys_from_path($sec[ $j - $kpos ]);
        die "commit path NodeKey mismatch at node $idx\n"
            unless $path->{nodes}[$j]{encryption_key} eq $pub;
        $self->{priv_keys}{$idx} = $priv;
    }

    return derive_secret($sec[-1], 'path');    # commit_secret
}

# ---------------------------------------------------------------- グループ作成

# 自分だけのグループを作る（epoch 0）。
sub create_group {
    my ($self, %args) = @_;

    $self->{group_id}   = $args{group_id} // '';
    $self->{epoch}      = 0;
    $self->{leaf_count} = 1;
    $self->{self_index} = 0;
    $self->{nodes}      = { 0 => { leaf => $self->_sign_leaf($self->_self_leaf_node) } };
    $self->{members}    = { $self->{user_id} => 0 };
    $self->{priv_keys}  = { 0 => $self->{hpke_priv} };
    $self->{leaf_priv}  = $self->{hpke_priv};
    $self->{leaf_pub}   = $self->{hpke_pub};
    $self->{confirmed_transcript_hash} = '';
    $self->{interim_transcript_hash}   = '';

    $self->_update_tree_hash;

    my $ctx = $self->_group_context_bytes;
    my $ks = key_schedule_next(
        init_secret   => $ZERO32,
        commit_secret => $ZERO32,
        psk_secret    => $ZERO32,
        context       => $ctx,
        confirmed_transcript_hash => '',
    );
    # RFC 9420 §11: epoch 0 の confirmed / interim transcript hash はどちらも空
    $self->{interim_transcript_hash} = '';
    $self->_apply_key_schedule($ks);
    return 1;
}

# ---------------------------------------------------------------- ratchet tree

# Node = uint8 node_type(1=leaf,2=parent) + 本体。optional<Node> は uint8 present 前置。
# group_info の ratchet_tree 拡張の中身（optional<Node> のベクタ）をデコードする。
sub decode_ratchet_tree {
    my ($self, $tree_bytes) = @_;

    my $r = Reader->new($tree_bytes);
    my @nodes;
    while ($r->reader_remaining > 0) {
        my $present = $r->reader_u8;
        die "bad optional flag $present\n" unless $present == 0 || $present == 1;
        if ($present) {
            my $type = $r->reader_u8;
            if ($type == 1) {
                push @nodes, { leaf => decode_leaf_node($r) };
            } elsif ($type == 2) {
                push @nodes, { parent => _decode_parent_node($r) };
            } else {
                die "bad NodeType $type\n";
            }
        } else {
            push @nodes, undef;
        }
    }
    return \@nodes;
}

sub _decode_parent_node {
    my ($r) = @_;
    my $enc = $r->reader_opaqueV;
    my $ph  = $r->reader_opaqueV;
    my $un  = $r->reader_opaqueV;    # uint32 のベクタ
    return {
        encryption_key  => $enc,
        parent_hash     => $ph,
        unmerged_leaves => [ unpack 'N*', $un ],
    };
}

sub _encode_parent_node {
    my ($n) = @_;
    return tls_u8(2) . _parent_node_body($n);
}

# unmerged_leaves は uint32 のベクタ（配列でもシリアライズ済みバイトでも受ける）
sub _unmerged_bytes {
    my ($un) = @_;
    return '' unless defined $un;
    return pack 'N*', @$un if ref $un eq 'ARRAY';
    return $un;
}

# ParentNode の本体（型バイトを含まない）
sub _parent_node_body {
    my ($n) = @_;
    return tls_opaqueV($n->{encryption_key})
         . tls_opaqueV($n->{parent_hash} // '')
         . tls_opaqueV(_unmerged_bytes($n->{unmerged_leaves}));
}

# ノードの HPKE 公開鍵（葉 / 親のどちらでも）
sub _node_encryption_key {
    my ($self, $index) = @_;
    my $node = $self->{nodes}{$index} or return undef;
    return $node->{leaf} ? $node->{leaf}{encryption_key}
                         : $node->{parent}{encryption_key};
}

# resolution（RFC 9420 §4.1.1）。左優先の深さ優先。配列リファレンスで返す。
# （リスト返しだと scalar 文脈で最後の再帰呼び出しの値になり個数判定が壊れる）
sub _resolution_list {
    my ($self, $index) = @_;

    my $node = $self->{nodes}{$index};
    if ($node) {
        return [$index] if $index % 2 == 0;
        my $un = $node->{parent}{unmerged_leaves} // [];
        # 生バイトは path secret の運搬用（このサブセットでは unmerged は常に空）
        $un = [] unless ref $un eq 'ARRAY';
        return [ $index, map { $_ * 2 } @$un ];
    }
    return [] if $index % 2 == 0;    # blank の葉

    my $step = 1 << (node_level($index) - 1);
    return [ @{ $self->_resolution_list($index - $step) },
             @{ $self->_resolution_list($index + $step) } ];
}

sub _resolution { return @{ $_[0]->_resolution_list($_[1]) } }

# 部分木のハッシュ（MLSTree::tree_root_hash と同じ規則、RFC 9420 §7.8）
sub _subtree_hash {
    my ($self, $index) = @_;

    my $node = $self->{nodes}{$index};
    return sha256(tls_u8(1) . tls_u32($index / 2)
                  . ($node ? tls_u8(1) . encode_leaf_node($node->{leaf}) : tls_u8(0)))
        if $index % 2 == 0;

    my $step = 1 << (node_level($index) - 1);
    my $input = tls_u8(2)
              . ($node ? tls_u8(1) . _parent_node_body($node->{parent}) : tls_u8(0))
              . tls_opaqueV($self->_subtree_hash($index - $step))
              . tls_opaqueV($self->_subtree_hash($index + $step));
    return sha256($input);
}

# 葉から見た filtered direct path の位置と parent_hash（RFC 9420 §7.8）。
# 戻り値: (\%{ノード番号 => parent_hash}, \@位置, 葉の parent_hash)
# 葉から見た filtered direct path の parent_hash フィールド（RFC 9420 §7.9）。
#   ParentHashInput = enc_key(P) || parent_hash(次のノード) || sibling の tree_hash
#   %field{$node} がそのノードの parent_hash フィールド値、最後の戻り値が葉の値。
sub _parent_hashes {
    my ($self, $leaf_index) = @_;

    my $node_count = tree_node_count($self->{leaf_count});
    my $leaf_node_idx = $leaf_index * 2;    # direct_path/copath はノード番号
    my $dp = direct_path($leaf_node_idx, $node_count);
    my $cp = copath($leaf_node_idx, $node_count);

    # copath 側の子の resolution が空のノードは filtered direct path から外れる
    my @keep = grep { @{ $self->_resolution_list($cp->[$_]) } } 0 .. $#$dp;

    my (%field, $above);
    $above = '';    # 最上位ノード（根を含む）の parent_hash はゼロ長
    for my $pos (reverse @keep) {    # 根から葉へ
        my $idx = $dp->[$pos];
        my $node = $self->{nodes}{$idx};
        my $enc = $node ? $node->{parent}{encryption_key} // '' : '';
        $field{$idx} = $above;    # このノードに入れるのは「1つ上」のハッシュ
        $above = sha256(tls_opaqueV($enc)
                      . tls_opaqueV($above)
                      . tls_opaqueV($self->_subtree_hash($cp->[$pos])));
    }
    return (\%field, \@keep, $above);
}

# 親ノード $anc が葉 $leaf_index の先祖か
sub _ancestor_of_leaf {
    my ($self, $anc, $leaf_index) = @_;
    return 0 if $anc % 2 == 0;

    my $node_count = tree_node_count($self->{leaf_count});
    my $x = $leaf_index * 2;
    while (defined(my $p = parent_index($x, $node_count))) {
        return 1 if $p == $anc;
        $x = $p;
    }
    return 0;
}

# 全ノード（末端の blank は省略）をシリアライズする
sub encode_ratchet_tree {
    my ($self) = @_;

    my $node_count = tree_node_count($self->{leaf_count});

    # 最後の非 blank ノードまで
    my $last = $node_count - 1;
    $last-- while $last > 0 && !$self->{nodes}{$last};

    my $out = '';
    for my $i (0 .. $last) {
        my $node = $self->{nodes}{$i};
        if (!$node) {
            $out .= tls_u8(0);
        } elsif ($i % 2 == 0) {
            $out .= tls_u8(1) . tls_u8(1) . encode_leaf_node($node->{leaf});
        } else {
            $out .= tls_u8(1) . _encode_parent_node($node->{parent});
        }
    }
    return $out;
}

sub _load_tree {
    my ($self, $nodes) = @_;

    # 葉数を決める: 最後の非 blank 葉
    my $last_leaf_index = -1;
    for my $i (0 .. $#$nodes) {
        next unless $nodes->[$i] && $i % 2 == 0;
        $last_leaf_index = $i / 2;
    }
    die "ratchet tree has no leaves\n" if $last_leaf_index < 0;

    my $capacity = tree_capacity($last_leaf_index + 1);
    $self->{leaf_count} = $capacity;

    $self->{nodes} = {};
    $self->{members} = {};
    for my $i (0 .. $#$nodes) {
        my $n = $nodes->[$i];
        next unless $n;
        if ($i % 2 == 0) {
            $self->{nodes}{$i} = $n;
            my $uid = identity_user_id($n->{leaf}{credential}{identity});
            $self->{members}{$uid} = $i / 2 if defined $uid;
        } else {
            $self->{nodes}{$i} = $n;
        }
    }

    my $uid = $self->{user_id};
    die "self is not in the ratchet tree\n"
        unless exists $self->{members}{$uid};
    $self->{self_index} = $self->{members}{$uid};

    # 参加直後は葉の鍵だけを持っている（親ノードの鍵は Welcome の
    # path_secret から導出するが、今は使わないので持たない）
    $self->{leaf_priv} = $self->{hpke_priv};
    $self->{leaf_pub}  = $self->{hpke_pub};
    $self->{priv_keys} = { $self->{self_index} * 2 => $self->{hpke_priv} };
    return 1;
}

# ---------------------------------------------------------------- Welcome 処理

# Welcome で受け取った path_secret から祖先の private key を導出する（§12.4.3.1）。
# path_secret は「自分の葉と signer の葉の LCA」に対応する（signer の filtered direct path 上）。
sub _install_path_secret {
    my ($self, $path_secret, $signer_index) = @_;
    return 1 unless defined $path_secret && length $path_secret == 32;

    my $node_count = tree_node_count($self->{leaf_count});
    my $sdp = direct_path($signer_index * 2, $node_count);
    my $scp = copath($signer_index * 2, $node_count);
    my @sfiltered = map { $sdp->[$_] }
        grep { @{ $self->_resolution_list($scp->[$_]) } } 0 .. $#$sdp;

    my ($ps, $started) = ($path_secret, 0);
    for my $idx (@sfiltered) {
        if (!$started) {
            next unless $self->_ancestor_of_leaf($idx, $self->{self_index});
            $started = 1;
        }
        my ($priv, $pub) = _node_keys_from_path($ps);
        my $node = $self->{nodes}{$idx};
        if ($node && $node->{parent} && length($node->{parent}{encryption_key} // '')) {
            die "welcome path_secret does not match node $idx\n"
                unless $node->{parent}{encryption_key} eq $pub;
        }
        $self->{priv_keys}{$idx} = $priv;
        $ps = derive_secret($ps, 'path');
    }
    return 1;
}

# Welcome を処理してグループに参加する。
#   $welcome_bytes  MLSMessage の body（Welcome）
sub process_welcome {
    my ($self, $welcome_bytes) = @_;

    my $w = decode_welcome($welcome_bytes);
    die "cipher suite mismatch\n" unless $w->{cipher_suite} == CIPHER_SUITE;

    # 自分の KeyPackage に対応するエントリを探す
    my $my_ref = $self->{last_key_package}
        ? make_key_package_ref($self->{last_key_package})
        : undef;
    die "no key package generated\n" unless defined $my_ref;

    my ($entry) = grep { $_->{key_package_ref} eq $my_ref } @{ $w->{secrets} };
    die "welcome does not address this client\n" unless $entry;

    # GroupSecrets を HPKE で開く（§12.4.3.1: context は encrypted_group_info）
    my $info = encrypt_context('Welcome', $w->{encrypted_group_info});
    my $init_priv = $self->{init_priv} // $self->{hpke_priv};
    my $init_pub  = $self->{init_pub}  // $self->{hpke_pub};
    my $gs_bytes = hpke_open(
        $entry->{kem_output},
        $init_priv,
        p256_uncompress($init_pub),
        $entry->{ciphertext},
        $info,
        '',
    );
    my $gs = decode_group_secrets($gs_bytes);

    my $joiner_secret = $gs->{joiner_secret};
    die "bad joiner secret length\n" unless length $joiner_secret == 32;

    # welcome_secret から key/nonce を出して GroupInfo を復号する
    my $wk = welcome_keys($joiner_secret);
    die "encrypted_group_info too short\n" if length($w->{encrypted_group_info}) < 16;
    my $ct  = substr($w->{encrypted_group_info}, 0, length($w->{encrypted_group_info}) - 16);
    my $tag = substr($w->{encrypted_group_info}, -16);
    my $gi_bytes = aes128_gcm_decrypt_oneshot($wk->{key}, $wk->{nonce}, $ct, '', $tag);

    my $gi = decode_group_info($gi_bytes);

    # ratchet_tree 拡張（0x0002）: data は optional<Node> ratchet_tree<V>（§12.4.3.3）
    my ($tree_ext) = grep { $_->{type} == 0x0002 } @{ $gi->{extensions} };
    die "GroupInfo has no ratchet_tree extension\n" unless $tree_ext;

    my $tree_vec = Reader->new($tree_ext->{data})->reader_opaqueV;
    my $nodes = $self->decode_ratchet_tree($tree_vec);
    $self->_load_tree($nodes);

    # GroupInfo の署名検証（signer の葉の signature_key）
    my $signer_leaf = ($self->{nodes}{ $gi->{signer_index} * 2 } // {})->{leaf};
    die "GroupInfo signer leaf is blank\n" unless $signer_leaf;
    my $signer_pub = p256_uncompress($signer_leaf->{signature_key});
    my $gi_tbs = $gi->{group_context_bytes}
               . encode_extensions($gi->{extensions})
               . tls_opaqueV($gi->{confirmation_tag})
               . tls_u32($gi->{signer_index});
    die "GroupInfo signature invalid\n"
        unless verify_with_label($signer_pub, 'GroupInfoTBS', $gi_tbs, $gi->{signature});

    # GroupContext を採用
    my $gc = $gi->{group_context};
    die "cipher suite mismatch in GroupContext\n"
        unless $gc->{cipher_suite} == CIPHER_SUITE;

    # DAVE: external_senders は op 25 で受けたものと完全一致する必要がある
    if (my $es = $self->{external_sender}) {
        my ($ext5) = grep { $_->{type} == 5 } @{ $gc->{extensions} };
        die "GroupContext has no external_senders extension\n" unless $ext5;
        die "external_senders mismatch\n"
            unless $ext5->{data} eq tls_opaqueV($es->{raw});
    }

    $self->{group_id}   = $gc->{group_id};
    $self->{epoch}      = $gc->{epoch};
    $self->{tree_hash}  = $gc->{tree_hash};
    $self->{confirmed_transcript_hash} = $gc->{confirmed_transcript_hash};

    # path_secret があれば祖先の private key を導出する（§12.4.3.1）
    $self->_install_path_secret($gs->{path_secret}, $gi->{signer_index})
        if defined $gs->{path_secret};

    # ツリーの整合性（tree_hash の一致）を確認
    my $computed = $self->_update_tree_hash;
    die "tree hash mismatch\n" unless $computed eq $gc->{tree_hash};

    # psk_secret（DAVE では PSK を使わない）
    my $psk_secret = $ZERO32;

    my $ctx = $self->_group_context_bytes;
    my $ks = key_schedule_from_joiner(
        joiner_secret => $joiner_secret,
        psk_secret    => $psk_secret,
        context       => $ctx,
        confirmed_transcript_hash => $gc->{confirmed_transcript_hash},
    );

    die "confirmation tag mismatch\n"
        unless $ks->{confirmation_tag} eq ($gi->{confirmation_tag} // '');

    # RFC 9420 §8.2: InterimTranscriptHashInput = MAC confirmation_tag（<V>）
    $self->{interim_transcript_hash} =
        sha256($gc->{confirmed_transcript_hash} . tls_opaqueV($gi->{confirmation_tag}));

    $self->_apply_key_schedule($ks);
    return 1;
}

# ---------------------------------------------------------------- Commit 生成

# Add 提案をまとめて commit する（UpdatePath は省略する path-less commit）。
#   proposals => [ { proposal => { type=>'add', key_package=>$kp } , ref => ... }, ... ]
#   $kp は生の KeyPackage バイト列でも、decode_key_package の結果でもよい。
#   $ref は送信側の AuthenticatedContent から作った ProposalRef（必須）。
# 戻り値: { commit => <MLSMessage bytes, wire_format=1>, welcome => <Welcome bytes or undef> }
sub create_commit {
    my ($self, %args) = @_;

    my $self_idx = $self->{members}{ $self->{user_id} };
    die "create_commit: not a member of this group\n" unless defined $self_idx;
    die "create_commit: own leaf is blank\n"
        unless $self->{nodes}{ $self_idx * 2 };
    die "create_commit: group is not initialized (no key schedule)\n"
        unless $self->{key_schedule};
    $self->{self_index} = $self_idx;

    # 旧 epoch の GroupContext は FramedContentTBS と membership tag に使う。
    # （ツリーを更新すると tree_hash が変わるので、必ず先に取っておく）
    my $old_epoch = $self->{epoch};
    my $old_ctx   = $self->_group_context_bytes;
    my $old_ks    = $self->{key_schedule};

    # 提案は by_reference で参照するので、ref と KeyPackage だけ取り出す
    my (@refs, @adds);
    for my $entry (@{ $args{proposals} // [] }) {
        my $prop = $entry->{proposal} // $entry;
        my $type = $prop->{type} // '';
        die "create_commit: Remove proposals are not supported\n"
            if $type eq 'remove';
        die "create_commit: unsupported proposal type '$type'\n"
            if $type ne 'add';
        die "create_commit: proposal ref is required\n"
            unless defined $entry->{ref};

        my $kp = $prop->{key_package};
        die "create_commit: add proposal has no key_package\n"
            unless defined $kp;
        push @refs, $entry->{ref};
        push @adds, {
            key_package => ref $kp ? $kp : decode_key_package($kp),
            bytes       => ref $kp ? encode_key_package($kp) : $kp,
        };
    }

    # Add をツリーへ反映する（空き葉に置かれ、tree_hash も更新される）
    $self->{last_added_nodes} = [];
    if (@adds) {
        $self->_apply_proposals([
            map { { type => 'add', key_package => $_->{key_package} } } @adds
        ]);
    }

    # UpdatePath を組み立てる（鍵と parent_hash、tree_hash はここで確定）
    my ($path, $secrets, $peers, $filtered, $commit_secret) = $self->_build_update_path;

    # provisional GroupContext で path secret を HPKE 封入する（§7.6）
    my $prov_ctx = encode_group_context({
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        group_id     => $self->{group_id},
        epoch        => u64_inc($old_epoch),
        tree_hash    => $self->{tree_hash},
        confirmed_transcript_hash => $self->{confirmed_transcript_hash},
        extensions   => $self->_group_extensions,
    });
    $self->_seal_update_path($path, $secrets, $peers, $prov_ctx);

    # Welcome 用の path_secret（新規葉と signer の LCA のもの、§12.4.3.1）
    my %welcome_ps;
    for my $a (@adds) {
        my $uid = identity_user_id($a->{key_package}{leaf_node}{credential}{identity});
        my $idx = defined $uid ? $self->{members}{$uid} : undef;
        next unless defined $idx;
        for my $k (0 .. $#$filtered) {
            if ($self->_ancestor_of_leaf($filtered->[$k], $idx)) {
                $welcome_ps{$uid} = $secrets->[$k];
                last;
            }
        }
    }

    # FramedContent（§6: group_id / epoch は commit 時点の旧 epoch）
    my $content = {
        group_id           => $self->{group_id},
        epoch              => $old_epoch,
        sender             => { type => 'member', leaf_index => $self->{self_index} },
        authenticated_data => '',
        content_type       => 'commit',
        commit             => {
            proposals => [ map { { kind => 2, ref => $_ } } @refs ],
            path      => $path,
        },
    };

    my $tbs = framed_content_tbs($content, $old_ctx);
    my $sig = sign_with_label($self->{signing_key}, 'FramedContentTBS', $tbs);

    # RFC 9420 §8.2: ConfirmedTranscriptHashInput = wire_format(u16) || FramedContent || sig<V>
    my $confirmed_input = tls_u16(1) . encode_framed_content($content) . tls_opaqueV($sig);
    my $new_confirmed   = sha256($self->{interim_transcript_hash} . $confirmed_input);

    $self->{epoch} = u64_inc($old_epoch);
    my $new_ctx = encode_group_context({
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        group_id     => $self->{group_id},
        epoch        => $self->{epoch},
        tree_hash    => $self->{tree_hash},
        confirmed_transcript_hash => $new_confirmed,
        extensions   => $self->_group_extensions,
    });

    my $ks = key_schedule_next(
        init_secret   => $self->{init_secret},
        commit_secret => $commit_secret,
        psk_secret    => $ZERO32,
        context       => $new_ctx,
        confirmed_transcript_hash => $new_confirmed,
    );

    my $auth_data = encode_framed_content_auth_data(
        { signature => $sig, confirmation_tag => $ks->{confirmation_tag} }, 'commit');

    # MembershipTag = MAC(旧 epoch の membership_key, AuthenticatedContentTBM)
    my $membership_tag = hmac_sha256($tbs . $auth_data,
                                     $old_ks->{membership_key} // '');

    my $pm = encode_public_message({
        content          => $content,
        signature        => $sig,
        confirmation_tag => $ks->{confirmation_tag},
        membership_tag   => $membership_tag,
    });
    my $commit = encode_mls_message(1, $pm);    # wire_format 1 = public_message

    my $welcome = @adds ? $self->_build_welcome(\@adds, $ks, $new_ctx, \%welcome_ps) : undef;

    $self->{confirmed_transcript_hash} = $new_confirmed;
    $self->{interim_transcript_hash} =
        sha256($new_confirmed . tls_opaqueV($ks->{confirmation_tag}));
    $self->_apply_key_schedule($ks);

    return { commit => $commit, welcome => $welcome };
}

# 追加メンバー向けの Welcome を組み立てる（DAVE op 30 は生の Welcome を運ぶ）。
sub _build_welcome {
    my ($self, $adds, $ks, $ctx_bytes, $welcome_ps) = @_;

    my $joiner_secret = $ks->{joiner_secret};
    die "create_commit: key schedule has no joiner_secret\n"
        unless defined $joiner_secret && length $joiner_secret == 32;

    # GroupInfo: 新 GroupContext + ratchet_tree 拡張（<V> 内包、§12.4.3.3）+ confirmation_tag + signer
    my $gi_bytes = encode_group_info({
        group_context    => $ctx_bytes,
        extensions       => [ { type => 0x0002, data => tls_opaqueV($self->encode_ratchet_tree) } ],
        confirmation_tag => $ks->{confirmation_tag},
        signer_index     => $self->{self_index},
        signing_key      => $self->{signing_key},
    });

    my $wk = welcome_keys($joiner_secret);
    my ($gi_ct, $gi_tag) = aes128_gcm_encrypt_oneshot($wk->{key}, $wk->{nonce}, $gi_bytes, '');
    my $egi = $gi_ct . $gi_tag;

    # §12.4.3.1: GroupSecrets の HPKE context は encrypted_group_info
    my $info = encrypt_context('Welcome', $egi);
    my @secrets;
    for my $a (@$adds) {
        my $uid = identity_user_id($a->{key_package}{leaf_node}{credential}{identity});
        my $ps  = defined $uid ? ($welcome_ps || {})->{$uid} : undef;
        my $gs_bytes = encode_group_secrets({
            joiner_secret => $joiner_secret,
            path_secret   => $ps,
            psks          => '',
        });
        my $init_pub = p256_uncompress($a->{key_package}{init_key});
        my ($kem_output, $ct) = hpke_seal($init_pub, $gs_bytes, $info, '');
        push @secrets, {
            key_package_ref => make_key_package_ref($a->{bytes}),
            kem_output      => $kem_output,
            ciphertext      => $ct,
        };
    }

    return encode_welcome({
        cipher_suite         => CIPHER_SUITE,
        secrets              => \@secrets,
        encrypted_group_info => $egi,
    });
}

# ---------------------------------------------------------------- Commit 処理

# 外部送信者などからの Commit（PublicMessage）を適用して epoch を進める。
#   $pm_bytes  PublicMessage のバイト列（MLSMessage のヘッダは含めない）
#   $proposals 提案のキャッシュ [{proposal=>...}] （参照の解決用）
sub process_commit {
    my ($self, $pm_bytes, $proposals) = @_;

    $proposals ||= [];
    my $pm = decode_public_message($pm_bytes);
    my $content = $pm->{content};
    die "not a commit\n" unless $content->{content_type} eq 'commit';

    my $commit = $content->{commit};

    # 提案を解決
    my @applied;
    for my $p (@{ $commit->{proposals} }) {
        if ($p->{kind} == 1) {
            push @applied, $p->{proposal};
        } else {
            my ($hit) = grep {
                my $ref = $_->{ref} // make_proposal_ref($_->{authenticated_content} // '');
                defined $ref && $ref eq $p->{ref};
            } @$proposals;
            die "unknown proposal reference\n" unless $hit;
            push @applied, $hit->{proposal};
        }
    }

    # FramedContentTBS を作って署名検証（送信者 = 外部送信者 or member）
    my $ctx = $self->_group_context_bytes;
    my $tbs = framed_content_tbs($content, $ctx);
    my $sender = $content->{sender};
    my $pub;
    if (($sender->{code} // 1) == 1) {
        my $leaf = ($self->{nodes}{ $sender->{leaf_index} * 2 } // {})->{leaf};
        die "commit sender leaf is blank\n" unless $leaf;
        $pub = p256_uncompress($leaf->{signature_key});
    } else {
        die "no external sender configured\n" unless $self->{external_sender};
        $pub = p256_uncompress($self->{external_sender}{signature_key});
    }
    die "commit signature invalid\n"
        unless verify_with_label($pub, 'FramedContentTBS', $tbs, $pm->{signature});

    # MembershipTag = MAC(membership_key, FramedContentTBS || AuthData)
    if (($sender->{code} // 1) == 1) {
        my $auth = encode_framed_content_auth_data(
            { signature => $pm->{signature},
              confirmation_tag => $pm->{confirmation_tag} }, 'commit');
        my $want = hmac_sha256($tbs . $auth,
                              ($self->{key_schedule} || {})->{membership_key} // '');
        die "commit membership tag mismatch\n"
            unless $want eq ($pm->{membership_tag} // '');
    }

    # ツリーを更新（追加分の葉を反映）
    $self->{last_added_nodes} = [];
    $self->_apply_proposals(\@applied);

    # UpdatePath があれば root path secret を commit_secret にする
    my $commit_secret = $ZERO32;
    if ($commit->{path}) {
        my $sender_index = $content->{sender}{leaf_index};
        die "commit path: invalid sender index\n"
            unless defined $sender_index;
        $commit_secret = $self->_apply_update_path($commit->{path}, $sender_index);
    }

    # RFC 9420 §8.2: ConfirmedTranscriptHashInput = wire_format(u16) || FramedContent || sig<V>
    my $confirmed_input = tls_u16(1) . encode_framed_content($content) . tls_opaqueV($pm->{signature});
    my $new_confirmed   = sha256($self->{interim_transcript_hash} . $confirmed_input);

    $self->{epoch} = u64_inc($self->{epoch});
    my $new_ctx = encode_group_context({
        version      => MLS_VERSION,
        cipher_suite => CIPHER_SUITE,
        group_id     => $self->{group_id},
        epoch        => $self->{epoch},
        tree_hash    => $self->{tree_hash},
        confirmed_transcript_hash => $new_confirmed,
        extensions   => $self->_group_extensions,
    });

    my $ks = key_schedule_next(
        init_secret   => $self->{init_secret},
        commit_secret => $commit_secret,
        psk_secret    => $ZERO32,
        context       => $new_ctx,
        confirmed_transcript_hash => $new_confirmed,
    );

    # confirmation_tag の検証
    die "confirmation tag mismatch\n"
        unless $ks->{confirmation_tag} eq ($pm->{confirmation_tag} // '');

    $self->{confirmed_transcript_hash} = $new_confirmed;
    $self->{interim_transcript_hash} =
        sha256($new_confirmed . tls_opaqueV($ks->{confirmation_tag}));
    $self->_apply_key_schedule($ks);

    return 1;
}

# Add / Remove をツリーに反映する
sub _apply_proposals {
    my ($self, $applied) = @_;

    my @removed;
    my @added;
    for my $p (@$applied) {
        if ($p->{type} eq 'add') {
            push @added, $p->{key_package};
        } elsif ($p->{type} eq 'remove') {
            push @removed, $p->{removed};
        }
    }

    # remove: 葉とその direct path を blank にする（§12.1.3）
    my $node_count = tree_node_count($self->{leaf_count});
    for my $idx (@removed) {
        delete $self->{members}{$_} for grep { $self->{members}{$_} == $idx } keys %{ $self->{members} };
        delete $self->{nodes}{ $idx * 2 };
        delete $self->{priv_keys}{ $idx * 2 };
        for my $p (@{ direct_path($idx * 2, $node_count) }) {
            delete $self->{nodes}{$p};
            delete $self->{priv_keys}{$p};
        }
    }
    # 右半分がすべて blank ならツリーを縮小する（§12.1.3）
    while ($self->{leaf_count} > 1) {
        my $half = $self->{leaf_count} / 2;
        my $right_used = grep { $_ >= $half * 2 } keys %{ $self->{nodes} };
        last if $right_used;
        delete $self->{nodes}{ $half * 2 - 1 };    # 旧 root（blank）を落とす
        $self->{leaf_count} = $half;
    }

    # add: 空いている最小の葉に置き、direct path 上の非 blank 親に unmerged_leaves を記録（§12.1.1）
    my @added_leaf;
    for my $kp (@added) {
        my $idx = $self->_first_free_leaf;
        if ($idx > $self->{leaf_count} - 1) {
            $self->_grow_tree(tree_capacity($idx + 1));
            $idx = $self->_first_free_leaf;
        }
        $self->{nodes}{ $idx * 2 } = { leaf => $kp->{leaf_node} };
        my $uid = identity_user_id($kp->{leaf_node}{credential}{identity});
        $self->{members}{$uid} = $idx if defined $uid;
        my $nc = tree_node_count($self->{leaf_count});
        for my $p (@{ direct_path($idx * 2, $nc) }) {
            my $node = $self->{nodes}{$p} or next;
            next unless $node->{parent};
            my $un = $node->{parent}{unmerged_leaves};
            $un = [] unless ref $un eq 'ARRAY';
            my %seen = map { $_ => 1 } @$un, $idx;
            $node->{parent}{unmerged_leaves} = [ sort { $a <=> $b } keys %seen ];
        }
        push @added_leaf, $idx;
    }

    # この commit で追加した葉（path secret の封入先から除く、§7.5）
    $self->{last_added_nodes} = \@added_leaf;

    $self->_update_tree_hash;
    return 1;
}

sub _first_free_leaf {
    my ($self) = @_;
    for my $i (0 .. $self->{leaf_count} - 1) {
        return $i unless $self->{nodes}{ $i * 2 };
    }
    return $self->{leaf_count};
}

# 完全二分木を拡張する（配列ベース木なので既存ノードの番号は葉も親も不変）
sub _grow_tree {
    my ($self, $capacity) = @_;
    return 1 if $capacity <= $self->{leaf_count};

    $self->{leaf_count} = $capacity;
    return 1;
}

# ---------------------------------------------------------------- exporter

sub export_media_base_secret {
    my ($self, $user_id) = @_;
    $user_id = $self->{user_id} unless defined $user_id;
    die "no exporter_secret\n" unless length $self->{exporter_secret};
    return media_key_base_secret($self->{exporter_secret}, $user_id);
}

sub export_secret {
    my ($self, $label, $context, $len) = @_;
    require Disperl::Voice::Dave::Hkdf;
    return Disperl::Voice::Dave::Hkdf::mls_exporter(
        $self->{exporter_secret}, $label, $context, $len);
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave::MLSState - MLS のグループ状態（DAVE 用サブセット）

=head1 DESCRIPTION

Welcome で参加、Commit で epoch を進める、exporter からメディア鍵を出す。

Commit の生成（Add のみ、UpdatePath 無し）も行う。DAVE では通常は音声
ゲートウェイが外部送信者として Commit を配るが、自分でグループに
メンバーを追加する場合は create_commit を使う。=cut
