package Disperl::Voice;
use strict;
use warnings;

our $VERSION = '0.2.0';

use JSON::PP;
use IO::Socket::INET;
use IO::Select;
use Time::HiRes qw(time);
use Disperl::WebSocket;
use Disperl::UInt64 qw(add_u32);
use Disperl::Voice::Crypto qw(aead_xchacha20poly1305_ietf_encrypt);

my $JSON = JSON::PP->new->utf8(1);

# Discord Voice Gateway (v8) + RTP 音声送信。
#
# ドキュメント:
#   https://docs.discord.com/developers/topics/voice-connections.md
#
# 使い方（親プロセス側で VOICE_STATE_UPDATE / VOICE_SERVER_UPDATE を集めて渡す）:
#   my $voice = Disperl::Voice->new(
#       token      => ...,      # VOICE_SERVER_UPDATE の token
#       endpoint   => ...,      # VOICE_SERVER_UPDATE の endpoint
#       server_id  => ...,      # guild id
#       user_id    => ...,      # bot のユーザー ID
#       session_id => ...,      # VOICE_STATE_UPDATE の session_id
#   );
#   $voice->connect;                      # handshake（ブロッキング）
#   $voice->play($source);                # next_frame() を持つ音源
#   while (1) {
#       my $t = $voice->idle_timeout;
#       ... select で待つ ...
#       $voice->pump;                     # 受信 / heartbeat / フレーム送信
#   }
#
# 暗号化は aead_xchacha20_poly1305_rtpsize（voice gateway で常に提供される必須モード）。

my $FRAME_INTERVAL = 0.020;              # opus 20ms フレーム
my $SILENCE_FRAME  = "\xf8\xff\xfe";     # opus の無音フレーム
my $REQUIRED_MODE  = 'aead_xchacha20_poly1305_rtpsize';
my $PAYLOAD_TYPE   = 0x78;               # RTP payload type（opus）
my $TIMESTAMP_INC  = 960;                # 48kHz / 20ms
# 1 メッセージ読み切るための待ち。recv_frame(timeout => 0) は必ず timeout するので
# 正の値を与える（読む見込みがあるときだけ呼ぶ）。
my $WS_READ_TIMEOUT = 0.05;
my $MAX_RECV_PER_PUMP = 20;
# 送信がこれ以上遅れたら追い上げずに現在時刻へ合わせる（音声の早送り防止）
my $MAX_SEND_LAG = 0.5;

# voice gateway v8 の close code（Discord ドキュメント + discord.py
# voice_state.py:676-733）。数値だけだと原因が分からないので名前も出す。
my %CLOSE_NAME = (
    1000 => 'normal closure',
    4001 => 'unknown opcode',
    4002 => 'decode error',
    4003 => 'not authenticated',
    4004 => 'authentication failed',
    4005 => 'already authenticated',
    4006 => 'session no longer valid',
    4007 => 'invalid seq',
    4008 => 'rate limited',
    4009 => 'session timed out',
    4010 => 'unknown protocol',
    4011 => 'disconnected',
    4012 => 'voice server not found',
    4013 => 'unknown protocol',
    4014 => 'voice server crashed / migrated',
    4015 => 'voice server crashed',
    4016 => 'unknown protocol',
    4017 => 'unknown protocol',
    4018 => 'unknown protocol',
    4019 => 'unknown protocol',
    4020 => 'bad request',
    4021 => 'rate limited',
    4022 => 'call terminated',
);

# Resume しても復帰できない code。これは同じ endpoint に繋ぎ直しても
# 4006 になるだけなので、セッションを捨てて owner に新しい
# token+endpoint で入り直させる（voice server 移行にもこれで追従する）。
my %CLOSE_NO_RESUME = map { $_ => 1 } (4006, 4009, 4014, 4015, 4016, 4017, 4021, 4022);

# 同一セッションで Resume を試す上限と、失敗後の最短待ち（秒）
my $MAX_RESUME_TRIES = 2;
my $RESUME_BACKOFF   = 2;

sub new {
    my ($class, %args) = @_;

    for my $k (qw(token endpoint server_id user_id session_id)) {
        die "$k is required\n" unless defined $args{$k} && length $args{$k};
    }

    return bless {
        %args,
        ws_class  => $args{ws_class} // 'Disperl::WebSocket',
        udp_factory => $args{udp_factory},
        timeout   => $args{timeout} // 10,
        # VOICE_SERVER_UPDATE から identify までの待ち（秒）
        settle_time => $args{settle_time},

        state            => 'idle',
        ws               => undef,
        udp              => undef,
        ssrc             => undef,
        secret_key       => undef,
        v                => 8,
        heartbeat_interval => 41.25,
        next_heartbeat   => 0,
        awaiting_ack     => 0,
        seq_seen         => -1,          # v8 の buffered resume 用（受信メッセージの seq）
        resuming         => 0,
        last_seq_ack     => undef,       # heartbeat の seq_ack（未受信のうちは null）
        resume_tries     => 0,           # このセッションでの Resume 試行回数
        resume_after     => 0,           # これより前は Resume しない（秒）

        source           => undef,
        paused           => 0,
        silence_left     => 0,
        end_reason       => undef,       # 無音フレーム送り切った後に on_track_end へ渡す
        speaking         => 0,
        seq              => 0,
        timestamp        => 0,
        nonce            => 0,
        next_frame_at    => 0,
        played_frames    => 0,

        dave             => $args{dave},      # Disperl::Voice::Dave（省略時は無効）
        on_dave          => $args{on_dave},   # DAVE メッセージのログ用フック
        on_op            => $args{on_op},     # 受信 op のログ用フック
        dave_version     => 0,
        dave_enabled     => 0,                # DAVE 交渉済み（op 4 が version > 0）
        dave_send_active => 0,                # 送信を DAVE で包む（can_encrypt で更新）
        dave_transitions => {},               # transition_id => protocol_version
    }, $class;
}

