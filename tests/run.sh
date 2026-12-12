#!/usr/bin/env bash
# Run the headless test suite.
#
# Each test is a SceneTree script that loads the game, pokes it, and prints "FAILS: n".
# There is no test framework: Godot's own --script runner is the harness.
#
# A test also fails if anything it ran raised a SCRIPT ERROR.  Godot abandons the function and
# carries on, so a test can reach "FAILS: 0" past an error none of its checks looked at: one load
# raised 700,000 of them and passed.
#
#   tests/run.sh              all tests
#   tests/run.sh regression   just the ones whose name contains "regression"
#
# audit_monkey is a randomized soak that runs for many minutes, so it is left out: run it alone with
#   $GODOT --headless --path . --script tests/audit_monkey.gd
#
# GODOT may be set to point at a different binary.

set -uo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-$HOME/programs/Godot_4.7.2.x86_64}"
if ! [ -x "$GODOT" ]; then
	command -v godot >/dev/null && GODOT=$(command -v godot) || {
		echo "no Godot binary: set GODOT=/path/to/godot" >&2; exit 2; }
fi

# A test that errors out never reaches quit(), so it hangs rather than failing.
# The timeout is what turns that into a reportable result.
TIMEOUT="${TIMEOUT:-240}"

# Run by hand, never by the suite (see the header).
SKIP=" audit_monkey "

filter="${1:-}"
total=0; passed=0; broken=0
for t in tests/*.gd; do
	name=$(basename "$t" .gd)
	[[ "$SKIP" == *" $name "* ]] && continue
	[ -n "$filter" ] && [[ "$name" != *"$filter"* ]] && continue
	total=$((total + 1))
	printf '%-22s ' "$name"
	out=$(timeout "$TIMEOUT" "$GODOT" --headless --path . --script "$t" 2>&1)
	rc=$?
	fails=$(printf '%s\n' "$out" | grep -oE 'FAILS: [0-9]+' | tail -1 | grep -oE '[0-9]+')
	serrs=$(printf '%s\n' "$out" | grep -c '^SCRIPT ERROR')
	if [ "$rc" = "124" ]; then
		echo "TIMEOUT (a script error aborts _run before quit — check the method names)"
		broken=$((broken + 1))
	elif [ -z "$fails" ]; then
		echo "NO RESULT"
		printf '%s\n' "$out" | grep -E 'SCRIPT ERROR|Nonexistent|Invalid' | head -3 | sed 's/^/    /'
		broken=$((broken + 1))
	elif [ "$fails" = "0" ] && [ "$serrs" = "0" ]; then
		echo "ok"
		passed=$((passed + 1))
	elif [ "$fails" = "0" ]; then
		echo "$serrs SCRIPT ERROR(S)"
		printf '%s\n' "$out" | grep -A1 '^SCRIPT ERROR' | head -6 | sed 's/^/    /'
	else
		echo "$fails FAILED"
		printf '%s\n' "$out" | grep -E '^FAIL:' | head -8 | sed 's/^/    /'
	fi
done

note=""; [ "$broken" -gt 0 ] && note=", $broken did not report"
echo "── $passed/$total ok$note"
[ "$passed" = "$total" ]
