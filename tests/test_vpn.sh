#!/usr/bin/env bash
# Tests de ./vpn con dobles (tests/fakebin/): sin root, sin red, sin openvpn real.
# Uso: bash tests/test_vpn.sh [test_nombre ...]
T="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export VPN="${VPN:-$(cd "$T/.." && pwd)/vpn}"

fail()                { echo "    $*" >&2; FAILED=1; }
assert_eq()           { [[ "$1" == "$2" ]] || fail "esperaba [$2], obtuve [$1]"; }
assert_contains()     { [[ "$1" == *"$2"* ]] || fail "falta [$2] en: $1"; }
assert_not_contains() { [[ "$1" != *"$2"* ]] || fail "sobra [$2] en: $1"; }
assert_exit()         { [[ "$rc" == "$1" ]] || fail "exit esperado $1, obtuve $rc (salida: $out)"; }
run_vpn()             { out=$("$VPN" "$@" 2>&1 </dev/null); rc=$?; }

setup() {
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/ovpnctl-test.XXXXXX"); export TMP
  export VPN_ROOT="$TMP/root" VPN_STATE_DIR="$TMP/state" VPN_CACHE_DIR="$TMP/cache"
  export VPN_PLATFORM_FILE="$TMP/platform" VPN_IPINFO_PIDFILE="$TMP/ipinfo.pid"
  export VPN_SUDO="" VPN_OPENVPN=fake-openvpn VPN_TIMEOUT=3
  export FAKE_FZF_LOG="$TMP/fzf.log" FAKE_TUN_FILE="$TMP/tun" FAKE_ARGS_FILE="$TMP/args"
  export FAKE_SUDO_LOG="$TMP/sudo.log"
  unset FAKE_MODE FAKE_FZF_CANCEL FAKE_FZF_PICK FAKE_OTHER_TUN FAKE_SUDO_V_RC VPN_CGROUP_SKIP
  export PATH="$T/fakebin:$PATH"
  mkdir -p "$TMP/work" && cd "$TMP/work"
}
teardown() {
  pkill -x fake-openvpn 2>/dev/null
  [[ -f $VPN_IPINFO_PIDFILE ]] && kill "$(cat "$VPN_IPINFO_PIDFILE")" 2>/dev/null
  sleep 0.1; cd /; rm -rf "$TMP"
}

# ---------- Task 1: perfiles y ayuda ----------
test_lists_cwd()        { touch a.ovpn b.ovpn; out=$(source "$VPN"; list_profiles)
                          assert_eq "$out" "$PWD/a.ovpn"$'\n'"$PWD/b.ovpn"; }
test_fallback_root()    { mkdir -p "$VPN_ROOT"/HTB "$VPN_ROOT"/THM; touch "$VPN_ROOT"/HTB/x.ovpn "$VPN_ROOT"/THM/y.ovpn
                          out=$(source "$VPN"; list_profiles); assert_eq "$(grep -c . <<<"$out")" 2; }
test_no_profiles()      { run_vpn; assert_exit 1; assert_contains "$out" "No hay .ovpn"; }
test_exact_name_wins()  { touch machines_us-2.ovpn 'machines_us-2(1).ovpn'
                          out=$(source "$VPN"; resolve_profile machines_us-2)
                          assert_eq "$out" "$PWD/machines_us-2.ovpn"; assert_eq "$(cat "$FAKE_FZF_LOG" 2>/dev/null)" ""; }
test_single_match()     { touch machines_us-2.ovpn machines_us-4.ovpn
                          out=$(source "$VPN"; resolve_profile US-4)
                          assert_eq "$out" "$PWD/machines_us-4.ovpn"; assert_eq "$(cat "$FAKE_FZF_LOG" 2>/dev/null)" ""; }
test_multi_match_fzf()  { touch machines_us-2.ovpn 'machines_us-2(1).ovpn' machines_us-4.ovpn
                          out=$(source "$VPN"; resolve_profile us-2)
                          assert_eq "$(wc -l <"$FAKE_FZF_LOG")" 2; assert_contains "$out" "machines_us-2"; }
