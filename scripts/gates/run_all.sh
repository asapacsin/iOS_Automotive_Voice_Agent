#!/usr/bin/env bash
# Runs the static and unit gates that work without Xcode (ai-agent-workflow.md, ios-architecture §13).
# Usage: scripts/gates/run_all.sh [ACCEPTANCE_ID ...]   (no IDs: every ID in specs/trace-ids.txt)
# The Python-only part is scripts/gates/run_static.sh (CI job `static`, specs/ci-linux.md).
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
"$root/scripts/gates/run_static.sh" "$@"
# On GitHub a failure is also written as an annotation: the job log needs a login, annotations do not (T-046zk).
swift_step() {
  local log; log="$(mktemp)"
  if swift "$@" 2>&1 | tee "$log"; then rm -f "$log"; return 0; fi
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    { grep -E "error:|recorded an issue|Fatal error|signal code" "$log" || tail -n 20 "$log"; } | awk '!s[$0]++' | head -n 40 | cut -c1-600 \
      | sed -e 's/%/%25/g' -e 's/\r//g' | awk -v t="swift $1 $3" 'BEGIN{printf "::error title=%s::", t} {printf "%s%%0A", $0} END{print ""}'
  fi
  return 1
}
for pkg in NovaCore NovaRealtime NovaServices; do
  echo "== build + unit: $pkg"
  swift_step build --package-path "$root/Packages/$pkg" -Xswiftc -warnings-as-errors
  if [ -d "$root/Packages/$pkg/Tests" ]; then swift_step test --package-path "$root/Packages/$pkg"; fi
done
# Spec checks last, so the tail of the output is the final word.
python3 "$root/scripts/ios_spec_check.py"
python3 "$root/scripts/gates/spec_trace.py" "$@"
echo "gates: PASS"
