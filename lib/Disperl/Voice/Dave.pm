package Disperl::Voice::Dave;
use strict;
use warnings;

our $VERSION = '0.2.0';

use Storable ();
use Disperl::UInt64 qw(u64_be u64_cmp add_u32);

use Disperl::Voice::Dave::TLS qw(tls_u8 tls_u16 tls_u32 tls_opaqueV tls_varint Reader);
use Disperl::Voice::Dave::Util qw(uleb128_encode uleb128_decode random_bytes);
use Disperl::Voice::Dave::MLS qw(MLS_VERSION CIPHER_SUITE encode_mls_message
                                 decode_mls_message make_key_package_ref
                                 encode_public_message decode_public_message
                                 make_proposal_ref user_id_identity identity_user_id);
use Disperl::Voice::Dave::MLSState;
use Disperl::Voice::Dave::KeySchedule qw(media_key_base_secret sender_ratchet_key);
use Disperl::Voice::Dave::AesGcm qw(aes128_gcm_encrypt_oneshot aes128_gcm_decrypt_oneshot);
use Disperl::Voice::Dave::P256 qw(p256_pubkey p256_serialize);
use Disperl::Voice::Dave::Hkdf qw(mls_exporter);

# DAVE（Discord の E2EE）クライアント。
# 仕様: https://github.com/discord/dave-protocol
#
# バイナリメッセージ
#  受信 = uint16 sequence_number || uint8 opcode || payload
#  送信 = uint8 opcode || payload（sequence_number は付けない）
#  受信 25 external_sender / 26 key_package / 27 proposals
#       28 commit_welcome / 29 announce_commit / 30 welcome
#  送信 26 key_package / 28 commit_welcome
# JSON メッセージ
#  受信 21 prepare_transition / 22 execute_transition / 24 prepare_epoch
#  送信 23 ready_for_transition / 31 invalid_commit_welcome
#
# MLS の group_id は voice channel id（BE64）。new(group_id => ...) で渡す。
# 渡さないと gateway は commit を無視する（libdave は group_id 必須）。
#
# メディアフレーム（Opus は全体を暗号化）:
#   ciphertext || tag(8) || ULEB128(nonce) || <unencrypted ranges> || size(1) || 0xFA 0xFA

use constant OP_PREPARE_TRANSITION   => 21;
use constant OP_EXECUTE_TRANSITION   => 22;
use constant OP_READY_FOR_TRANSITION => 23;
use constant OP_PREPARE_EPOCH        => 24;
use constant OP_EXTERNAL_SENDER      => 25;
use constant OP_KEY_PACKAGE          => 26;
use constant OP_PROPOSALS            => 27;
use constant OP_COMMIT_WELCOME       => 28;
use constant OP_ANNOUNCE_COMMIT      => 29;
use constant OP_WELCOME              => 30;
use constant OP_INVALID_COMMIT       => 31;

use constant TAG_BYTES    => 8;        # 切り詰めた AES-GCM タグ
use constant MARKER       => "\xfa\xfa";
use constant MAX_PROTOCOL => 1;
use constant NONCE_PREFIX => "\x00" x 8;    # full nonce = 0x00 x 8 || LE32

# 無音フレームは平文のまま通過させる（libdave と同じ）
our $OPUS_SILENCE = "\xf8\xff\xfe";

sub new {
    my ($class, %args) = @_;

    my $user_id = $args{user_id} or die "user_id required\n";
    my $self = bless {
        user_id          => $user_id,
        protocol_version => $args{protocol_version} // 1,
        # MLS の group_id は voice channel id（BE64）。libdave: Init(version, groupId, ...)
        group_id         => $args{group_id} // $args{channel_id},
        signing_key      => $args{signing_key},
        signature_pub    => $args{signature_pub},
        hpke_priv        => $args{hpke_priv},
        hpke_pub         => $args{hpke_pub},
        seq              => 0,
        transition_id    => 0,
        epoch            => 0,
        state            => 'idle',      # idle | pending | ready
        external_sender  => undef,
        proposals        => [],          # gateway が broadcast した未 revoke の提案
        ratchets         => {},          # "user_id:base_hex" => { keys => { gen => key } }
        nonce            => 0,
        send_exporter    => undef,       # 送信に使う epoch の exporter（execute で更新）
        key_history      => [],          # 旧 epoch の exporter（復号用に 10 秒だけ保持）
        last_commit      => undef,       # 直近に送った commit（op 29 のエコー判定用）
        own_commits      => [],          # 自分が送った commit の一覧（gateway はどれを選ぶか不明）
        commit_epoch     => undef,       # commit を送った epoch
        commit_base      => undef,       # commit 前の状態の複製（同時 commit の解決用）
        init_executed    => 0,           # transition_id=0 を実行済みか
        pending          => {},          # transition_id => 1（execute 待ち）
        outbound         => [],          # 送信待ちのバイナリメッセージ
        outbound_json    => [],          # 送信待ちの JSON メッセージ
        session          => undef,
        log              => $args{log} // sub { },
    }, $class;

    $self->setup_keys unless defined $self->{signing_key} && length $self->{signing_key};
    return $self;
}