test_no_match()         { touch a.ovpn; run_vpn zzz; assert_exit 1; assert_contains "$out" "Ningún perfil coincide con 'zzz'"; }
test_file_arg()         { touch a.ovpn; out=$(source "$VPN"; resolve_profile ./a.ovpn); assert_eq "$out" "$PWD/a.ovpn"; }
test_fzf_cancel()       { touch a.ovpn b.ovpn; FAKE_FZF_CANCEL=1 run_vpn; assert_exit 1; assert_contains "$out" "Cancelado"; }
test_resolve_parens_spaces() { touch 'mi vpn (1).ovpn' otro.ovpn
                          out=$(source "$VPN"; resolve_profile 'vpn (1)'); assert_eq "$out" "$PWD/mi vpn (1).ovpn"; }
test_help()             { run_vpn help; assert_exit 0; assert_contains "$out" "vpn off"; assert_contains "$out" "vpn status"; }

# ---------- Task 2: conectar / desconectar ----------
test_connect_ok()        { touch x.ovpn; run_vpn x; assert_exit 0; assert_contains "$out" "10.10.14.7"; assert_contains "$out" "x.ovpn"
                           assert_eq "$(pgrep -cx fake-openvpn)" 1; assert_contains "$(cat "$FAKE_ARGS_FILE")" "$PWD/x.ovpn"
                           grep -qx -- "--cd" "$FAKE_ARGS_FILE" || fail "falta --cd"; grep -qxF "$PWD" "$FAKE_ARGS_FILE" || fail "--cd mal"; }
test_connect_parens()    { touch 'machines_us-2(1).ovpn'; run_vpn '(1)'; assert_exit 0
                           grep -qxF "$PWD/machines_us-2(1).ovpn" "$FAKE_ARGS_FILE" || fail "argv roto"; }
test_connect_replaces()  { touch a.ovpn b.ovpn; run_vpn a; p1=$(cat "$VPN_STATE_DIR/openvpn.pid"); run_vpn b; assert_exit 0
                           [[ ! -d /proc/$p1 ]] || fail "sigue vivo"; assert_eq "$(pgrep -cx fake-openvpn)" 1; }
test_kills_foreign()     { touch x.ovpn; FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                           f=$(cat "$TMP/f.pid"); run_vpn x; assert_exit 0; [[ ! -d /proc/$f ]] || fail "foráneo vivo"; }
test_authfail()          { touch x.ovpn; FAKE_MODE=authfail run_vpn x; assert_exit 1; assert_contains "$out" "AUTH_FAILED"
                           assert_eq "$(pgrep -cx fake-openvpn)" 0; [[ ! -s $VPN_STATE_DIR/openvpn.pid ]] || fail "pidfile quedó"; }
test_timeout()           { touch x.ovpn; VPN_TIMEOUT=1 FAKE_MODE=hang run_vpn x; assert_exit 1; assert_contains "$out" "No conectó en 1 s"
                           assert_eq "$(pgrep -cx fake-openvpn)" 0; }
test_openvpn_dies()      { touch x.ovpn; start=$SECONDS; VPN_TIMEOUT=10 FAKE_MODE=die run_vpn x; assert_exit 1
                           assert_contains "$out" "Options error"; (( SECONDS - start < 3 )) || fail "esperó el timeout"; }
test_sudo_fails()        { touch x.ovpn; VPN_SUDO=false run_vpn x; assert_exit 1; assert_contains "$out" "sudo falló"
                           assert_eq "$(pgrep -cx fake-openvpn)" 0; [[ ! -e $VPN_STATE_DIR/openvpn.pid ]] || fail "pidfile creado"; }
test_off()               { touch x.ovpn; run_vpn x; run_vpn off; assert_exit 0; assert_contains "$out" "Desconectado"
                           assert_eq "$(pgrep -cx fake-openvpn)" 0; [[ ! -e $FAKE_TUN_FILE ]] || fail "tun quedó"; }
