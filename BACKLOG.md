# Development backlog

Known edge cases kept for later. Nothing here is in progress.

## Teleprompter

Left open after the 11 Dec 2026 review fix (late answers are dropped on every jump, pause, carry-on, end, Script, close and speech server restart).

- **Sound from before a jump.** Each check sends the last 4 seconds of sound. Right after you click a word or press an arrow, that sound can still hold words you said before the jump. The matcher only looks near your new place, so this rarely moves you, but it can nudge you once.
- **The answer isn't cancelled at the server.** A dropped answer is ignored when it arrives, but the speech server still works on it. On a slow Mac that can delay the next check by a moment.
- **The page's counter is checked by reading its code.** `tests/lua/run.lua` confirms the page's `follow()` ignores an older counter and that each action sends the new one, but the page's JavaScript isn't run in a browser in the tests.
- **No end-to-end freeze test.** A frozen speech server is tested with stand-ins (`tests/lua/stub.lua`), not by freezing the real server.
