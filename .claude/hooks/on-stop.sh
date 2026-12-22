#!/bin/bash
# Runs the Swift tests when Claude wants to stop, and sends it back if they fail (exit 2, output on stderr).
# Does nothing unless Swift code differs from origin/main and has changed since the tests last passed here.
# Gives up after three failures in a row, so a test that can't pass never traps a session.
input=$(cat)
[ "$(uname)" = Darwin ] && command -v swift >/dev/null || exit 0
# The checkout Claude is working in, which may be a worktree; the project folder if that can't be read.
cwd=$(printf '%s' "$input" | plutil -extract cwd raw -o - - 2>/dev/null)
root=$(git -C "${cwd:-$CLAUDE_PROJECT_DIR}" rev-parse --show-toplevel 2>/dev/null) || root=$CLAUDE_PROJECT_DIR
cd "$root" && [ -f Package.swift ] || exit 0

paths=(Sources Tests Package.swift Package.resolved)
base=$(git merge-base HEAD origin/main 2>/dev/null || echo HEAD)
untracked=$(git ls-files --others --exclude-standard -- "${paths[@]}")
if git diff --quiet "$base" -- "${paths[@]}" && [ -z "$untracked" ]; then exit 0; fi

state=.build/agent-check
mkdir -p "$state"
fingerprint=$({
  git rev-parse "$base"
  git diff --binary "$base" -- "${paths[@]}"
  git ls-files -z --others --exclude-standard -- "${paths[@]}" | xargs -0 shasum
} | shasum | cut -d' ' -f1)
[ "$(cat "$state/passed" 2>/dev/null)" = "$fingerprint" ] && exit 0

session=$(printf '%s' "$input" | plutil -extract session_id raw -o - - 2>/dev/null | tr -cd 'A-Za-z0-9-')
tries="$state/tries-${session:-unknown}"
log="$state/log-${session:-unknown}"
if swift test > "$log" 2>&1 < /dev/null; then
  echo "$fingerprint" > "$state/passed"
  rm -f "$tries" "$log"
  exit 0
fi
sed -i '' $'s/\x1b\\[[0-9;]*m//g' "$log"   # colour codes would hide the compiler's error lines from grep

echo try >> "$tries"
if [ "$(wc -l < "$tries")" -ge 3 ]; then
  rm -f "$tries"
  echo '{"systemMessage": "swift test is still failing after three tries. See .build/agent-check."}'
  exit 0
fi
{
  echo "swift test failed:"
  grep -E '✘|\.swift:[0-9]+:[0-9]+: error:' "$log" | head -n 40 | cut -c1-400
  tail -n 5 "$log" | cut -c1-400
  echo "Full output: $root/$log"
  echo "Fix the cause, not the test. If your changes didn't cause this, say so and stop instead of working around it."
} >&2
echo "Tests failed"
exit 2
