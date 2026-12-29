#!/usr/bin/env bash
# Report how far this firstmate copy has fallen behind the repository it was
# forked from. /updatefirstmate cannot: on a fork it compares against the fork's
# own remote, which never lags itself.
#
# Usage: fm-upstream-lag.sh
#
# Opt-in through the local, gitignored $FM_HOME/config/upstream-lag, one line
# "<remote> <branch>" naming the original (for example "upstream main"). Absent,
# this prints nothing. It fetches that branch, never merges or pushes, and prints
# at most one line:
#   UPSTREAM_LAG: <n> commits behind ...   newest merged commit is 14+ days old
#   BOOTSTRAP_INFO: <n> commits behind ... synced more recently; a fact, no action
#   UPSTREAM_LAG: unknown: <reason>        the comparison could not be made
# bin/fm-bootstrap.sh runs it in the deferred network stage of session start.
set -u

ATTENTION_DAYS=14
FETCH_TIMEOUT_SECS=30

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FM_ROOT="${FM_ROOT_OVERRIDE:-$(cd "$SCRIPT_DIR/.." && pwd)}"
FM_HOME="${FM_HOME:-${FM_ROOT_OVERRIDE:-$FM_ROOT}}"
CONFIG="${FM_CONFIG_OVERRIDE:-$FM_HOME/config}/upstream-lag"

# shellcheck source=bin/fm-timeout-lib.sh
. "$SCRIPT_DIR/fm-timeout-lib.sh"

unknown() {  # <reason>
  printf 'UPSTREAM_LAG: unknown: %s\n' "$1"
  exit 0
}

[ -e "$CONFIG" ] || exit 0

remote='' branch='' extra=''
read -r remote branch extra < "$CONFIG" || true
if [ -z "$branch" ] || [ -n "$extra" ] \
  || ! git -C "$FM_ROOT" config --get "remote.$remote.url" >/dev/null 2>&1 \
  || ! git check-ref-format --branch "$branch" >/dev/null 2>&1; then
  unknown 'config/upstream-lag must name one existing remote and one branch, like "upstream main"'
fi

ref="refs/remotes/$remote/$branch"
GIT_TERMINAL_PROMPT=0 fm_run_timed "$FETCH_TIMEOUT_SECS" \
  git -C "$FM_ROOT" fetch --quiet --no-tags "$remote" "+refs/heads/$branch:$ref" >/dev/null 2>&1 \
  || unknown "could not fetch $remote $branch"

behind=$(git -C "$FM_ROOT" rev-list --count "HEAD..$ref") \
  || unknown "could not compare with $remote/$branch"
[ "$behind" -gt 0 ] || exit 0

shared=$(git -C "$FM_ROOT" merge-base HEAD "$ref") \
  || unknown "no history in common with $remote/$branch"
age_days=$(( ($(date +%s) - $(git -C "$FM_ROOT" log -1 --format=%ct "$shared")) / 86400 ))

label=BOOTSTRAP_INFO
[ "$age_days" -lt "$ATTENTION_DAYS" ] || label=UPSTREAM_LAG
printf '%s: %s commits behind %s/%s; the newest one merged here is %s days old\n' \
  "$label" "$behind" "$remote" "$branch" "$age_days"
