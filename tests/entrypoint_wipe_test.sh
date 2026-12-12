#!/usr/bin/env bash
# Exercises entrypoint.sh's wipe_work_dir guard: which work directories it
# agrees to empty and which it refuses. sudo and find are stubbed, so
# nothing is deleted -- an accepted directory just prints the find it
# would have run.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fn="$(sed -n '/^wipe_work_dir() {$/,/^}$/p' "$here/../entrypoint.sh")"
[[ -n "$fn" ]] || { echo "FAIL wipe_work_dir not found in entrypoint.sh"; exit 1; }

fails=0
# check <name> <want-exit> <want-substring> <WORK_DIR> [RUNNER_TOOL_CACHE] [PWD]
check() {
  local name="$1" want="$2" sub="$3" out rc=0
  out="$(
    WORK_DIR="$4" RUNNER_TOOL_CACHE="${5:-/opt/hostedtoolcache}" bash -c '
      set -euo pipefail
      fail() { echo "refused: $*"; exit 1; }
      sudo() { [[ "$1" == -n ]] && shift; "$@"; }
      find() { echo "would run: find $*"; }
      cd "$1" 2>/dev/null || PWD="$1"
      '"$fn"'
      wipe_work_dir
    ' _ "${6:-/home/runner/actions-runner}" 2>&1
  )" || rc=$?
  if [[ "$rc" == "$want" && "$out" == *"$sub"* ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: exit $rc (want $want), output: $out"
    fails=$((fails + 1))
  fi
}

check "empties the default work directory" 0 "find /home/runner/_work -mindepth 1 -delete" /home/runner/_work
check "empties another directory inside /home/runner" 0 "find /home/runner/work2 -mindepth 1 -delete" /home/runner/work2
check "resolves .. before deciding" 1 "refused" /home/runner/_work/../..
check "refuses /" 1 "must be inside /home/runner" /
check "refuses /home/runner itself" 1 "must be inside /home/runner" /home/runner
check "refuses a path outside /home/runner" 1 "must be inside /home/runner" /tmp/work
check "refuses a directory holding the runner install" 1 "contains '/home/runner/actions-runner'" /home/runner/actions-runner
check "refuses a directory holding the tool cache" 1 "contains '/home/runner/cache/tools'" /home/runner/cache /home/runner/cache/tools

if [[ "$fails" -gt 0 ]]; then echo "$fails check(s) failed"; exit 1; fi
echo "all checks passed"
