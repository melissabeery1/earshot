#!/bin/bash
# Runs every check. Nothing here uses your real calls, your Claude sign-in or your Reminders, and nothing is sent.
#     ./tests/run.sh
# To check another copy of Earshot (an older version, say), point EARSHOT_CODE at its folder:
#     EARSHOT_CODE=/path/to/other/earshot ./tests/run.sh
cd "$(dirname "$0")" || exit 1
LUA=$(command -v lua || echo /opt/homebrew/bin/lua)
status=0
echo "Python checks"
out=$(python3 -W ignore -m unittest test_privacy test_derived test_isolation test_followups test_quotes test_files test_science test_person 2>&1) || status=1
if [ $status -ne 0 ]; then echo "$out" | grep -E "^(FAIL|ERROR):"; fi
echo "$out" | tail -n 3
echo
echo "Lua checks"
if [ -x "$LUA" ]; then "$LUA" lua/run.lua || status=1
else echo "Lua isn't installed (brew install lua), so the Lua checks were skipped."; status=1; fi
exit $status
