#!/bin/bash
# Runs the automated checks side by side (Git Bash):  bash tests/run_all.sh [names...]
# With no names it runs everything.
cd "$(dirname "$0")/.."
G="${GODOT:-/c/Users/Marint/Downloads/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe}"
OUT="${TEST_OUT:-$(mktemp -d)}"
names=("$@")
[ ${#names[@]} -eq 0 ] && names=(test_map test_step1 test_countries test_units test_combat test_economy test_works test_supply test_command test_alerts test_population test_production test_research test_save test_save_ui test_ui)
# Runs one test. A script that does not compile leaves Godot waiting for ever,
# so the test is stopped as soon as Godot reports one.
run() {
	timeout 300 "$G" --headless --path . --script "res://tests/$1.gd" > "$OUT/$1.txt" 2>&1 &
	local pid=$!
	local waited=0
	while kill -0 $pid 2>/dev/null; do
		# A script error can stop a test half-way, so that it never ends: give
		# it 10 more seconds.
		if grep -q 'SCRIPT ERROR' "$OUT/$1.txt"; then
			waited=$((waited + 1))
			[ $waited -gt 20 ] && kill $pid 2>/dev/null
		fi
		if grep -qE 'Parse Error|Compile Error' "$OUT/$1.txt"; then
			kill $pid 2>/dev/null
			break
		fi
		sleep 0.5
	done
	wait $pid
	echo $? > "$OUT/$1.code"
}
# Bring the saved map up to date once, so the tests do not all build it at the same time.
run warm_cache
for n in "${names[@]}"; do run "$n" & done
wait
bad=0
for n in "${names[@]}"; do
	echo "$n: exit $(cat "$OUT/$n.code"), $(grep -cE '^PASS' "$OUT/$n.txt") passed, $(grep -cE '^FAIL' "$OUT/$n.txt") failed"
	grep -E '^FAIL|SCRIPT ERROR|ERROR seen' "$OUT/$n.txt" | head -5
	[ "$(cat "$OUT/$n.code")" = 0 ] || bad=1
done
exit $bad
