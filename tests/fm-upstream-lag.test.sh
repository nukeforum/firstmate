#!/usr/bin/env bash
# Behavior tests for bin/fm-upstream-lag.sh, the opt-in report of how far this
# firstmate copy has fallen behind the repository it was forked from.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LAG="$ROOT/bin/fm-upstream-lag.sh"
TMP_ROOT=$(fm_test_tmproot fm-upstream-lag)
fm_git_identity fmtest fmtest@example.invalid

commit_days_ago() {  # <repo> <days> <message>
  local stamp
  stamp="@$(( $(date +%s) - $2 * 86400 )) +0000"
  GIT_AUTHOR_DATE=$stamp GIT_COMMITTER_DATE=$stamp \
    git -C "$1" commit -q --allow-empty -m "$3"
}

# A fork whose newest shared commit is <days> old, in a home that opted in.
make_fork() {  # <name> <days>
  local case_dir="$TMP_ROOT/$1"
  mkdir -p "$case_dir/home/config"
  git init -q -b main "$case_dir/original"
  commit_days_ago "$case_dir/original" "$2" shared
  git clone -q -o upstream "$case_dir/original" "$case_dir/fork"
  printf 'upstream main\n' > "$case_dir/home/config/upstream-lag"
  printf '%s\n' "$case_dir"
}

run_lag() {  # <case-dir>
  FM_ROOT_OVERRIDE="$1/fork" FM_HOME="$1/home" bash "$LAG" 2>&1
}

test_long_unsynced_fork_asks_for_attention() {
  local case_dir out
  case_dir=$(make_fork stale 20)
  commit_days_ago "$case_dir/original" 3 one
  commit_days_ago "$case_dir/original" 2 two
  out=$(run_lag "$case_dir")
  assert_equals "UPSTREAM_LAG: 2 commits behind upstream/main; the newest one merged here is 20 days old" \
    "$out" "a fork past the age limit must be reported as actionable"
  pass "a fork left unsynced past the limit is reported with its commit count and age"
}

test_recently_synced_fork_is_only_a_fact() {
  local case_dir out
  case_dir=$(make_fork recent 5)
  commit_days_ago "$case_dir/original" 1 one
  out=$(run_lag "$case_dir")
  assert_equals "BOOTSTRAP_INFO: 1 commits behind upstream/main; the newest one merged here is 5 days old" \
    "$out" "a recent sync must not wake anyone"
  pass "a recently synced fork reports its count without asking for attention"
}

test_fork_with_everything_merged_is_silent_however_old() {
  local case_dir out
  case_dir=$(make_fork current 90)
  git -C "$case_dir/fork" commit -q --allow-empty -m "a change of its own"
  out=$(run_lag "$case_dir")
  assert_equals "" "$out" "a fork missing nothing has nothing to report"
  pass "a fork that has everything stays silent even when the original is quiet"
}

test_home_that_did_not_opt_in_is_silent() {
  local case_dir out
  case_dir=$(make_fork off 20)
  commit_days_ago "$case_dir/original" 2 one
  rm "$case_dir/home/config/upstream-lag"
  out=$(run_lag "$case_dir")
  assert_equals "" "$out" "the report is opt-in"
  pass "a home without the config file reports nothing"
}

test_unreachable_original_is_reported_not_swallowed() {
  local case_dir out
  case_dir=$(make_fork unreachable 5)
  rm -rf "$case_dir/original"
  out=$(run_lag "$case_dir")
  assert_contains "$out" "UPSTREAM_LAG: unknown: could not fetch upstream main" \
    "a failed fetch must not read as up to date"
  pass "a failed fetch is reported as unknown"
}

test_unusable_config_is_named() {
  local case_dir out content
  case_dir=$(make_fork badconfig 5)
  for content in "upstream" "upstream main extra" "nowhere main" "--upload-pack=x main" "upstream --force"; do
    printf '%s\n' "$content" > "$case_dir/home/config/upstream-lag"
    out=$(run_lag "$case_dir")
    assert_contains "$out" "UPSTREAM_LAG: unknown: config/upstream-lag must name" \
      "config '$content' must be refused by name"
  done
  pass "an unusable config line is reported with what it must contain"
}

test_session_start_network_checks_carry_the_report() {
  local case_dir out
  case_dir=$(make_fork wired 20)
  commit_days_ago "$case_dir/original" 2 one
  mkdir -p "$case_dir/home/state" "$case_dir/home/data" "$case_dir/home/projects"
  out=$(FM_ROOT_OVERRIDE="$case_dir/fork" FM_HOME="$case_dir/home" \
    FM_BOOTSTRAP_NETWORK=only bash "$ROOT/bin/fm-bootstrap.sh" 2>&1)
  assert_contains "$out" "UPSTREAM_LAG: 1 commits behind upstream/main" \
    "the deferred network stage must run the report"
  pass "session start's network checks carry the report"
}

test_long_unsynced_fork_asks_for_attention
test_recently_synced_fork_is_only_a_fact
test_fork_with_everything_merged_is_silent_however_old
test_home_that_did_not_opt_in_is_silent
test_unreachable_original_is_reported_not_swallowed
test_unusable_config_is_named
test_session_start_network_checks_carry_the_report
