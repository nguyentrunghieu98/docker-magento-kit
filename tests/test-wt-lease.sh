#!/usr/bin/env bash
# S1 test for the serve lease of bin/wt: claim, release, lease, the FIFO wait queue, stale
# takeover, and `use` refusing while another holder owns the stack. Same fixture as
# tests/test-wt.sh: a copy of docker/ as the Docker root, real git, a fake docker.
#
# Usage:  bash tests/test-wt-lease.sh
set -Eeuo pipefail
# shellcheck source=tests/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

install_docker() {
  cat > "$SANDBOX/.fakebin/docker" <<'STUB'
#!/usr/bin/env bash
if [[ "${1:-}" == compose && "${2:-}" == version ]]; then exit 0; fi
printf 'docker %s\n' "$*" >> "${TEST_LOG_DIR:?}/docker.log"
case "$*" in
  info*)
    [[ -e "${TEST_DOCKER_ONLINE:?}" ]] && exit 0
    exit 1
    ;;
  *'ps --services --status running'*)
    printf '%s\n' app phpfpm db
    ;;
esac
exit 0
STUB
  chmod 755 "$SANDBOX/.fakebin/docker"
}

new_root() {
  sandbox_new
  install_docker
  git_remote_new
  root_new shop
  SRC="$ROOT/src"
  rm -rf "$SRC"
  git clone -q "$BARE_REMOTE" "$SRC"
  git -C "$SRC" config user.name 'kit tests'
  git -C "$SRC" config user.email 'tests@example.invalid'
  git -C "$SRC" config commit.gpgsign false
  printf '*\n!.gitignore\n!composer.json\n!composer.lock\n' > "$SRC/.gitignore"
  printf '{"name": "kit/magento-test"}\n' > "$SRC/composer.json"
  printf '{"content-hash": "a"}\n' > "$SRC/composer.lock"
  git -C "$SRC" add .gitignore composer.json composer.lock
  git -C "$SRC" commit -q -m 'magento sandbox'
  git -C "$SRC" push -q origin master
  mkdir -p "$SRC/app/etc" "$SRC/pub/media" "$SRC/vendor" "$SRC/node_modules" \
    "$SRC/bin" "$SRC/dev" "$SRC/lib" "$SRC/phpserver" "$SRC/setup"
  printf '<?php // bootstrap\n' > "$SRC/app/bootstrap.php"
  printf '<?php // autoload\n' > "$SRC/app/autoload.php"
  printf "<?php return ['db' => ['host' => 'db']];\n" > "$SRC/app/etc/env.php"
  printf '<?php // index\n' > "$SRC/pub/index.php"
  printf 'server {}\n' > "$SRC/nginx.conf.sample"
  git -C "$SRC" config wt.from origin/master
  git -C "$SRC" config wt.into origin/staging
  export WT_LEASE_POLL=1
  unset WT_LEASE_TTL || true
  wt create feature/one > /dev/null
  wt create feature/two > /dev/null
  wt create feature/three > /dev/null
}

wt() { run_in "$ROOT" bin/wt "$@"; }
active() {
  local n
  n="$(basename "$(readlink "$ROOT/.active-src")")"
  if [[ "$n" == src ]]; then printf 'main\n'; else printf '%s\n' "$n"; fi
}
lease_of() { sed -n "s/^$1=//p" "$ROOT/.serve-lease" 2> /dev/null | head -n1; }

# Wait up to ~15 s for a path to exist.
wait_for_file_containing() {
  local file="$1" needle="$2"
  for _ in $(seq 1 30); do
    grep -qF "$needle" "$file" 2> /dev/null && return 0
    sleep 0.5
  done
  return 1
}

test_claim_free_switches_and_writes_lease() {
  new_root
  wt claim feature-one
  assert_status 0 'claim of a free lease exits 0'
  assert_contains 'OK: lease feature-one' 'claim prints OK'
  assert_equals feature-one "$(active)" 'claim switches the stack'
  assert_equals feature-one "$(lease_of holder)" 'the lease records the holder'
  assert_equals main "$(lease_of prev)" 'the lease records the checkout active before'
}

test_claim_same_holder_renews_without_switching() {
  new_root
  wt claim feature-one
  sed -i 's/^renewed=.*/renewed=1000/' "$ROOT/.serve-lease"
  reset_calls
  wt claim feature-one
  assert_status 0 'the holder claiming again exits 0'
  assert_not_contains 'Stopping PHP' 'a renew does not restart anything'
  local r
  r="$(lease_of renewed)"
  if [[ "$r" -gt 1000 ]]; then pass_ 'a renew refreshes renewed'; else fail_ 'a renew refreshes renewed' "renewed=$r"; fi
  assert_equals main "$(lease_of prev)" 'a renew keeps prev'
}

test_claim_by_other_is_busy() {
  new_root
  wt claim feature-one
  wt claim feature-two
  assert_status 3 'claim of a leased stack exits 3'
  assert_contains 'BUSY: feature-one since' 'busy names the holder'
  assert_equals feature-one "$(active)" 'the stack is not switched'
}