test_off_nothing()       { run_vpn off; assert_exit 0; assert_contains "$out" "No había VPN activa"; }
test_stale_pidfile()     { sleep 30 & s=$!; mkdir -p "$VPN_STATE_DIR"; echo $s > "$VPN_STATE_DIR/openvpn.pid"
                           run_vpn off; assert_contains "$out" "No había VPN activa"; [[ -d /proc/$s ]] || fail "mató sleep"
                           [[ ! -e $VPN_STATE_DIR/openvpn.pid ]] || fail "pidfile viejo quedó"; kill $s; }

test_off_kill_fails()    { FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                           VPN_SUDO=sudo-nokill run_vpn off; assert_exit 1; assert_contains "$out" "No pude cortar"
                           assert_not_contains "$out" "Desconectado"; assert_eq "$(pgrep -cx fake-openvpn)" 1; }
test_connect_cannot_stop() { touch x.ovpn; FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                           VPN_SUDO=sudo-nokill run_vpn x; assert_exit 1; assert_contains "$out" "No pude cortar"
                           assert_eq "$(pgrep -cx fake-openvpn)" 1; [[ ! -e $FAKE_ARGS_FILE ]] || fail "lanzó un segundo openvpn"; }

# ---------- Task 3: status, log, r, polybar ----------
mkprof() { mkdir -p "$VPN_ROOT/$1"; touch "$VPN_ROOT/$1/p.ovpn"; echo "$VPN_ROOT/$1/p.ovpn"; }
fake_ipinfo() { bash -c 'trap "touch $1; exit" USR1; while :; do sleep 0.1; done' IpInfo "$TMP/usr1" & echo $! > "$VPN_IPINFO_PIDFILE"; sleep 0.2; }

test_status_connected()    { touch x.ovpn; run_vpn x; run_vpn status; assert_exit 0
                             assert_contains "$out" "Conectado"; assert_contains "$out" "x.ovpn"; assert_contains "$out" "10.10.14.7"; }
test_status_disconnected() { run_vpn status; assert_exit 1; assert_contains "$out" "Desconectado"; }
test_status_foreign()      { FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                             run_vpn status; assert_contains "$out" "fuera de vpn"; }
test_platform_htb()        { p=$(mkprof HTB); fake_ipinfo; run_vpn "$p"; assert_exit 0
                             assert_eq "$(cat "$VPN_PLATFORM_FILE")" htb; sleep 0.3; [[ -e $TMP/usr1 ]] || fail "sin USR1"; }
test_platform_thm()        { p=$(mkprof THM); run_vpn "$p"; assert_eq "$(cat "$VPN_PLATFORM_FILE")" thm; }
test_platform_hsm()        { echo thm > "$VPN_PLATFORM_FILE"; p=$(mkprof HSM); run_vpn "$p"; assert_exit 0
                             assert_eq "$(cat "$VPN_PLATFORM_FILE")" thm; }
test_platform_stale_ipinfo() { sleep 30 & s=$!; echo $s > "$VPN_IPINFO_PIDFILE"; p=$(mkprof HTB); run_vpn "$p"; assert_exit 0
                             sleep 0.2; [[ -d /proc/$s ]] || fail "USR1 mató un proceso ajeno"; kill $s 2>/dev/null; }
test_reconnect()           { touch x.ovpn; run_vpn x; run_vpn off; cd /; run_vpn r; assert_exit 0; assert_contains "$out" "x.ovpn"; }
test_reconnect_no_last()   { run_vpn r; assert_exit 1; assert_contains "$out" "No hay un perfil anterior"; }
test_reconnect_missing()   { touch x.ovpn; run_vpn x; run_vpn off; rm x.ovpn; run_vpn r; assert_exit 1; assert_contains "$out" "ya no existe"; }
test_log()                 { touch x.ovpn; run_vpn x; run_vpn log; assert_exit 0; assert_contains "$out" "Initialization Sequence Completed"; }
test_log_none()            { run_vpn log; assert_exit 1; assert_contains "$out" "Sin log"; }

# ---------- Revisión final ----------
test_ctrl_c_cleans()     { touch x.ovpn; FAKE_MODE=hang VPN_TIMEOUT=10 timeout -s INT 1.5 "$VPN" x >/dev/null 2>&1
                           sleep 0.3; assert_eq "$(pgrep -cx fake-openvpn)" 0; [[ ! -s $VPN_STATE_DIR/openvpn.pid ]] || fail "pidfile quedó"; }
