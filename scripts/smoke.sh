#!/bin/sh
# smoke.sh — end-to-end check of bsup: install, start, status, logs, monitor restarts, stop.
#   BIN=./target/bsup scripts/smoke.sh
set -eu

BIN="${BIN:-./target/bsup}"
TMP="${TMPDIR:-/tmp}/bsup-smoke.$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT
D="$TMP/state"
WORK="$TMP/work"
mkdir -p "$WORK"

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }
cleanup() { "$BIN" stop tick --dir "$D" > /dev/null 2>&1 || true; }

[ -x "$BIN" ] || fail "no binary at $BIN (build: blood build bsup.main -o target/bsup)"

echo "[1] install a unit that appends ticks to a file"
"$BIN" install tick --dir "$D" --restart always --cwd "$WORK" \
  --cmd "i=0; while [ \$i -lt 100 ]; do echo tick \$i >> tick.txt; echo out \$i; i=\$((i+1)); sleep 0.2; done" | grep -q '^installed unit tick' || fail "install"
"$BIN" list --dir "$D" | grep -qx tick || fail "list"

echo "[2] start: pid recorded, status running, logs written"
"$BIN" start tick --dir "$D" > "$TMP/start.txt" || fail "start: $(cat "$TMP/start.txt")"
grep -q '^started tick pid [0-9]*' "$TMP/start.txt" || fail "start output: $(cat "$TMP/start.txt")"
PID=$(sed -n 's/^started tick pid \([0-9]*\)/\1/p' "$TMP/start.txt")
[ -n "$PID" ] || fail "no pid"
i=0
while [ $i -lt 50 ]; do [ -s "$WORK/tick.txt" ] && break; i=$((i+1)); sleep 0.1; done
[ -s "$WORK/tick.txt" ] || fail "unit did not write tick.txt"
"$BIN" status --dir "$D" > "$TMP/status.txt" || fail "status"
grep -q '^tick	running	'"$PID"'	0	always' "$TMP/status.txt" || fail "status table: $(cat "$TMP/status.txt")"
sleep 0.5
"$BIN" logs tick --dir "$D" --lines 3 | grep -q 'out' || fail "logs: $(cat "$D/logs/tick.log" 2>/dev/null)"
"$BIN" start tick --dir "$D" > /dev/null 2> "$TMP/err" && fail "double start must fail" || true
grep -q 'already running' "$TMP/err" || fail "double start message: $(cat "$TMP/err")"

echo "[3] monitor restarts a dead unit with policy always and counts restarts"
kill -9 "$PID" 2>/dev/null || true
sleep 0.2
"$BIN" monitor --dir "$D" > "$TMP/mon.txt" || fail "monitor: $(cat "$TMP/mon.txt")"
grep -q '^start tick (pid [0-9]*, restarts 1, policy always)' "$TMP/mon.txt" || fail "monitor output: $(cat "$TMP/mon.txt")"
grep -q 'monitor: 1 units, 1 started' "$TMP/mon.txt" || fail "monitor summary: $(cat "$TMP/mon.txt")"
"$BIN" status --dir "$D" | grep -q '^tick	running	[0-9]*	1	always' || fail "status after monitor: $("$BIN" status --dir "$D")"
"$BIN" monitor --dir "$D" | grep -q '^ok    tick (pid' || fail "monitor on a live unit must be ok"

echo "[4] stop: status stopped, monitor does not restart a stopped unit"
"$BIN" stop tick --dir "$D" | grep -q '^stopped tick' || fail "stop"
"$BIN" status --dir "$D" | grep -q '^tick	stopped	0	1	always' || fail "status after stop: $("$BIN" status --dir "$D")"
"$BIN" monitor --dir "$D" | grep -q '^start tick' || fail "monitor should restart a stopped unit with policy always"
"$BIN" stop tick --dir "$D" > /dev/null

echo "[5] restart and policy no"
"$BIN" restart tick --dir "$D" | grep -q '^restarted tick pid' || fail "restart"
"$BIN" stop tick --dir "$D" > /dev/null
"$BIN" install lazy --dir "$D" --restart no --cmd "sleep 1" > /dev/null
"$BIN" monitor --dir "$D" | grep -q '^down  lazy (policy no)' || fail "policy no must not start"

echo "[6] errors are explained"
RC=0
"$BIN" start missing --dir "$D" > /dev/null 2> "$TMP/err2" || RC=$?
[ "$RC" -eq 1 ] || fail "start missing exit $RC, want 1"
grep -q 'cannot read' "$TMP/err2" || fail "missing unit message: $(cat "$TMP/err2")"
RC=0
"$BIN" install x --dir "$D" > /dev/null 2> "$TMP/err3" || RC=$?
[ "$RC" -eq 1 ] || fail "install without --cmd exit $RC, want 1"
grep -q 'install needs NAME and --cmd' "$TMP/err3" || fail "install error: $(cat "$TMP/err3")"

cleanup
echo "SMOKE OK (bsup: install, start, status, logs, monitor restart with policy, stop, errors)"