test_stale_lease_is_taken_over() {
  new_root
  wt claim feature-one
  sed -i 's/^renewed=.*/renewed=1000/' "$ROOT/.serve-lease"
  wt claim feature-two
  assert_status 0 'a stale lease can be taken'
  assert_contains 'WARNING: took stale lease from feature-one' 'takeover warns'
  assert_equals feature-two "$(lease_of holder)" 'the new holder is recorded'
  assert_equals feature-two "$(active)" 'the stack follows the new holder'
  assert_equals main "$(lease_of prev)" 'a stale takeover keeps prev'
  sed -i "s/^renewed=.*/renewed=$(( $(date +%s) - 100 ))/" "$ROOT/.serve-lease"
  wt claim feature-three --ttl 500
  assert_status 3 'a lease younger than --ttl is not stale'
  wt claim feature-one --ttl 50
  assert_contains 'took stale lease from feature-two' 'a small --ttl makes an older lease stale'
}

test_wait_acquires_after_release() {
  new_root
  wt claim feature-one
  ( cd "$ROOT" && bin/wt claim feature-two --wait > "$SANDBOX/w2.out" 2>&1; echo $? > "$SANDBOX/w2.rc" ) &
  local bg=$!
  if wait_for_file_containing "$SANDBOX/w2.out" 'WAIT: queued behind feature-one, position 1'; then pass_ 'the waiter reports its position'; else fail_ 'the waiter reports its position' "$(cat "$SANDBOX/w2.out" 2> /dev/null)"; fi
  wt release feature-one
  assert_status 0 'release exits 0'
  assert_contains 'waiter' 'release says a waiter is next'
  wait "$bg" || true
  assert_equals 0 "$(cat "$SANDBOX/w2.rc")" 'the waiter exits 0'
  assert_contains 'OK: lease feature-two' 'the waiter reports the acquisition' "$(cat "$SANDBOX/w2.out")"
  assert_equals feature-two "$(active)" 'the waiter switched the stack'
  assert_equals feature-two "$(lease_of holder)" 'the waiter is the holder'
  assert_equals main "$(lease_of prev)" 'prev survives the hand-over'
  wt release feature-two
  assert_equals main "$(active)" 'the last release restores the original checkout'
}

test_fifo_second_waiter_does_not_jump() {
  new_root
  wt claim feature-one
  ( cd "$ROOT" && bin/wt claim feature-two --wait > "$SANDBOX/w2.out" 2>&1 ) &
  local p2=$!
  wait_for_file_containing "$SANDBOX/w2.out" 'position 1' || true
  ( cd "$ROOT" && bin/wt claim feature-three --wait > "$SANDBOX/w3.out" 2>&1 ) &
  local p3=$!
  if wait_for_file_containing "$SANDBOX/w3.out" 'position 2'; then pass_ 'the second waiter is queued at position 2'; else fail_ 'the second waiter is queued at position 2' "$(cat "$SANDBOX/w3.out" 2> /dev/null)"; fi
  wt release feature-one
  wait_for_file_containing "$SANDBOX/w2.out" 'OK: lease feature-two' || true
  assert_equals feature-two "$(lease_of holder)" 'the first waiter takes the lease'
  sleep 2
  assert_equals feature-two "$(lease_of holder)" 'the second waiter does not jump the queue'
  wt claim feature-three
  assert_status 3 'a plain claim is refused while another holds the lease'
  wt release feature-two
  wait "$p2" "$p3" || true
  assert_equals feature-three "$(lease_of holder)" 'the second waiter gets it after the first releases'
  wt release feature-three
}

test_dead_waiter_is_dropped() {
  new_root
  wt claim feature-one
  printf 'feature-two 999999\n' > "$ROOT/.serve-queue"
  wt lease
  wt release feature-one
  assert_status 0 'release exits 0'
  assert_not_contains 'waiter' 'a dead waiter does not count'
  assert_equals main "$(active)" 'the dead waiter does not block the restore'
  if [[ ! -s "$ROOT/.serve-queue" ]]; then pass_ 'the dead entry is gone from the queue'; else fail_ 'the dead entry is gone from the queue' "$(cat "$ROOT/.serve-queue")"; fi
}

test_wait_timeout() {
  new_root
  wt claim feature-one
  wt claim feature-two --wait --timeout 2
  assert_status 4 'a timed-out wait exits 4'
  assert_contains 'TIMEOUT' 'the timeout is reported'
  if [[ ! -s "$ROOT/.serve-queue" ]]; then pass_ 'a timed-out waiter leaves no queue entry'; else fail_ 'a timed-out waiter leaves no queue entry' "$(cat "$ROOT/.serve-queue")"; fi
  assert_equals feature-one "$(lease_of holder)" 'the holder is untouched'
}

test_release_restores_prev_when_queue_empty() {
  new_root
  wt claim feature-one
  wt release feature-one
  assert_status 0 'release exits 0'
  assert_absent "$ROOT/.serve-lease" 'release deletes the lease'
  assert_equals main "$(active)" 'release switches back to prev'
}