sub user_id          { $_[0]->{user_id} }
sub protocol_version { $_[0]->{protocol_version} }
sub transition_id    { $_[0]->{transition_id} }
sub state            { $_[0]->{state} }
sub mls              { $_[0]->{session} }
sub group_id         { $_[0]->_group_id_bytes }
sub next_seq         { return $_[0]->{seq}++ & 0xffff }
sub send_exporter    { $_[0]->{send_exporter} }

# 現在の epoch の鍵で送信できるか（Voice.pm の送信ゲートはこれを見る）。
# send_exporter は op 22 / transition_id 0 の完了時にしか更新されないので、
# 「op 22 を待つ」ルールはここで自然に守られる。
sub can_encrypt {
    my ($self) = @_;
    return 0 unless $self->{session};
    my $exp = $self->{send_exporter};
    return defined $exp && length($exp) == 32 ? 1 : 0;
}

# 送信待ちのバイナリメッセージ（drain_outbound の別名）
sub send_pending { return $_[0]->drain_outbound }

sub log {
    my ($self, $msg) = @_;
    $self->{log}->($msg);
    return 1;
}

# ---------------------------------------------------------------- 鍵素材

# 長期鍵（署名鍵 / HPKE 鍵）を用意する。既に持っていれば使う。
# ランダム鍵を作るので、メンバー変わりの同一アイデンティティが必要なら
# seed_file で保存・再利用すること。
sub setup_keys {
    my ($self, %args) = @_;
    return 1 if defined $self->{signing_key} && length $self->{signing_key}
             && defined $self->{hpke_priv} && length $self->{hpke_priv};

    my $seed = $args{seed_file};
    if ($seed && -e $seed) {
        $self->_load_keys($seed);
        return 1;
    }

    my $sig_priv = _random_scalar();
    my $sig_pub  = p256_serialize(p256_pubkey($sig_priv));
    my $hpke_priv = _random_scalar();
    my $hpke_pub  = p256_serialize(p256_pubkey($hpke_priv));

    $self->{signing_key}   = $sig_priv;
    $self->{signature_pub} = $sig_pub;
    $self->{hpke_priv}     = $hpke_priv;
    $self->{hpke_pub}      = $hpke_pub;

    $self->_save_keys($seed) if $seed;
    return 1;
}

sub _save_keys {
    my ($self, $path) = @_;
    open my $fh, '>', $path or die "cannot write $path: $!\n";
    print {$fh} join("\n", $self->{signing_key}, $self->{hpke_priv}), "\n";
    close $fh;
    chmod 0600, $path;
    return 1;
}

sub _load_keys {
    my ($self, $path) = @_;
    open my $fh, '<', $path or die "cannot read $path: $!\n";
    my @l = <$fh>;
    close $fh;
    chomp @l;
    die "bad key file $path\n" unless @l >= 2;
    $self->{signing_key} = $l[0];
    $self->{hpke_priv}   = $l[1];
    $self->{signature_pub} = p256_serialize(p256_pubkey($l[0]));
    $self->{hpke_pub}      = p256_serialize(p256_pubkey($l[1]));
    return 1;
}

sub _random_scalar {
    my $b = random_bytes(32);
    require Disperl::Voice::Dave::Scalar;
    my $hex = Disperl::Voice::Dave::Scalar::sc_to_hex(
        Disperl::Voice::Dave::Scalar::sc_reduce(
            Disperl::Voice::Dave::Scalar::sc_from_hex(unpack 'H*', $b)));
    return $hex;
}

# ---------------------------------------------------------------- セッション状態

sub _new_session {
    my ($self) = @_;
    $self->{session} = Disperl::Voice::Dave::MLSState->new(
        user_id       => $self->{user_id},
        signing_key   => $self->{signing_key},
        signature_pub => $self->{signature_pub},
        hpke_priv     => $self->{hpke_priv},
        hpke_pub      => $self->{hpke_pub},
    );
    # 先に届いた external_sender を新しいセッションに渡す
    $self->{session}->set_external_sender($self->{external_sender})
        if defined $self->{external_sender};
    return $self->{session};
}

# 送信待ちのバイナリメッセージを取り出す
sub drain_outbound {
    my ($self) = @_;
    my @out = @{ $self->{outbound} };
    $self->{outbound} = [];
    return @out;
}