sub state     { $_[0]->{state} }
sub ssrc      { $_[0]->{ssrc} }
sub elapsed   { $_[0]->{played_frames} * $FRAME_INTERVAL }
sub playing   { $_[0]->{source} ? 1 : 0 }
sub paused    { $_[0]->{paused} ? 1 : 0 }

# select 用 fileno（音声 WS と UDP）。未接続なら undef。
sub fh {
    my ($self) = @_;
    return undef unless $self->{ws} && !$self->{ws}->closed;
    my $fh = $self->{ws}{sock} or return undef;
    return fileno($fh);
}

sub udp_fh {
    my ($self) = @_;
    return undef unless $self->{udp};
    return fileno($self->{udp});
}

# ---------------------------------------------------------------- handshake

# 音声 WS + UDP の handshake を済ませる（ブロッキング）。Session Description で完了。
sub connect {
    my ($self) = @_;

    # 任意の待ち（通常は 0）。4006 は「そのセッションが既に使われている/無効」
    # を意味するので、呼び出し側が新しい session_id を取り直す必要がある。
    my $settle = $self->{settle_time} // 0;
    select(undef, undef, undef, $settle) if $settle > 0;

    return $self->_connect_once;
}

# 1 回分の音声 WS ハンドシェイク。
sub _connect_once {
    my ($self) = @_;

    my $endpoint = $self->_endpoint_str;
    $self->_debug("connect endpoint=$endpoint session=" . ($self->{session_id} // 'undef'));

    my $ws = $self->{ws_class}->connect(
        url     => "wss://$endpoint/?v=8",
        timeout => $self->{timeout},
    );
    $self->{ws} = $ws;

    my $hello = $self->_expect(8);
    $self->{v} = $hello->{d}{v} // 8;
    my $raw_interval = ($hello->{d}{heartbeat_interval} // 41250) / 1000;
    # discord.py 準拠：ハートビート間隔は最大 5 秒に制限する
    $self->{heartbeat_interval} = $raw_interval < 5.0 ? $raw_interval : 5.0;

    $self->_send({ op => 0, d => {
        server_id  => "$self->{server_id}",
        user_id    => "$self->{user_id}",
        session_id => $self->{session_id},
        token      => $self->{token},
        # DAVE（E2EE）。dave を渡されたときだけ交渉する
        max_dave_protocol_version => ($self->{dave} ? 1 : 0),
    }});

    my $ready = $self->_expect(2);
    $self->{ssrc}  = $ready->{d}{ssrc};
    my @modes = @{ $ready->{d}{modes} // [] };
    die "voice server does not offer $REQUIRED_MODE\n"
        unless grep { $_ eq $REQUIRED_MODE } @modes;

    $self->_udp_connect($ready->{d}{ip}, $ready->{d}{port});
    my ($ip, $port) = $self->_ip_discovery;
    $ip   = $ready->{d}{ip}   unless defined $ip;
    $port = $ready->{d}{port} unless defined $port;
    $self->{ready_ip}   = $ip;
    $self->{ready_port} = $port;

    # Select Protocol を送信（セッションにつき 1 回）
    $self->_send_select_protocol;

    my $desc = $self->_expect(4);
    $self->{secret_key} = pack('C*', @{ $desc->{d}{secret_key} // [] });
    die "Session Description has no 32-byte secret_key\n"
        unless length($self->{secret_key}) == 32;

    if (my $dave = $self->{dave}) {
        $self->{dave_version} = $desc->{d}{dave_protocol_version} // 0;
        if ($self->{dave_version} > 0) {
            $dave->{protocol_version} = $self->{dave_version};
            $self->{dave_enabled} = 1;
            # 仕様: select_protocol_ack (op 4) が 0 以外の protocol version を
            # 含むときは、クライアントは key package (op 26) を送る
            # key package は op 5 (Speaking) の後に送る（libdave/davey と同じ順序）
        }
    }

    $self->{seq}           = 0;
    $self->{timestamp}     = 0;
    $self->{nonce}         = 0;
    $self->{played_frames} = 0;
    $self->{source}        = undef;
    $self->{paused}        = 0;
    $self->{silence_left}  = 0;
    $self->{end_reason}    = undef;
    $self->{speaking}      = 0;
    $self->{next_frame_at} = 0;
    $self->{awaiting_ack}  = 0;
    $self->{last_seq_ack}  = undef;
    # 新しいセッションなので Resume の試行回数も戻す
    $self->{resume_tries}  = 0;
    $self->{resume_after}  = 0;
    # 新しいセッションなので、op 22 (execute_transition) が来るまでは平文で送る
    $self->{dave_send_active} = 0;
    $self->{dave_transitions} = {};

    # audio を送る前に最低 1 回 Speaking を送る（初期値は無音）
    $self->_send({ op => 5, d => { speaking => 0, delay => 0, ssrc => $self->{ssrc} } });
    # 受信音声は使わないので要求しない（op 15 は voice gateway v5 以降）
    if (($self->{v} // 0) >= 5) {
        $self->_send({ op => 15, d => { any => 0 } });
    }

    # Hello受信後に即座にハートビートを送信（discord.py 準拠）
    $self->_send({ op => 3, d => {
        t       => int(time() * 1000),
        seq_ack => $self->{last_seq_ack},
    }});
    my $now = time;
    $self->{awaiting_ack}    = 1;
    $self->{last_heartbeat_at} = $now;
    $self->{next_heartbeat}  = $now + $self->{heartbeat_interval};

    # 初回の key package（仕様: op 4 が 0 以外の protocol version を返したら送る）
    # DAVE の準備失敗で接続自体を落とさない（音声は transport だけでも通る）
    if (my $dave = $self->{dave}) {
        if (($self->{dave_version} // 0) > 0 && !$ENV{DISPERL_NO_KP}) {
            my $ok = eval { $dave->send_key_package; $self->_flush_dave; 1 };
            unless ($ok) {
                my $err = $@ || 'key package failed';
                $err =~ s/\s+\z//;
                $self->_report("DAVE: $err");
            }
        }
    }

    $self->{state} = 'ready';
    my $cb = $self->{on_state};
    if ($cb) { my $ok = eval { $cb->('ready'); 1 }; $self->_report($@) unless $ok; }
    return 1;
}

# ---------------------------------------------------------------- sources

# 音源をセットして再生を始める。$source は next_frame() と done を持つオブジェクト。
sub play {
    my ($self, $source) = @_;
    die "voice is not ready\n" unless $self->{state} eq 'ready';
    die "source must provide next_frame\n"
        unless ref $source && $source->can('next_frame');

    $self->{source}        = $source;
    $self->{paused}        = 0;
    $self->{silence_left}  = 0;
    $self->{end_reason}    = undef;
    $self->{next_frame_at} = time;
    return 1;
}

# 再生をやめる（5 フレームの無音を送ってから on_track_end('stopped') を出す）。
sub stop_source {
    my ($self) = @_;
    return 0 unless $self->{source} || $self->{silence_left};
    $self->{source}     = undef;
    $self->{paused}     = 0;
    $self->{silence_left} = 5 unless $self->{silence_left} > 5;
    $self->{end_reason} = 'stopped';
    return 1;
}

sub pause {
    my ($self) = @_;
    return 0 unless $self->{source} && !$self->{paused};
    $self->{paused}       = 1;
    $self->{silence_left} = 5;
    return 1;
}

sub resume {
    my ($self) = @_;
    return 0 unless $self->{paused};
    $self->{paused}       = 0;
    $self->{silence_left} = 0;
    $self->{end_reason}   = undef;
    $self->{next_frame_at} = time;
    return 1;
}

# 接続を閉じる（VC から出る際は親側で gateway の op 4 も送ること）。
sub disconnect {
    my ($self) = @_;
    $self->{state}  = 'idle';
    $self->{source} = undef;
    if (my $ws = $self->{ws}) {
        eval { $ws->close(1000) };
    }
    $self->{ws} = undef;
    if (my $udp = $self->{udp}) {
        eval { $udp->close };
    }
    $self->{udp} = undef;
    return 1;
}

# ---------------------------------------------------------------- pump

# 次のイベント（フレーム送信 or heartbeat）までの秒数。接続が無ければ undef。
sub idle_timeout {
    my ($self, $now) = @_;
    $now = time unless defined $now;

    return undef unless $self->{ws} && !$self->{ws}->closed;

    my $t = $self->{next_heartbeat} - $now;
    if ($self->{state} eq 'ready') {
        # 送る予定があるときだけフレーム締め切りを見る。送るものが無いのに
        # next_frame_at（過去のまま）を使うと待ち時間 0 になり、select が
        # 即座に戻って 100% CPU のスピンになる
        my $busy = $self->{paused}
            ? ($self->{silence_left} // 0) > 0
            : ($self->{source} || ($self->{silence_left} // 0) > 0);
        if ($busy) {
            my $f = $self->{next_frame_at} - $now;
            $t = $f if defined $f && $f < $t;
        }
    }
    $t = 0 if $t < 0;
    $t = 0.05 if $t > 0.05;   # 受信漏れを避けるため上限は短めに
    return $t;
}

# idle_timeout の別名
sub next_wakeup { $_[0]->idle_timeout($_[1]) }

# 1 ステップ進める。受信（ノンブロッキング）/ heartbeat / フレーム送信。
sub pump {
    my ($self, $now) = @_;
    $now = time unless defined $now;

    return unless $self->{ws} && !$self->{ws}->closed;

    # 受信（1 回の pump で最大 $MAX_RECV_PER_PUMP メッセージ）
    my $count = 0;
    while ($count++ < $MAX_RECV_PER_PUMP) {
        # 読むデータが無いときに recv_frame を呼ぶと timeout で戻るだけなので避ける
        last unless $self->_ws_pending;
        my $frame = eval { $self->{ws}->recv_frame(timeout => $WS_READ_TIMEOUT) };
        if (my $err = $@) {
            # timeout 以外のエラーは切れた扱いにする
            $self->_reconnect("voice ws error: $err");
            return;
        }
        last unless $frame;
        if ($frame->{opcode} == 8) {
            my $code = $frame->{code};
            my $name = defined $code ? ($CLOSE_NAME{$code} // 'unknown') : 'no code';
            warn "[voice] WS close frame: code=" . ($code // '?') . " ($name)"
                . (defined $frame->{reason} && length $frame->{reason}
                    ? " reason=$frame->{reason}" : '')
                . ' endpoint=' . $self->_endpoint_str . "\n";
            # 4006/4009/4014 など Resume で戻れない code は _reconnect 側で
            # セッションを捨てて disconnected を報告する
            $self->_reconnect('voice ws closed (code ' . ($code // '?') . ')', code => $code);
            return;
        }
        if ($frame->{opcode} == 2) {
            $self->_handle_binary($frame->{payload});
            next;
        }
        my $msg = eval { $JSON->decode($frame->{payload}) };
        warn "[voice] WS recv: op=" . ($msg->{op}//'?') . " seq=" . ($msg->{seq}//'-') . "\n"
            if ref $msg eq 'HASH' && $ENV{DISPERL_VOICE_DEBUG};
        $self->_handle($msg) if ref $msg eq 'HASH';
    }

    my $flush_err = eval { $self->_flush_dave; 1 };
    unless ($flush_err) {
        my $err = $@ || 'flush dave failed';
        $err =~ s/\s+\z//;
        $self->_reconnect("voice ws error: $err");
        return;
    }

    # ゾンビ検知: discord.py 準拠。heartbeat_timeout=60秒で ACK 未受信なら切断
    if ($self->{awaiting_ack} && $now - $self->{last_heartbeat_at} > 60) {
        $self->_reconnect('heartbeat ACK not received');
        return;
    }

    if ($now >= $self->{next_heartbeat}) {
        # 受信 seq がまだ無いうちは null（discord.py 準拠）
        $self->_send({ op => 3, d => {
            t       => int($now * 1000),
            seq_ack => $self->{last_seq_ack},
        }});
        $self->{awaiting_ack}    = 1;
        $self->{last_heartbeat_at} = $now;
        $self->{next_heartbeat}  = $now + $self->{heartbeat_interval};
    }

    my $send_err = eval { $self->_send_frames($now) if $self->{state} eq 'ready'; 1 };
    unless ($send_err) {
        my $err = $@ || 'send frames failed';
        $err =~ s/\s+\z//;
        $self->_reconnect("voice ws error: $err");
        return;
    }
    return 1;
}

sub _handle {
    my ($self, $msg) = @_;

    my $op = $msg->{op} // -1;
    $self->{on_op}->($op, $msg->{d}) if $self->{on_op} && $op != 6 && $op != 11 && $op != 5;
    $self->{seq_seen} = $msg->{seq} if defined $msg->{seq};
    $self->{last_seq_ack} = $msg->{seq} if defined $msg->{seq};

    if ($op >= 21 && $op <= 24) {   # DAVE の JSON メッセージ
        $self->{on_dave}->($msg) if $self->{on_dave};
        $self->_track_transition_json($msg);
        $self->{dave}->handle_json($msg) if $self->{dave};
        $self->_refresh_dave_send;
        $self->_flush_dave;
        return 1;
    }

    if ($op == 6) {                 # Heartbeat ACK
        $self->{awaiting_ack} = 0;
    } elsif ($op == 9) {            # Resumed
        $self->{resuming} = 0;
        $self->{state}    = 'ready';
        $self->{awaiting_ack} = 0;
        $self->{next_heartbeat} = time + $self->{heartbeat_interval} * 0.5;
        # Resume 後は Select Protocol を送信しない（セッションは維持される）
    } elsif ($op == 5 || $op == 13) {
        # 他ユーザーの Speaking / ClientDisconnect。受信音声は使わない。
    }
    return 1;
}

# DAVE のバイナリメッセージ（op 20-31）
sub _handle_binary {
    my ($self, $payload) = @_;

    # 受信バイナリは uint16 seq || uint8 opcode || payload（Resume の seq_ack に使う）
    if (length($payload) >= 3) {
        my $seq = unpack('n', $payload);
        $self->{seq_seen}     = $seq;
        $self->{last_seq_ack} = $seq;
        my $op = unpack('x2 C', $payload);
        # op 29/30 は uint16 transition_id を持つ。op 22 が来るまで送信は切り替えない
        if (($op == 29 || $op == 30) && length($payload) >= 5) {
            my $tid = unpack('x3 n', $payload);
            $self->{dave_transitions}{$tid} = $self->{dave_version} // 0 if $tid != 0;
        }
    }

    my $dave = $self->{dave} or return 1;

    my $ok = eval { $dave->handle_binary($payload); 1 };
    unless ($ok) {
        my $err = $@ || 'dave binary failed';
        $err =~ s/\s+\z//;
        $self->_report("DAVE: $err");
    }
    $self->_refresh_dave_send;
    $self->_flush_dave;
    return 1;
}

# 送信を DAVE で包んでよいか。Dave.pm に現在 epoch の送信鍵があるかで決める。
# op 22 待ちの間は send_exporter が旧 epoch のままなので切り替わらない。
# 初期グループ (transition_id 0) は Dave.pm が op 29/30 の時点で鍵を入れる。
sub _refresh_dave_send {
    my ($self) = @_;
    my $dave = $self->{dave} or return 0;
    my $can  = eval { $dave->can_encrypt } ? 1 : 0;
    $self->{dave_send_active} = $can;
    return $can;
}

# DAVE の JSON 遷移（op 21 prepare / op 22 execute）を Voice 側でも追跡する。
# 仕様: 送信側が新しい epoch の鍵ラチェットを使うのは op 22 を受けてから。
# それまでは前の epoch（初期化前なら transport-only）でメディアを送り続ける。
sub _track_transition_json {
    my ($self, $msg) = @_;

    my $op  = $msg->{op} // -1;
    my $tid = $msg->{d}{transition_id} // 0;

    if ($op == 21) {                      # prepare_transition
        my $ver = $msg->{d}{protocol_version} // $self->{dave_version} // 0;
        if ($tid == 0) {
            # 初期化遷移は即実行してよい（仕様: transition_id 0）
            $self->{dave_send_active} = $ver > 0 ? 1 : 0;
            $self->{dave_version}     = $ver if $ver > 0;
        } else {
            $self->{dave_transitions}{$tid} = $ver;
        }
    } elsif ($op == 22) {                 # execute_transition
        my $ver;
        if ($tid == 0) {
            $ver = $self->{dave_version} // 0;
        } else {
            $ver = delete $self->{dave_transitions}{$tid};
            unless (defined $ver) {
                # discord.py / libdave と同じく、未知の transition_id は実行しない
                $self->_report("DAVE: execute_transition for unknown id $tid");
                return 0;
            }
        }
        $self->{dave_send_active} = $ver > 0 ? 1 : 0;
        $self->{dave_version}     = $ver if $ver > 0;
    }
    return 1;
}

# WS に読むべきデータがあるか。recv_frame(timeout => 0) は read せずに timeout する
# 実装（_read_more が remain <= 0 で die する）なので、事前に確認する。
sub _ws_pending {
    my ($self) = @_;

    my $ws = $self->{ws} or return 0;
    my $sock = eval { $ws->{sock} };
    return 1 unless $sock;                         # sock が分からない実装（テスト用 fake）
    return 1 if length(eval { $ws->{buf} } // ''); # 内部バッファに未処理フレームが残っている
    return 1 if eval { $sock->pending };           # SSL の復号済みデータ
    return IO::Select->new($sock)->can_read(0) ? 1 : 0;
}

# DAVE が送りたがっているメッセージを WS に流す
sub _flush_dave {
    my ($self) = @_;
    my $dave = $self->{dave} or return 1;
    my $ws = $self->{ws} or return 1;
    return 1 if $ws->closed;

    for my $json ($dave->drain_outbound_json) {
        my $ok = eval { $ws->send_text($json); 1 };
        next if $ok;
        my $err = $@ || 'send failed';
        $err =~ s/\s+\z//;
        $self->_report("DAVE send error: $err");
    }
    for my $bin ($dave->drain_outbound) {
        warn sprintf("[dave] send bin op=%d len=%d\n", unpack('C',$bin), length $bin)
            if $ENV{DISPERL_DAVE_DEBUG};
        my $ok = eval { $ws->send_frame(0x2, $bin); 1 };
        next if $ok;
        my $err = $@ || 'send failed';
        $err =~ s/\s+\z//;
        $self->_report("DAVE send error: $err");
    }
    return 1;
}

# Select Protocol を送信（セッションにつき 1 回、connect / Resume 後に必須）
sub _send_select_protocol {
    my ($self) = @_;

    my $ip   = $self->{ready_ip}   // '';
    my $port = $self->{ready_port} // 0;
    return unless $ip && $port;

    $self->_send({ op => 1, d => {
        protocol => 'udp',
        data     => { address => $ip, port => $port, mode => $REQUIRED_MODE },
    }});
    return 1;
}

# ---------------------------------------------------------------- frames

sub _send_frames {
    my ($self, $now) = @_;

    # 大きく遅れた場合（yt-dlp 待ちなどでイベントループが止まった）は追い上げない
    if ($now - $self->{next_frame_at} > $MAX_SEND_LAG) {
        $self->{next_frame_at} = $now;
    }

    my $budget = 10;    # 遅延からの追い上げ上限
    while ($now >= $self->{next_frame_at} && $budget-- > 0) {
        my $opus;

        # 一時停止中は無音だけを送り、残りが尽きたら止まる
        if ($self->{paused}) {
            last unless $self->{silence_left} > 0;
            $self->_send_opus($SILENCE_FRAME);
            $self->{silence_left}--;
            $self->_set_speaking(0) if $self->{silence_left} == 0;
            $self->{next_frame_at} += $FRAME_INTERVAL;
            next;
        }

        if (my $src = $self->{source}) {
            if ($src->can('done') && $src->done) {
                $self->{source}      = undef;
                $self->{silence_left} = 5;
                $self->{end_reason}  = 'finished';
            } else {
                my $ok = eval { $opus = $src->next_frame; 1 };
                unless ($ok) {
                    my $err = $@ || 'source error';
                    $err =~ s/\s+\z//;
                    $self->_report($err);
                    $self->{source}      = undef;
                    $self->{silence_left} = 5;
                    $self->{end_reason}  = 'error';
                }
            }
        }

        if (defined $opus) {
            $self->_set_speaking(1);
            $self->_send_opus($opus);
            $self->{played_frames}++;
        } elsif ($self->{silence_left} > 0) {
            $self->_send_opus($SILENCE_FRAME);
            $self->{silence_left}--;
            if ($self->{silence_left} == 0) {
                $self->_set_speaking(0);
                if (defined(my $reason = $self->{end_reason})) {
                    $self->{end_reason} = undef;
                    my $cb = $self->{on_track_end};
                    if ($cb) {
                        my $ok = eval { $cb->($reason); 1 };
                        $self->_report($@) unless $ok;
                    }
                }
            }
        } else {
            # 送るものが無い：締め切りを過去のままにしない（idle_timeout のスピン防止）
            $self->{next_frame_at} = $now + $FRAME_INTERVAL;
            last;    # 送るべきものが無い
        }

        $self->{next_frame_at} += $FRAME_INTERVAL;
    }
    return 1;
}

# RTP パケット構築（docs: Voice Packet Structure）。
#   header: 0x80 0x78 seq(2BE) timestamp(4BE) ssrc(4BE)
#   nonce : 24 バイト。先頭 4 バイト = 32bit インクリメント値（big endian）、残り 0
#   packet: header || (音声 + Poly1305 tag) || nonce の先頭 4 バイト
#   AAD   = RTP header
sub _send_opus {
    my ($self, $opus) = @_;

    my $header = pack('CCnNN', 0x80, $PAYLOAD_TYPE,
        $self->{seq}, $self->{timestamp}, $self->{ssrc});

    my $nonce = "\x00" x 24;
    substr($nonce, 0, 4) = pack('N', $self->{nonce} & 0xffffffff);

    # DAVE 有効時は E2EE で包んでから transport 暗号をかける。
    # 包めるかは Dave.pm の送信鍵の有無で決める（op 22 待ちは旧 epoch のまま）。
    my $payload = $opus;
    if ($self->{dave} && $self->_refresh_dave_send) {
        $payload = $self->{dave}->encrypt_frame($opus);
    }

    my $encrypted = aead_xchacha20poly1305_ietf_encrypt(
        $payload, $header, $nonce, $self->{secret_key});

    my $pkt  = $header . $encrypted . substr($nonce, 0, 4);
    my $sent = $self->{udp}->send($pkt);
    $self->_report("voice: udp send failed: $!") unless defined $sent;
    $self->_report("voice: udp short send " . ($sent // 0) . "/" . length($pkt))
        if defined $sent && $sent != length $pkt;

    # 送信トレース（DISPERL_OPUS_TRACE=path）。ペーシングと欠落の実測用。
    if (my $trace = $ENV{DISPERL_OPUS_TRACE}) {
        my $tf = $self->{_trace_fh};
        if (!$tf) {
            if (open my $nh, '>>', $trace) {
                $nh->autoflush(1);
                $tf = $self->{_trace_fh} = $nh;
            }
        }
        printf {$tf} "%.6f %d %d %d\n", time, $self->{seq}, length($opus), length($pkt)
            if $tf;
    }

    $self->{seq}       = ($self->{seq} + 1) & 0xffff;
    $self->{timestamp} = add_u32($self->{timestamp}, $TIMESTAMP_INC);
    $self->{nonce}     = add_u32($self->{nonce}, 1);
    return 1;
}

sub _set_speaking {
    my ($self, $on) = @_;
    $on = $on ? 1 : 0;
    return if $self->{speaking} == $on;
    $self->{speaking} = $on;
    $self->_send({ op => 5, d => { speaking => $on, delay => 0, ssrc => $self->{ssrc} } });
    return 1;
}

# ---------------------------------------------------------------- internals

sub _send {
    my ($self, $payload) = @_;

    return 0 unless $self->{ws} && !$self->{ws}->closed;

    my $ok = eval { $self->{ws}->send_text($JSON->encode($payload)); 1 };
    unless ($ok) {
        my $err = $@ || 'send failed';
        $err =~ s/\s+\z//;
        $self->_report("WebSocket write error: $err");
        $self->_reconnect("voice ws write error: $err");
        return 0;
    }
    return 1;
}

# 指定 op のメッセージを待つ（connect 中のブロッキング待ち）。
sub _expect {
    my ($self, $want) = @_;

    while (1) {
        my $frame = $self->{ws}->recv_frame(timeout => $self->{timeout});
        die "voice ws closed while waiting for op $want (code "
            . ($frame->{code} // '?') . ")\n"
            if $frame && $frame->{opcode} == 8;
        die "Timed out waiting for voice op $want\n" unless $frame;

        if ($frame->{opcode} == 2) {
            $self->_handle_binary($frame->{payload});
            next;
        }

        my $msg = eval { $JSON->decode($frame->{payload}) };
        next unless ref $msg eq 'HASH';

        my $op = $msg->{op} // -1;
        $self->{seq_seen} = $msg->{seq} if defined $msg->{seq};

        # DAVE の JSON メッセージ（21/22/24）を処理
        if ($op >= 21 && $op <= 24 && $self->{dave}) {
            $self->_track_transition_json($msg);
            $self->{dave}->handle_json($msg);
            $self->_refresh_dave_send;
            $self->_flush_dave;
            next;
        }

        return $msg if $op == $want;
        # 待っている間に来た他のメッセージは無視（Speaking など）
    }
}

sub _udp_connect {
    my ($self, $ip, $port) = @_;

    if (my $factory = $self->{udp_factory}) {
        $self->{udp} = $factory->($ip, $port);
        return 1;
    }

    $self->{udp} = IO::Socket::INET->new(
        PeerAddr => $ip,
        PeerPort => $port,
        Proto    => 'udp',
        Timeout  => $self->{timeout},
    ) or die "voice UDP connect failed ($ip:$port): $!\n";
    $self->{udp}->blocking(0);
    return 1;
}

# IP Discovery（NAT 越け）。外部 IP とポートを得る。
sub _ip_discovery {
    my ($self) = @_;

    my $req = pack('nn N a64 n', 0x1, 70, $self->{ssrc}, '', 0);

    for (1 .. 5) {
        $self->{udp}->send($req);
        next unless $self->_udp_can_read(1.0);
        my $buf = '';
        $self->{udp}->recv($buf, 256);
        next unless length($buf) >= 74;
        my ($ip, $port) = $self->_parse_discovery($buf);
        return ($ip, $port) if defined $ip;
    }
    return (undef, undef);
}

sub _udp_can_read {
    my ($self, $timeout) = @_;
    my $udp = $self->{udp};
    # テスト用 fake は can_read を持つ
    return $udp->can_read($timeout) if ref $udp && $udp->can('can_read');
    return IO::Select->new($udp)->can_read($timeout);
}

sub _parse_discovery {
    my ($self, $buf) = @_;

    my ($type) = unpack('n', $buf);
    return (undef, undef) unless $type == 0x2;

    my ($ip)   = unpack('x8 Z64', $buf);
    my ($port) = unpack('x72 n', $buf);
    return ($ip, $port);
}

# 接続が切れたら復旧する。Resume で戻れる code だけ 1 回 Resume し、
# それ以外（4006/4009/4014-4017/4022 など）はセッションを丸ごと捨てて
# disconnected を報告する。owner は新しい token+endpoint で入り直すので、
# voice server が移行しても古い endpoint に戻ることはない。
# 戻り値 1 = Resume で復帰、0 = セッション破棄（owner の再 identify 待ち）。
sub _reconnect {
    my ($self, $reason, %opt) = @_;

    my $ws = $self->{ws};
    $self->{ws} = undef;
    eval { $ws->close(1000) } if $ws;

    my $code  = $opt{code};
    my $now   = time;
    my $tries = $self->{resume_tries} // 0;

    my $can_resume = defined $self->{session_id}
        && defined $self->{secret_key}
        && !$self->_resume_pointless($code)
        && $tries < $MAX_RESUME_TRIES
        && $now >= ($self->{resume_after} // 0);

    if ($can_resume) {
        $self->{resume_tries} = $tries + 1;
        $self->{resume_after} = $now + $RESUME_BACKOFF * ($tries + 1);
        $self->{resume_error} = undef;
        if ($self->_resume) {
            # 成功したら試行回数を戻す（次に落ちても 1 回は Resume できる）
            $self->{resume_tries} = 0;
            $self->{resume_after} = 0;
            $self->_report("voice: reconnected ($reason)");
            return 1;
        }
        # Resume 自体が落ちた（4006/4009 など）。理由に残す
        $reason .= ' / resume failed: ' . ($self->{resume_error} // 'unknown');
    } elsif (!$self->_resume_pointless($code) && defined $code) {
        $self->_debug("resume skipped: tries=$tries next=" . ($self->{resume_after} // 0));
    }

    return $self->_teardown($reason);
}

# close code が Resume で復帰できない種類か。
sub _resume_pointless {
    my ($self, $code) = @_;
    return 0 unless defined $code && $code =~ /\A\d+\z/;
    return $CLOSE_NO_RESUME{$code} ? 1 : 0;
}

# セッション固有の状態を全部捨てて disconnected を報告する。
# endpoint/token は owner が新しい VOICE_SERVER_UPDATE で入れ替える。
sub _teardown {
    my ($self, $reason) = @_;

    $self->_debug('teardown endpoint=' . $self->_endpoint_str
        . ' session=' . ($self->{session_id} // 'undef'));

    my $ws = $self->{ws};
    $self->{ws} = undef;
    eval { $ws->close(1000) } if $ws;
    my $udp = $self->{udp};
    $self->{udp} = undef;
    eval { $udp->close } if $udp && eval { $udp->can('close') };

    # セッション・transport の状態は次のセッションに持ち越さない
    $self->{session_id}   = undef;
    $self->{seq_seen}     = undef;
    $self->{last_seq_ack} = undef;
    $self->{secret_key}   = undef;
    $self->{ssrc}         = undef;
    $self->{ready_ip}     = undef;
    $self->{ready_port}   = undef;
    $self->{speaking}     = 0;
    $self->{awaiting_ack} = 0;
    $self->{resuming}     = 0;
    $self->{resume_tries} = 0;
    $self->{resume_after} = 0;
    # DAVE は新セッションで作り直す（group_id は VC id なので変わらない）
    $self->{dave_enabled}     = 0;
    $self->{dave_version}     = 0;
    $self->{dave_send_active} = 0;
    $self->{dave_transitions} = {};

    $self->{state} = 'disconnected';
    if (my $cb = $self->{on_state}) {
        my $ok = eval { $cb->('disconnected', $reason); 1 };
        $self->_report($@) unless $ok;
    }
    return 0;
}

# 実際に接続する endpoint（host:port 正規化）。ログと Resume で共用する。
sub _endpoint_str {
    my ($self) = @_;
    my $ep = $self->{endpoint} // '';
    $ep =~ s{^[a-z]+://}{};
    $ep .= ':443' if $ep !~ /:\d+\z/;
    return $ep;
}

sub _debug {
    my ($self, $msg) = @_;
    warn "[voice] $msg\n" if $ENV{DISPERL_VOICE_DEBUG};
}

# 新しい WS で op 7 Resume。成功なら op 9 Resumed で ready に戻る。
# Resume は選択済みプロトコルを保持するので Select Protocol の再送はしない。
sub _resume {
    my ($self) = @_;

    return 0 unless $self->{secret_key};

    my $endpoint = $self->_endpoint_str;
    $self->_debug("resume endpoint=$endpoint session=" . ($self->{session_id} // 'undef'));

    my $ok = eval {
        my $ws = $self->{ws_class}->connect(
            url     => "wss://$endpoint/?v=8",
            timeout => $self->{timeout},
        );
        $self->{ws} = $ws;
        $self->_expect(8);
        $self->_send({ op => 7, d => {
            server_id  => "$self->{server_id}",
            session_id => $self->{session_id},
            token      => $self->{token},
            seq_ack    => $self->{seq_seen},
        }});
        $self->_expect(9);
        $self->{resuming} = 1;
        my $now = time;
        $self->{awaiting_ack}    = 0;
        $self->{last_heartbeat_at} = $now;
        $self->{next_heartbeat}  = $now + $self->{heartbeat_interval};
        1;
    };
    unless ($ok) {
        my $err = $@ || 'resume failed';
        $err =~ s/\s+\z//;
        $self->{resume_error} = $err;
        $self->_report("voice resume failed: $err");
        my $ws = $self->{ws};
        $self->{ws} = undef;
        eval { $ws->close(1000) } if $ws;
    }
    return $ok ? 1 : 0;
}

sub _report {
    my ($self, $message) = @_;

    if ($self->{on_error}) {
        my $ok = eval { $self->{on_error}->($message); 1 };
        warn "voice on_error failed: $@" unless $ok;
        return;
    }
    warn(($message =~ /\n\z/) ? $message : "$message\n");
}

1;

__END__

=head1 NAME

Disperl::Voice - Discord 音声接続（voice gateway v8 + RTP 送信）

=head1 SYNOPSIS

    use Disperl::Voice;

    my $voice = Disperl::Voice->new(
        token      => $voice_token,     # VOICE_SERVER_UPDATE
        endpoint   => $endpoint,
        server_id  => $guild_id,
        user_id    => $bot_user_id,
        session_id => $session_id,      # VOICE_STATE_UPDATE
        on_state     => sub { ... },
        on_track_end => sub { ... },
        on_error     => sub { ... },
    );

    $voice->connect;                 # handshake（ブロッキング）
    $voice->play($track);            # next_frame() / done を持つ音源オブジェクト
    $voice->pause; $voice->resume; $voice->stop_source;

    # イベントループ側
    my $timeout = $voice->idle_timeout // 1;
    ... select で待ったあと ...
    $voice->pump;

=head1 DESCRIPTION

disperl（Disperl::WebSocket を流用）に音声チャンネル対応を足すモジュール。

- 音声 WS: identify / ready / select protocol / session description / heartbeat(v8, seq_ack) / resume
- UDP: IP Discovery、RTP パケット送信
- 暗号化: C<aead_xchacha20_poly1305_rtpsize>（Disperl::Voice::Crypto、依存なし）
- 音声: opus 20ms フレーム、無音フレーム補間、Speaking 更新
- DAVE (E2EE): C<dave> を渡すと identify で version 1 を提示し、op 21/22/23/24/29/30 を
  追跡する。送信フレームを E2EE で包むのは op 22 (execute_transition) を受けてから

=head1 NOTES

- VC への参加 / 退出はメイン gateway の op 4（Voice State Update）で行う。
  REST の voice-states PATCH は stage チャンネル専用なので使えない。
- Select Protocol はセッションにつき 1 回だけ送る（Resume 後も再送しない）。
- op 22 が来るまで（E2EE の初期化が完了するまでは）transport 暗号だけの平文フレームを送る。
  受信側は passthrough なので復号でき、op 22 以降は新しい epoch の鍵で包む。
- C<Disperl::WebSocket::recv_frame(timeout =E<gt> 0)> は read せずに timeout するので、
  C<pump> は IO::Select で可読を確かめてから読む。

=cut