test_pushed_option_ok()  { touch x.ovpn; FAKE_MODE=pusherr run_vpn x; assert_exit 0; assert_contains "$out" "10.10.14.7"; }
test_exit_removes_pidfile() { touch x.ovpn; start=$SECONDS; VPN_TIMEOUT=10 FAKE_MODE=exit run_vpn x; assert_exit 1
                           assert_contains "$out" "openvpn terminó"; (( SECONDS - start < 3 )) || fail "esperó el timeout"; }
test_match_folder()      { mkdir -p "$VPN_ROOT"/HTB "$VPN_ROOT"/THM; touch "$VPN_ROOT"/HTB/a.ovpn "$VPN_ROOT"/THM/us-east-1-user-regular-tcp.ovpn
                           out=$(source "$VPN"; resolve_profile thm); assert_eq "$out" "$VPN_ROOT/THM/us-east-1-user-regular-tcp.ovpn"; }
test_ipinfo_dead_pid_quiet() { sleep 0 & d=$!; wait $d; echo $d > "$VPN_IPINFO_PIDFILE"; p=$(mkprof HTB); run_vpn "$p"; assert_exit 0
                           assert_not_contains "$out" "No such file"; }

# ---------- Mejoras ----------
test_off_sudo_fails_once() { FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                             FAKE_SUDO_V_RC=1 VPN_SUDO=sudo-count run_vpn off; assert_exit 1; assert_contains "$out" "sudo falló"
                             assert_eq "$(cat "$FAKE_SUDO_LOG")" "-v"; assert_eq "$(pgrep -cx fake-openvpn)" 1; }
test_ip_from_own_device()  { touch x.ovpn; FAKE_OTHER_TUN=1 run_vpn x; assert_exit 0; assert_contains "$out" "10.10.14.7"
                             assert_not_contains "$out" "240.0.0.1"; FAKE_OTHER_TUN=1 run_vpn status; assert_contains "$out" "10.10.14.7"; }
test_lock_concurrent()     { touch a.ovpn b.ovpn; FAKE_MODE=hang VPN_TIMEOUT=2 "$VPN" a >/dev/null 2>&1 & bg=$!; sleep 0.5
                             run_vpn b; assert_exit 1; assert_contains "$out" "Otro vpn"; assert_eq "$(pgrep -cx fake-openvpn)" 1; wait $bg; }
test_status_foreign_ip()   { FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                             run_vpn status; assert_exit 0; assert_contains "$out" "10.10.14.7"; assert_not_contains "$out" "Desconectado"; }
test_off_notifies_ipinfo() { touch x.ovpn; fake_ipinfo; run_vpn x; run_vpn off; sleep 0.3; [[ -e $TMP/usr1 ]] || fail "sin USR1 al cortar"; }
test_skip_container()      { touch x.ovpn; FAKE_ARGS_FILE=/dev/null fake-openvpn --writepid "$TMP/f.pid" --log /dev/null; sleep 0.3
                             f=$(cat "$TMP/f.pid"); VPN_CGROUP_SKIP=. run_vpn x; assert_exit 0; [[ -d /proc/$f ]] || fail "mató el de contenedor"; }
test_with_errors_warns()   { touch x.ovpn; FAKE_MODE=witherr run_vpn x; assert_exit 0; assert_contains "$out" "con errores"; }

# ---------- runner ----------
tests=("$@")
((${#tests[@]})) || mapfile -t tests < <(grep -oE '^test_[a-z0-9_]+\(\)' "${BASH_SOURCE[0]}" | tr -d '()')
pass=0 nfail=0
for t in "${tests[@]}"; do
  ( setup; FAILED=0; "$t"; r=$FAILED; teardown; exit $r )
  if (($? == 0)); then echo "PASS $t"; ((pass++)); else echo "FAIL $t"; ((nfail++)); fi
done
echo "--- $pass pasan, $nfail fallan"
((nfail == 0))