test_release_with_waiter_does_not_restore() {
  new_root
  wt claim feature-one
  ( sleep 30 ) &
  local sl=$!
  printf 'feature-two %s\n' "$sl" > "$ROOT/.serve-queue"
  wt release feature-one
  kill "$sl" 2> /dev/null || true
  assert_status 0 'release exits 0'
  assert_equals feature-one "$(active)" 'release does not switch when a waiter is queued'
}

test_release_by_non_holder_fails() {
  new_root
  wt claim feature-one
  wt release feature-two
  assert_status 1 'release by a non-holder exits 1'
  assert_contains 'ERROR' 'release by a non-holder explains'
  assert_equals feature-one "$(lease_of holder)" 'the lease is kept'
  wt release feature-two --force
  assert_status 0 'release --force works'
  assert_absent "$ROOT/.serve-lease" 'forced release deletes the lease'
}

test_use_refuses_while_leased() {
  new_root
  wt claim feature-one
  wt use feature-two
  assert_status 3 'use of another checkout is refused while leased'
  assert_contains 'ERROR: stack leased by feature-one (bin/wt lease); use --force to override' 'the refusal names the holder'
  assert_equals feature-one "$(active)" 'the stack is unchanged'
  wt use feature-two --force
  assert_status 0 'use --force switches anyway'
  assert_contains 'WARNING' 'use --force warns'
  assert_equals feature-two "$(active)" 'the stack follows --force'
  assert_equals feature-one "$(lease_of holder)" 'the lease stays'
}

test_use_without_lease_unchanged() {
  new_root
  wt use feature-two
  assert_status 0 'use without a lease works'
  assert_equals feature-two "$(active)" 'use switched'
}

# One column of the last log line for a name: 2=name 3=waited 4=held 5=result.
log_of() { awk -F'\t' -v n="$1" -v c="$2" '$2 == n { v = $c } END { print v }' "$ROOT/.serve-log" 2> /dev/null; }

test_release_logs_wait_and_hold() {
  new_root
  wt claim feature-one
  sed -i "s/^since=.*/since=$(( $(date +%s) - 90 ))/" "$ROOT/.serve-lease"
  ( cd "$ROOT" && bin/wt claim feature-two --wait > "$SANDBOX/w2.out" 2>&1 ) &
  local bg=$!
  wait_for_file_containing "$SANDBOX/w2.out" 'position 1' || true
  sleep 1
  wt release feature-one
  wait "$bg" || true
  wt claim feature-two
  wt release feature-two
  assert_equals 0 "$(log_of feature-one 3)" 'a claim of a free lease logs no wait'
  local held waited
  held="$(log_of feature-one 4)"
  if [[ "${held:-0}" -ge 90 && "$held" -lt 120 ]]; then pass_ 'the hold time is logged in seconds'; else fail_ 'the hold time is logged in seconds' "held=$held"; fi
  assert_equals released "$(log_of feature-one 5)" 'a normal release is logged as released'
  waited="$(log_of feature-two 3)"
  if [[ "${waited:-0}" -ge 1 && "$waited" -lt 30 ]]; then pass_ 'the queue time is logged and survives a renew'; else fail_ 'the queue time is logged and survives a renew' "waited=$waited"; fi
  assert_equals 3 "$(wc -l < "$ROOT/.serve-log" | tr -d ' ')" 'the log has a header and one line per release'
}

test_log_names_abandoned_stale_and_forced() {
  new_root
  wt claim feature-one
  wt claim feature-two
  assert_absent "$ROOT/.serve-log" 'a busy claim that does not wait is not logged'
  wt claim feature-two --wait --timeout 1
  assert_equals timeout "$(log_of feature-two 5)" 'a timed-out wait is logged'
  ( cd "$ROOT" && exec bin/wt claim feature-three --wait > "$SANDBOX/w3.out" 2>&1 ) &
  local bg=$!
  wait_for_file_containing "$SANDBOX/w3.out" 'position 1' || true
  kill "$bg"
  wait "$bg" || true
  assert_equals cancelled "$(log_of feature-three 5)" 'a wait that is killed is logged'
  sed -i 's/^since=.*/since=400/; s/^renewed=.*/renewed=1000/' "$ROOT/.serve-lease"
  wt claim feature-two
  assert_equals stale "$(log_of feature-one 5)" 'a lease taken over is logged for its old holder'
  assert_equals 600 "$(log_of feature-one 4)" 'a stale lease counts up to its last renew'
  wt release feature-three --force
  assert_equals forced "$(log_of feature-two 5)" 'a forced release is logged for the holder'
}

test_lease_and_status_lines() {
  new_root
  wt lease
  assert_status 0 'lease exits 0 when free'
  assert_contains 'none' 'lease says none when free'
  wt status
  assert_contains 'lease: none' 'status shows no lease'
  wt claim feature-one
  wt lease
  assert_contains 'holder: feature-one' 'lease prints the holder'
  assert_contains 'stale: no' 'lease prints staleness'
  wt status
  assert_contains 'lease: feature-one (renewed' 'status shows the lease line'
}

run_tests
finish