sub _enqueue {
    my ($self, $opcode, $payload) = @_;
    $self->log(sprintf('send bin op=%d len=%d', $opcode, length($payload // '')));
    push @{ $self->{outbound} }, $self->_frame($opcode, $payload);
    return 1;
}

sub _frame {
    my ($self, $opcode, $payload) = @_;
    return tls_u8($opcode) . ($payload // '');
}

# ---------------------------------------------------------------- 受信処理

# バイナリメッセージを 1 つ処理する。JSON メッセージは呼び出し側で扱う。
sub handle_binary {
    my ($self, $bytes) = @_;

    # 受信バイナリは uint16 seq || uint8 opcode || payload（送信は seq 無し）
    die "binary message too short\n" if length($bytes) < 3;
    my ($seq, $op) = unpack 'nC', $bytes;
    my $payload = substr($bytes, 3);

    # 29/30 は uint16 transition_id を先頭に持つ
    my $bin_tid = ($op == OP_ANNOUNCE_COMMIT || $op == OP_WELCOME)
        && length($payload) >= 2 ? unpack('n', $payload) : undef;
    $self->log(sprintf('recv bin op=%d len=%d%s', $op, length $payload,
        defined $bin_tid ? " tid=$bin_tid" : ''));

    warn sprintf("[dave] bin op=%d len=%d\n", $op, length $payload) if $ENV{DISPERL_DAVE_DEBUG};

    if ($op < 20 || $op > 31) {
        die "unknown DAVE opcode $op\n";
    }

    if ($op == OP_EXTERNAL_SENDER)     { return $self->_on_external_sender($payload) }
    if ($op == OP_KEY_PACKAGE)         { return $self->_on_key_package($payload) }
    if ($op == OP_PROPOSALS)           { return $self->_on_proposals($payload) }
    if ($op == OP_ANNOUNCE_COMMIT)     { return $self->_on_announce_commit($payload) }
    if ($op == OP_WELCOME)             { return $self->_on_welcome($payload) }
    if ($op == OP_INVALID_COMMIT)      { return $self->_on_invalid_commit }

    $self->log("unhandled DAVE opcode $op");
    return 1;
}

# JSON の DAVE メッセージ（21/22/24）を処理する
sub handle_json {
    my ($self, $data) = @_;
    return 1 unless ref $data eq 'HASH';

    my $op = $data->{op} // -1;
    my $d  = $data->{d} // {};

    $self->log(sprintf('recv json op=%d%s%s', $op,
        defined $d->{transition_id} ? " tid=$d->{transition_id}" : '',
        defined $d->{epoch}         ? " epoch=$d->{epoch}"        : ''));

    # 21: transition の準備。transition_id=0 は初期化なので即時実行（op 23 は送らない）
    if ($op == OP_PREPARE_TRANSITION) {
        my $tid = $d->{transition_id} // 0;
        $self->{transition_id} = $tid;
        $self->{protocol_version} = $d->{protocol_version}
            if defined $d->{protocol_version};
        if ($tid == 0) {
            # 保留中のローカルグループの鍵を、そのまま送信鍵にする
            $self->{init_executed} = 1;
            $self->_activate_send_ratchet;
            $self->{state} = 'ready';
        } else {
            $self->_maybe_ready_for_transition($tid);
        }
        return 1;
    }

    # 22: 実際の切り替え。送信鍵はここで初めて新 epoch になる（libdave と同じ）
    if ($op == OP_EXECUTE_TRANSITION) {
        my $tid = $d->{transition_id} // 0;
        return 1 if $tid == 0;                     # 0 は op 21 で実行済み
        return 1 unless delete $self->{pending}{$tid};
        $self->{transition_id} = $tid;
        $self->_activate_send_ratchet;
        $self->{state} = 'ready';
        return 1;
    }

    # 24: epoch 1 = 新しい MLS グループ。ローカル状態を作り直して鍵パッケージを送る
    if ($op == OP_PREPARE_EPOCH) {
        my $epoch = $d->{epoch} // 0;
        $self->{epoch} = $epoch;
        $self->{protocol_version} = $d->{protocol_version}
            if defined $d->{protocol_version};
        if ($epoch == 1) {
            $self->_reset_local_state;
            $self->_ensure_local_group;            # external sender が既にあれば作る
            $self->{state} = 'pending';
            $self->send_key_package;
        }
        return 1;
    }

    return 1;
}

# 遷移の完了。transition_id 0 は「初期グループ」なので op 21/22 は来ない。
# その場で送信鍵を有効化し、op 23 は送らない（discord.py gateway.py:1070-1090）。
# tid != 0 は従来どおり op 23 を送って op 22 (execute) を待つ。
sub _complete_transition {
    my ($self, $tid) = @_;
    if (!defined $tid || $tid == 0) {
        $self->{init_executed} = 1;
        $self->_activate_send_ratchet;
        $self->{state} = 'ready';
        return 1;
    }
    return $self->_maybe_ready_for_transition($tid);
}

# op 23 を送るのは transition_id != 0 のときだけ（libdave/davey と同じ）。
# 併せて execute_transition 待ちとして登録する。
sub _maybe_ready_for_transition {
    my ($self, $tid) = @_;
    return 1 unless defined $tid && $tid != 0;
    $self->{pending}{$tid} = 1;
    $self->{transition_id} = $tid;
    return $self->_ready_for_transition($tid);
}

# 送信鍵を現在の MLS 状態（epoch）に切り替える。execute_transition でのみ呼ぶ。
# 仕様: 切り替えまでは前 epoch の鍵で送り続ける。
sub _activate_send_ratchet {
    my ($self) = @_;
    my $sess = $self->{session} or return 0;
    my $exporter = $sess->exporter_secret;
    return 0 unless defined $exporter && length $exporter;
    $self->{send_exporter} = $exporter;
    $self->{ratchets}      = {};
    $self->{nonce}         = 0;        # 新 epoch は nonce 0 から（仕様）
    return 1;
}

# 受信側は前 epoch の鍵を最大 10 秒残す（仕様）
sub _remember_exporter {
    my ($self) = @_;
    my $sess = $self->{session} or return 1;
    my $exporter = $sess->exporter_secret;
    return 1 unless defined $exporter && length $exporter;
    my $now = time;
    $self->{key_history} = [
        grep { $_->{until} > $now } @{ $self->{key_history} || [] }
    ];
    push @{ $self->{key_history} }, { secret => $exporter, until => $now + 10 };
    shift @{ $self->{key_history} } while @{ $self->{key_history} } > 2;
    return 1;
}

# ローカル MLS 状態を捨てる（prepare_epoch=1 / 回復時）
sub _reset_local_state {
    my ($self) = @_;
    $self->_remember_exporter;
    $self->{session}       = undef;
    $self->{proposals}     = [];
    $self->{ratchets}      = {};
    $self->{nonce}         = 0;
    $self->{send_exporter} = undef;
    $self->{last_commit}   = undef;
    $self->{own_commits}   = [];
    $self->{commit_epoch}  = undef;
    $self->{commit_base}   = undef;
    $self->{init_executed} = 0;
    $self->{pending}       = {};
    $self->{state}         = 'idle';
    return 1;
}

# 仕様の回復手順: 状態を作り直し、新しい鍵パッケージを送る
sub _recover_local_state {
    my ($self) = @_;
    $self->_reset_local_state;
    $self->_ensure_local_group;
    $self->send_key_package;
    return 1;
}

# op 31: commit/welcome を処理できなかったことを gateway に伝える
sub _flag_invalid {
    my ($self, $tid) = @_;
    $self->log(sprintf('send json op=31 tid=%d', int($tid // 0)));
    push @{ $self->{outbound_json} },
        '{"op":31,"d":{"transition_id":' . int($tid // 0) . '}}';
    return 1;
}

sub _ready_for_transition {
    my ($self, $tid) = @_;
    # transition_id 0 は即時実行なので op 23 を送らない（呼び出し側で弾く）
    return 1 if !defined $tid || $tid == 0;
    $self->log(sprintf('send json op=23 tid=%d', int($tid)));
    my $payload = '{"op":23,"d":{"transition_id":' . int($tid) . '}}';
    push @{ $self->{outbound_json} }, $payload;
    return 1;
}

sub drain_outbound_json {
    my ($self) = @_;
    my @out = @{ $self->{outbound_json} || [] };
    $self->{outbound_json} = [];
    return @out;
}

# ---------------------------------------------------------------- MLS メッセージ

sub _on_external_sender {
    my ($self, $payload) = @_;

    # ExternalSender = SignaturePublicKey<V> || Credential。生バイトをそのまま使う
    if (defined $self->{external_sender} && $self->{external_sender} eq $payload) {
        $self->log('DAVE external sender unchanged');
        return 1;
    }
    # グループ確立後は差し替えられない（GroupContext の拡張が変わるため）
    if ($self->{session} && ($self->{session}->epoch // 0) > 0) {
        $self->log('DAVE external sender changed after group creation: ignored');
        return 1;
    }
    $self->{external_sender} = $payload;
    if ($self->{session}) {
        $self->{session}->set_external_sender($payload);
    }
    $self->log('DAVE external sender stored');
    # 仕様: external sender と protocol version が揃ったら自分だけのローカルグループを作る
    $self->_ensure_local_group;
    return 1;
}

# ローカルグループ（自分 1 人）を用意する。未作成なら作る。
sub _ensure_session {
    my ($self) = @_;
    $self->{session} ||= $self->_new_session;
    return $self->{session};
}

# ローカルグループ（external sender 入りの epoch 0）を持っているか
sub _has_local_group {
    my ($self) = @_;
    my $sess = $self->{session} or return 0;
    return $sess->{key_schedule} ? 1 : 0;
}

# MLS の group_id は voice channel id の BE64（libdave: Init(version, groupId, ...)）。
# 数字列は BE64、それ以外は生バイトとして扱う。
sub _group_id_bytes {
    my ($self) = @_;
    my $g = $self->{group_id};
    return '' unless defined $g && length $g;
    return u64_be($g) unless ref $g || $g =~ /\D/;
    return "$g";
}

sub _ensure_local_group {
    my ($self) = @_;

    return undef unless defined $self->{external_sender};
    return undef unless ($self->{protocol_version} // 0) > 0;

    my $sess = $self->_ensure_session;
    return $sess if $sess->{key_schedule};    # 作成済み

    $sess->set_external_sender($self->{external_sender});
    my $gid = $self->_group_id_bytes;
    $self->log('DAVE group_id is empty: the gateway will reject this group')
        unless length $gid;
    my $ok = eval { $sess->create_group(group_id => $gid); 1 };
    unless ($ok) {
        my $err = $@ || 'create_group failed';
        $err =~ s/\s+\z//;
        $self->log("DAVE create_group failed: $err");
        $self->{session} = undef;
        return undef;
    }
    # init transition が先に来ていた場合（op 21 tid=0 → op 25）は送信鍵を用意する
    $self->_activate_send_ratchet if $self->{init_executed};
    return $sess;
}

sub _on_key_package {
    my ($self, $payload) = @_;
    # 音声ゲートウェイから鍵パッケージが配られることはないが、
    # 形式だけ受け取れるようにしておく。
    $self->{peer_key_package} = $payload;
    return 1;
}

sub _on_proposals {
    my ($self, $payload) = @_;

    # ローカルグループが無いときの提案は無視する（仕様）
    unless ($self->_has_local_group) {
        $self->log('DAVE proposals ignored: no local MLS group');
        return 1;
    }

    my $r = Reader->new($payload);
    my $operation = $r->reader_u8;

    if ($operation == 0) {    # append: MLSMessage proposal_messages<V>
        my $blob = $r->reader_opaqueV;
        my $pos  = 0;
        while ($pos < length $blob) {
            my $remaining = substr($blob, $pos);
            my $mls = eval { decode_mls_message($remaining) };
            if (!$mls || ($mls->{wire_format} // 0) != 1) {
                $self->log('DAVE proposals: unsupported wire format');
                return 0;
            }
            my $pm = eval { decode_public_message($mls->{body}) };
            unless ($pm) {
                my $err = $@; $err =~ s/\s+\z//;
                $self->log("DAVE proposals: parse failed: $err");
                return 0;
            }
            # MLSMessage 全体の消費バイト数 = ヘッダ4 + (body長 - rest長)
            $pos += 4 + (length($mls->{body}) - length($pm->{rest}));

            my $prop = $pm->{content}{proposal};
            my $kind = $prop->{type} // '?';
            my $uid  = ($kind eq 'add' && $prop->{key_package})
                ? identity_user_id($prop->{key_package}{leaf_node}{credential}{identity})
                : ($kind eq 'remove' ? ($prop->{removed}//'?') : '?');
            warn "[dave] proposal kind=$kind user=" . (defined $uid ? $uid : 'undef') . "\n"
                if $ENV{DISPERL_DAVE_DEBUG};
            # ProposalRef は受信した AuthenticatedContent から直接作る。
            # AuthenticatedContent = wire_format || FramedContent || AuthData で、
            # version は含めず、member の membership_tag は Tail から落とす
            my $mt = $pm->{membership_tag};
            my $ac = tls_u16($mls->{wire_format}) . substr($mls->{body}, 0,
                     length($mls->{body}) - (defined $mt ? 1 + length $mt : 0));
            my $ref = make_proposal_ref($ac);
            # 同じ ref を二重に持つと commit が gateway に拒否されるので弾く
            if (grep { ($_->{ref} // '') eq $ref } @{ $self->{proposals} }) {
                $self->log('DAVE proposals: duplicate proposal ref');
                return 0;
            }
            push @{ $self->{proposals} }, {
                proposal => $prop,
                ref      => $ref,
            };
        }
    } elsif ($operation == 1) {    # revoke: ProposalRef proposal_refs<V>
        my $refs = $r->reader_opaqueV;
        my $rr = Reader->new($refs);
        while ($rr->reader_remaining > 0) {
            my $ref = $rr->reader_opaqueV;
            $self->{proposals} = [
                grep { ($_->{ref} // '') ne $ref } @{ $self->{proposals} }
            ];
        }
    }

    # 保留中の提案をその場で commit する（同じ epoch で送るのは 1 回だけ）
    $self->commit_pending_proposals unless $ENV{DISPERL_NO_COMMIT};
    return 1;
}

sub proposals { $_[0]->{proposals} }

# ---------------------------------------------------------------- commit 送信

# 保留中の提案をまとめて commit し、op 28 を送る。送れたら 1。
sub commit_pending_proposals {
    my ($self) = @_;

    my @queue = @{ $self->{proposals} };
    my $has_add = grep { ($_->{proposal}{type} // '') eq 'add' } @queue;
    return 0 unless $has_add;

    # 自分がメンバーでないと commit できないので、ローカルグループを保証する
    my $sess = $self->_ensure_local_group or return 0;

    # 同一 epoch で 2 回 commit するとローカル状態だけが先行するので 1 回に限る。
    # （gateway は epoch ごとに最初の commit だけを broadcast する）
    if (defined $self->{commit_epoch} && u64_cmp($self->{commit_epoch}, $sess->epoch) == 0) {
        $self->log('DAVE commit already sent for this epoch');
        return 0;
    }

    # 同時 commit の解決用に commit 前の状態を残す（libdave の stateWithProposals_ 相当）
    my $base_session = eval { Storable::dclone($sess) };
    my $base_epoch   = $sess->epoch;

    $self->_remember_exporter;    # 旧 epoch を復号用に残す
    my $result;
    my $ok = eval { $result = $sess->create_commit(proposals => \@queue); 1 };
    unless ($ok && ref $result eq 'HASH' && length($result->{commit} // '')) {
        my $err = $@ || 'create_commit returned no commit';
        $err =~ s/\s+\z//;
        $self->log("DAVE commit failed: $err");
        return 0;
    }

    # Add を含む commit には Welcome が必須（仕様）。無ければ送らずに回復する
    unless (length($result->{welcome} // '')) {
        $self->log('DAVE commit failed: add proposal without welcome');
        $self->_recover_local_state;
        return 0;
    }

    # op 28 = MLSMessage(commit) || Welcome（Welcome は生のまま）
    # gateway は同じ epoch の commit をどれでも選べるので複数保持する
    # （libdave の outboundCommits_ と同じ、最大 16 件）
    $self->{last_commit} = $result->{commit};
    push @{ $self->{own_commits} }, $result->{commit};
    shift @{ $self->{own_commits} } while @{ $self->{own_commits} } > 16;
    $self->{commit_epoch} = $sess->epoch;
    $self->{commit_base}  = $base_session
        ? { session => $base_session, epoch => $base_epoch, proposals => [@queue] }
        : undef;
    # 提案キャッシュは消さない（他のメンバーの commit が勝ったときに参照解決に使う）
    $self->{state} = 'ready';
    $self->_enqueue(OP_COMMIT_WELCOME, $result->{commit} . $result->{welcome});
    return 1;
}

sub _on_announce_commit {
    my ($self, $payload) = @_;

    my $r = Reader->new($payload);
    my $tid = $r->reader_u16;

    $self->{transition_id} = $tid;
    # op 29 の commit は MLSMessage（4 バイトヘッダ + public message）
    my $commit_bytes = $r->reader_rest;

    # 自分が送った commit のエコー。ローカルには適用済みなので再適用しない
    # （再適用すると op 31 を送ってしまう。libdave も保留状態を捨てるだけ）
    my $is_own = defined $self->{last_commit} && $commit_bytes eq $self->{last_commit};
    unless ($is_own) {
        $is_own = grep { $_ eq $commit_bytes } @{ $self->{own_commits} || [] };
    }
    if ($is_own) {
        $self->{proposals}    = [];
        $self->{own_commits}  = [];
        $self->{commit_base}  = undef;
        $self->{commit_epoch} = undef;
        $self->{state}        = 'ready';
        $self->_complete_transition($tid);
        return 1;
    }

    # ローカルグループが無いときの commit は無視する（libdave の ignored と同じ）
    unless ($self->_has_local_group) {
        $self->log('DAVE commit ignored: no local MLS group');
        return 1;
    }

    # 自分の commit がまだ選ばれていない場合に備え、commit 前の状態に戻して適用する
    my $base = $self->{commit_base};
    if ($base && $base->{epoch} > 0
        && u64_cmp($self->{session}->epoch // 0, $base->{epoch}) > 0) {
        $self->{session}   = $base->{session};
        $self->{proposals} = $base->{proposals};
        $self->{ratchets}  = {};
        $self->log('DAVE commit: rewound to epoch ' . $base->{epoch});
    }
    $self->{commit_base} = undef;

    my $mls = eval { decode_mls_message($commit_bytes) };
    my $ok = 0;
    if ($mls) {
        $self->_remember_exporter;    # 旧 epoch を復号用に残す
        $ok = eval { $self->{session}->process_commit($mls->{body}, $self->{proposals}); 1 };
    }
    unless ($ok) {
        my $err = $@ || 'commit failed';
        $err =~ s/\s+\z//;
        $self->log("DAVE commit failed: $err");
        $self->_flag_invalid($tid);
        $self->_recover_local_state;
        return 0;
    }

    # 他のメンバーの commit が勝ったので、自分の commit はもう使えない
    $self->{proposals}    = [];
    $self->{last_commit}  = undef;
    $self->{own_commits}  = [];
    $self->{commit_epoch} = undef;
    $self->{commit_base}  = undef;
    $self->{state}        = 'ready';
    $self->_complete_transition($tid);
    return 1;
}

# op 31: こちらの commit/welcome が無効と判断された。状態を作り直して鍵パッケージを送る
sub _on_invalid_commit {
    my ($self) = @_;
    $self->log('DAVE commit/welcome rejected by gateway');
    $self->_recover_local_state;
    return 1;
}

sub _on_welcome {
    my ($self, $payload) = @_;

    my $r = Reader->new($payload);
    my $tid = $r->reader_u16;

    $self->{transition_id} = $tid;
    $self->_remember_exporter;    # 旧 epoch（あれば）を復号用に残す
    my $ok = 0;
    if ($self->{session}) {
        $ok = eval { $self->{session}->process_welcome($r->reader_rest); 1 };
    }
    unless ($ok) {
        my $err = $@ || 'welcome failed';
        $err =~ s/\s+\z//;
        $self->log("DAVE welcome failed: $err");
        $self->_flag_invalid($tid);
        $self->_recover_local_state;
        return 0;
    }

    $self->{proposals}    = [];
    $self->{last_commit}  = undef;
    $self->{own_commits}  = [];
    $self->{commit_epoch} = undef;
    $self->{commit_base}  = undef;
    $self->{state}        = 'ready';
    $self->_complete_transition($tid);
    return 1;
}

# ---------------------------------------------------------------- 鍵パッケージ送信

sub send_key_package {
    my ($self) = @_;

    my $sess = $self->_ensure_session;

    my $kp = $sess->create_key_package;
    # op 26 は生の KeyPackage（MLSMessage で包まない）
    # libdave/davey の実装と一致（先頭が version||ciphersuite になる）
    $self->_enqueue(OP_KEY_PACKAGE, $kp);
    return 1;
}

# ---------------------------------------------------------------- メディア暗号

# 送信フレームを DAVE で包む。無音フレームは平文で通す。
# 戻り値は ciphertext || tag(8) || ULEB128(nonce) || ULEB128 ranges || size || 0xFAFA


# 送信: 自分の世代鍵で Opus フレームを暗号化する。
# 送信鍵は execute_transition でしか切り替わらない（仕様）
sub encrypt_frame {
    my ($self, $opus) = @_;

    return $opus if $opus eq $OPUS_SILENCE;    # 無音は平文で通す

    # 鍵が無い間は平文で通す（libdave の passthrough と同じ）
    my $base = $self->_self_base_secret or return $opus;

    my $nonce = $self->{nonce} & 0xffffffff;
    $self->{nonce} = add_u32($nonce, 1);

    # generation は truncated nonce の最上位バイト（仕様）
    my $generation = $nonce >> 24;
    my $key = $self->_ratchet_key($self->{user_id}, $base, $generation);
    return $opus unless defined $key;

    # full nonce = 0x00 x 8 || LE32(truncated nonce)
    my $full_nonce = NONCE_PREFIX . pack('V', $nonce);
    my ($ct, $tag) = aes128_gcm_encrypt_oneshot($key, $full_nonce, $opus, '', TAG_BYTES);

    my $uleb = uleb128_encode($nonce);
    my $supp_size = TAG_BYTES + length($uleb) + 1 + 2;
    return $ct . $tag . $uleb
         . tls_u8($supp_size) . MARKER;
}

# 受信: 送信者の世代鍵で復号する
sub decrypt_frame {
    my ($self, $frame, $sender_user_id) = @_;

    return $frame if $frame eq $OPUS_SILENCE;
    return $frame if length($frame) < TAG_BYTES + 3;
    return $frame unless substr($frame, -2) eq MARKER;

    my $supp_size = ord substr($frame, -3, 1);
    return $frame if $supp_size < TAG_BYTES + 3 || $supp_size > length($frame);

    my $supp_start = length($frame) - $supp_size;
    my $tag = substr($frame, $supp_start, TAG_BYTES);

    my $pos = $supp_start + TAG_BYTES;
    my ($nonce, $nlen) = eval { uleb128_decode($frame, $pos) };
    return $frame unless defined $nonce;
    my $npos = $pos + $nlen;

    # 暗号化されていない範囲（Opus では通常 0 個）
    my @ranges;
    $pos = $npos;
    while ($pos < length($frame) - 3) {
        my ($off, $olen) = eval { uleb128_decode($frame, $pos) };
        return $frame unless defined $off;
        my $p1 = $pos + $olen;
        my ($len, $llen) = eval { uleb128_decode($frame, $p1) };
        return $frame unless defined $len;
        push @ranges, [$off, $len];
        $pos = $p1 + $llen;
    }

    # AAD と暗号文を組み立てる
    my ($aad, $ct) = ('', '');
    my $idx = 0;
    for my $rg (@ranges) {
        my ($off, $len) = @$rg;
        $ct  .= substr($frame, $idx, $off - $idx) if $off > $idx;
        $aad .= substr($frame, $off, $len);
        $idx = $off + $len;
    }
    $ct .= substr($frame, $idx, $supp_start - $idx) if $supp_start > $idx;

    # 現 epoch と、直前 epoch（10 秒だけ保持）の鍵を順に試す（仕様）
    my $generation = $nonce >> 24;
    my $pt;
SECRET:
    for my $exporter ($self->_decrypt_secrets) {
        my $base = $self->_base_secret_from($exporter, $sender_user_id);
        next unless defined $base;
        for my $g ($generation, ($generation + 1) % 256, ($generation + 255) % 256) {
            my $key = $self->_ratchet_key($sender_user_id, $base, $g);
            next unless defined $key;
            my $full_nonce = NONCE_PREFIX . pack('V', $nonce);
            $pt = eval { aes128_gcm_decrypt_oneshot($key, $full_nonce, $ct, $aad, $tag) };
            last SECRET if defined $pt;
        }
    }
    return $frame unless defined $pt;    # 復号できなければそのまま返す

    # 平文を範囲に戻す
    my $out = '';
    my $src = 0;
    $idx = 0;
    for my $rg (@ranges) {
        my ($off, $len) = @$rg;
        my $n = $off - $idx;
        $out .= substr($pt, $src, $n) if $n > 0;
        $src += $n;
        $out .= substr($frame, $off, $len);
        $idx = $off + $len;
    }
    my $rest = $supp_start - $idx;
    $out .= substr($pt, $src, $rest) if $rest > 0;
    return $out;
}

# ---------------------------------------------------------------- ラチェット

sub _self_base_secret {
    my ($self) = @_;
    return $self->_base_secret_from($self->{send_exporter}, $self->{user_id});
}

# 現在の epoch の base secret
sub _base_secret_for {
    my ($self, $user_id) = @_;
    my $sess = $self->{session} or return undef;
    return $self->_base_secret_from($sess->exporter_secret, $user_id);
}

# sender_base_secret = MLS-Exporter("Discord Secure Frames v0", LE64(uid), 16)
# exporter ごとにキャッシュ（復号は現 epoch と直前 epoch の 2 つだけを見る）
sub _base_secret_from {
    my ($self, $exporter, $user_id) = @_;
    return undef unless defined $exporter && length $exporter;

    my $key   = "$user_id\0" . $exporter;
    my $cache = $self->{base_secrets} ||= {};
    return $cache->{$key} if exists $cache->{$key};

    my $base = media_key_base_secret($exporter, $user_id);
    %$cache = () if keys %$cache >= 8;    # 古い epoch が溜まったら捨てる
    return $cache->{$key} = $base;
}

# 復号に使う exporter（現在の epoch + 直前 epoch）
sub _decrypt_secrets {
    my ($self) = @_;
    my @out;
    my $sess = $self->{session};
    my $cur  = $sess && $sess->exporter_secret;
    push @out, $cur if defined $cur && length $cur;
    my $now = time;
    $self->{key_history} = [
        grep { $_->{until} > $now } @{ $self->{key_history} || [] }
    ];
    push @out, map { $_->{secret} } reverse @{ $self->{key_history} };
    return @out;
}

sub _ratchet_key {
    my ($self, $user_id, $base, $generation) = @_;

    # 世代は 2^24 フレームごとにしか変わらないので、導出済みの鍵を使い回す
    # （キーは base secret のバイト列そのもの。hex 化のコストを省く）
    my $cache = $self->{ratchets}{$user_id}{$base} ||= {};
    return $cache->{$generation} if exists $cache->{$generation};

    my $key = eval { sender_ratchet_key($base, $generation) };
    return undef unless defined $key;
    return $cache->{$generation} = $key;
}

1;

__END__

=head1 NAME

Disperl::Voice::Dave - Discord の E2EE（DAVE）

=head1 SYNOPSIS

    my $dave = Disperl::Voice::Dave->new(
        user_id  => '123456789012345678',
        group_id => '987654321098765432',    # voice channel id（必須）
    );
    $dave->setup_keys;                  # 鍵を生成（保存は呼び出し側の責務）

    # voice gateway からの DAVE メッセージ（JSON は 21/22/24）
    $dave->handle_json($msg)   if $msg->{op} >= 21 && $msg->{op} <= 24;
    $dave->handle_binary($bin) if $binary;

    # 送信キューに積まれた MLS メッセージを WS に流す
    for my $json ($dave->drain_outbound_json) { $ws->send_text($json) }
    for my $bin  ($dave->drain_outbound)      { $ws->send_frame(0x2, $bin) }

    # メディアフレーム
    my $frame = $dave->encrypt_frame($opus);
    my $opus  = $dave->decrypt_frame($frame, $sender_user_id);

=cut
