-- Lua checks for dictation.lua and meetings.lua, run in plain Lua with the Hammerspoon stand-in (stub.lua).
--     lua tests/lua/run.lua
-- Each check gets a fresh copy of Earshot in a throwaway folder, its own home folder and made-up calls. Nothing
-- touches your real Hammerspoon, your calls or your clipboard.
local HERE = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
if HERE:sub(1, 1) ~= "/" then local p = io.popen("pwd"); HERE = p:read("*l") .. "/" .. HERE; p:close() end
local REPO = os.getenv("EARSHOT_CODE") or HERE:gsub("/tests/lua$", "")   -- or another copy, such as an older version
package.path = HERE .. "/?.lua;" .. package.path

local function sh(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function run(cmd) local p = io.popen(cmd); local o = p:read("*a"); p:close(); return o end
local function write(path, s) local f = assert(io.open(path, "w")); f:write(s); f:close() end
local function read(path) local f = io.open(path); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
local function exists(path) return run("test -e " .. sh(path) .. " && echo y") == "y\n" end

local realGetenv = os.getenv
local S, root, install, home, meet

-- A fresh world: Earshot copied to install/ (an apostrophe in the folder name on purpose), home/, meetings/.
local function fresh(opts)
  opts = opts or {}
  package.loaded.stub = nil
  S = require("stub")
  root = run("mktemp -d /tmp/earshot-lua-XXXXXX"):gsub("%s+$", "")
  install, home, meet = root .. "/Sam's Earshot", root .. "/home", root .. "/meetings"
  run("mkdir -p " .. sh(install) .. " " .. sh(home .. "/.config/earshot") .. " " .. sh(meet) .. " " .. sh(root .. "/tmp"))
  for _, f in ipairs({ "dictation.lua", "meetings.lua", "pitch.lua", "prompter.lua", "words.example.txt", "snippets.example.txt",
                       "fixes.example.txt" }) do
    run("cp " .. sh(REPO .. "/" .. f) .. " " .. sh(install .. "/" .. f))
  end
  write(install .. "/meeting_followups.py", "")
  write(install .. "/settings.json", opts.settings or ('{"meetings_folder": "' .. meet .. '", "call_reviews": true, "follow_ups": true}'))
  if opts.choice then write(home .. "/.config/earshot/choices.json", '{"cloud": "' .. opts.choice .. '"}') end
  os.getenv = function(k)
    if k == "HOME" then return home elseif k == "TMPDIR" then return root .. "/tmp/" end
    return realGetenv(k)
  end
  hs.screen = { mainScreen = function() return { frame = function() return { x = 0, y = 0, w = 1440, h = 900 } end } end }
  hs.webview.usercontent = { new = function()
    return { setCallback = function(self, fn) S.panelCallback = fn; return self end }
  end }
  hs.webview.new = function()                               -- a panel: every call returns the panel, html is kept
    return setmetatable({ html = function(self, s) S.panelHtml = s; return self end },
      { __index = function() return function(self) return self end end })
  end
end
local function load(name) return dofile(install .. "/" .. name) end
local function call(name, meta)
  local folder = meet .. "/" .. name
  run("mkdir -p " .. sh(folder))
  if meta then write(folder .. "/meeting.json", meta) end
  return folder
end
local function done() os.getenv = realGetenv; run("rm -rf " .. sh(root)) end

local checks, failed = {}, 0
local function check(name, fn) checks[#checks + 1] = { name = name, fn = fn } end
local function eq(a, b, what) if a ~= b then error((what or "") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

------------------------------------------------------------------ meetings.lua: the privacy rule
check("the menu's privacy rule matches earshot_privacy.py, case by case", function()
  local metas = { send = '{"local_only": false}', ["local"] = '{"local_only": true}', missing = "{}",
    string = '{"local_only": "false"}', broken = "{not json" }
  local choices = { on = '{"cloud": "on"}', off = '{"cloud": "off"}', unset = false, odd = '{"cloud": "yes"}', broken = "{x" }
  local settings = { ["true"] = "true", missing = false, string = '"true"', one = "1" }
  local n = 0
  for sk, sv in pairs(settings) do
    for ck, cv in pairs(choices) do
      fresh({ settings = '{"meetings_folder": "' .. "MEET" .. '"' .. (sv and (', "call_reviews": ' .. sv) or "") .. "}" })
      write(install .. "/settings.json", (read(install .. "/settings.json"):gsub("MEET", meet)))
      if cv then write(home .. "/.config/earshot/choices.json", cv) end
      local M = load("meetings.lua")
      for mk, mv in pairs(metas) do
        local f = call("2026-12-01 1000 " .. mk, mv)
        local want = mk == "send" and ck == "on" and sk == "true"
        eq(M.maySend(f, "call_reviews"), want, mk .. "/" .. ck .. "/" .. sk)
        n = n + 1
      end
      done()
    end
  end
  eq(n, 100, "cases")
end)

check("sending a call that may not go asks first, and No sends nothing", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  local loc = call("2026-12-01 1000 local", '{"local_only": true}')
  local ok, once = M.sendOK(loc, "for a review", "call_reviews")
  eq(ok, false, "declined"); eq(#S.dialogs, 1, "asked")
  assert(S.dialogs[1].title:find("Keep this call on my Mac"), S.dialogs[1].title)
  S.answers = { "Send this once" }
  ok, once = M.sendOK(loc, "for a review", "call_reviews")
  eq(ok, true, "sent on yes"); eq(once, true, "as a one-time send")
  local snd = call("2026-12-01 1100 send", '{"local_only": false}')
  ok, once = M.sendOK(snd, "for a review", "call_reviews")
  eq(ok, true, "allowed call"); eq(once, false, "no --send needed"); eq(#S.dialogs, 2, "not asked")
  done()
end)

check("with coaching off, even a call marked to send asks first", function()
  fresh({ choice = "off" })
  local M = load("meetings.lua")
  local snd = call("2026-12-01 1100 send", '{"local_only": false}')
  local ok = M.sendOK(snd, "for a review", "call_reviews")
  eq(ok, false, "declined"); assert(S.dialogs[1].title:find("coaching is off"))
  done()
end)

check("a call recorded with coaching off or unchosen is saved as kept on the Mac", function()
  for _, choice in ipairs({ "off", false }) do
    fresh({ choice = choice or nil })
    local M = load("meetings.lua")
    M.start("a goal", false, false)
    local name = run("ls " .. sh(meet) .. " | grep '^20'"):gsub("%s+$", "")
    local meta = S.json.decode(read(meet .. "/" .. name .. "/meeting.json"))
    eq(meta.local_only, true, tostring(choice))
    done()
  end
end)

check("a call from the calendar keeps the time it was booked for", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  M.pendingEvent = { title = "Sync with Sam", start_ts = 2000000000, end_ts = 2000001800, people = {} }
  M.start("a goal", false, false)
  local name = run("ls " .. sh(meet) .. " | grep '^20'"):gsub("%s+$", "")
  local meta = S.json.decode(read(meet .. "/" .. name .. "/meeting.json"))
  eq(meta.booked_start, 2000000000, "start"); eq(meta.booked_end, 2000001800, "end")
  done()
end)

check("the first-use choice is saved, and follow-ups ask first on a new Mac", function()
  fresh()
  local M = load("meetings.lua")
  M.chooseCloud()
  assert(S.panelHtml:find("Use Claude coaching", 1, true))
  S.panelCallback({ body = { cloud = "on" } })
  local c = S.json.decode(read(home .. "/.config/earshot/choices.json"))
  eq(c.cloud, "on"); eq(c.follow_ups_mode, "review")
  done()
  fresh()                                                   -- a Mac that already had follow-ups keeps them automatic
  local had = call("2026-11-01 1000 old", '{"local_only": false}')
  write(had .. "/followups.json", '{"items": []}')
  M = load("meetings.lua")
  M.chooseCloud(); S.panelCallback({ body = { cloud = "on" } })
  eq(S.json.decode(read(home .. "/.config/earshot/choices.json")).follow_ups_mode, "auto")
  done()
end)

check("audio cleanup removes old recordings but never follows a link", function()
  fresh({ choice = "on" })
  local outside = root .. "/outside"
  run("mkdir -p " .. sh(outside) .. " && echo keep > " .. sh(outside .. "/me.wav") .. " && echo keep > " .. sh(outside .. "/meeting.json"))
  local f = call("2026-10-01 1000 Zoom", '{"local_only": true}')
  write(f .. "/them.wav", "old audio")
  run("ln -s " .. sh(outside .. "/me.wav") .. " " .. sh(f .. "/me.wav"))
  run("ln -s " .. sh(outside) .. " " .. sh(meet .. "/2026-10-02 1000 Linked"))
  run("touch -h -t 202609010000 " .. sh(f .. "/them.wav") .. " " .. sh(f .. "/me.wav") .. " " .. sh(outside .. "/me.wav"))
  local M = load("meetings.lua")
  M.cleanup(os.time())
  eq(exists(f .. "/them.wav"), false, "old recording removed")
  eq(exists(outside .. "/me.wav"), true, "a linked file's target is left alone")
  eq(exists(f .. "/me.wav"), true, "the link itself is left alone")
  done()
end)

check("Don't grade this one on All my calls leaves only that reviewed call out, and Grade it again counts it", function()
  fresh({ choice = "on" })
  local f = call("2026-10-01 1000 Zoom", '{"local_only": false}')
  write(f .. "/review.json", "{}")
  local unreviewed = call("2026-10-02 1000 Zoom", '{"local_only": false}')
  local M = load("meetings.lua")
  eq(M.gradeLink({ call = "2026-10-01 1000 Zoom", count = "0" }), true, "a reviewed call")
  eq(exists(f .. "/leave-out.json"), true, "left out")
  eq(M.gradeLink({ call = "2026-10-01 1000 Zoom", count = "1" }), true, "grade it again")
  eq(exists(f .. "/leave-out.json"), false, "counted again")
  eq(M.gradeLink({ call = "2026-10-02 1000 Zoom", count = "0" }), false, "a call with no review")
  eq(exists(unreviewed .. "/leave-out.json"), false, "nothing written without a review")
  eq(M.gradeLink({ call = "2026-10-01 1000 Zoom/../../x", count = "0" }), false, "a path out of the folder")
  eq(M.gradeLink({ call = "../outside", count = "0" }), false, "not a call's name")
  eq(M.gradeLink(nil), false, "no call named")
  done()
end)

check("morning prep: today's calls are guessed, your goal is never overwritten, and it opens once a morning", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  local base = os.time({ year = 2031, month = 12, day = 10, hour = 9, min = 0 })   -- in the future, so the clock never matters
  local function ev(id, title, h, extra)
    local e = { id = id, title = title, is_call = true, start = "2026-12-10T" .. h, start_ts = base + (h * 3600) - 9 * 3600,
                end_ts = base + (h * 3600) - 8 * 3600, people = {} }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  M.events = { ev("a", "Sample sync with Sam (made up)", 13), ev("b", "Sample lunch (made up)", 12),
               ev("c", "Sample dentist (made up)", 15, { video = "https://example.com/j/1" }),
               ev("old", "Sample earlier call (made up)", 8), ev("tmw", "Sample call tomorrow (made up)", 33) }
  eq(M.likelyCall(M.events[1]), true, "a call word in the title")
  eq(M.likelyCall(M.events[2]), false, "lunch isn't ticked")
  eq(M.likelyCall(M.events[3]), true, "a video link counts")
  local today = M.todaysCalls(base)
  eq(#today, 3, "only today's, still to come"); eq(today[1].id, "b", "oldest first")
  -- your goal stays when Claude's draft comes back; the card is built for the call card
  M.savePrep(M.events[1], { goal = "My own goal", notes = "my notes" })
  local p = M.savePrep(M.events[1], { ideas = { goal = "Claude's goal", opener = "Hi", questions = { "q1", "q2" }, watch_for = "w" } })
  eq(p.goal, "My own goal", "her goal kept"); eq(p.notes, "my notes", "her notes kept")
  eq(p.card.opener, "Hi", "card opener"); eq(#p.card.questions, 2, "card questions")
  local saved = hs.json.read(meet .. "/prep.json")
  eq(saved.a.goal, "My own goal", "written to prep.json")
  -- the real window: it opens and is filled in once the page has loaded
  local scr = { frame = function() return { x = 0, y = 25, w = 1440, h = 875 } end,
                fullFrame = function() return { x = 0, y = 0, w = 1440, h = 900 } end }
  hs.screen.mainScreen = function() return scr end
  local navFn, ran = nil, {}
  hs.webview.new = function()
    return setmetatable({ navigationCallback = function(self, fn) navFn = fn; return self end,
                          evaluateJavaScript = function(self, code) ran[#ran + 1] = code; return self end },
      { __index = function() return function(self) return self end end })
  end
  M.prepOverlay()
  navFn("didFinishNavigation")
  eq(#ran, 1, "the page is filled in"); eq(ran[1]:sub(1, 6), "load([", "with today's calls")
  M.closeOverlay()
  local list = M.prepOverlay(M.events[5], true)
  eq(list[1].title, "Sample call tomorrow (made up)", "a call picked from the menu leads, ticked")
  eq(list[1].tick, true, "picked call ticked")
  -- once a morning: not before 7, not while away, then once only
  hs.host = { idleTime = function() return 10 end }
  local opened = 0
  M.prepOverlay = function() opened = opened + 1 end
  eq(M.morningPrep(base - 3 * 3600), false, "not at 6 am")
  hs.host = { idleTime = function() return 900 end }
  eq(M.morningPrep(base), false, "not while you're away from the Mac")
  hs.host = { idleTime = function() return 10 end }
  eq(M.morningPrep(base), true, "opens when you're back")
  eq(M.morningPrep(base + 600), false, "and only once that day")
  eq(opened, 1, "opened once")
  done()
end)

------------------------------------------------------------------ dictation.lua
local function dictation()
  fresh({ choice = "on" })
  return load("dictation.lua")
end

check("words go where you started talking", function()
  local D = dictation()
  D.paste("hello there ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 1); eq(S.pasted[1].app, "Notes"); eq(S.pasted[1].text, "hello there ")
  assert(read(install .. "/history.txt"):find("hello there"))
  done()
end)

check("if you moved to another app, nothing is pasted and the words wait", function()
  local D = dictation()
  S.front = { pid = 200, name = "Slack", win = 7 }
  D.paste("private words ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 0, "pasted"); eq(D.held(), "private words ")
  assert(S.alerts[#S.alerts]:find("Slack"))
  D.pasteHeld()                                             -- Control-Option-V, where you are now
  eq(#S.pasted, 1); eq(S.pasted[1].app, "Slack"); eq(D.held(), nil)
  done()
end)

check("another window of the same app counts as moving", function()
  local D = dictation()
  S.front = { pid = 100, name = "Notes", win = 2 }
  D.paste("x ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 0)
  done()
end)

check("a password field gets nothing, and nothing goes to history", function()
  local D = dictation()
  S.secure = true
  D.paste("secret words ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 0); eq((read(install .. "/history.txt") or ""):find("secret") , nil)
  D.pasteHeld()
  eq(#S.pasted, 0, "still refused while secure typing is on")
  done()
end)

check("secure typing left on by another app (Chrome) doesn't stop your words", function()
  local D = dictation()
  S.secure = true; S.securePid = 94101                                -- Chrome, in the background
  D.paste("hello there ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 1, "pasted into Notes"); eq(S.pasted[1].text, "hello there ")
  S.securePid = 100                                                   -- now Notes itself has a password field
  D.paste("secret ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 1, "nothing pasted into the password field")
  S.secure, S.securePid = nil, nil
  done()
end)

check("your clipboard comes back, images included", function()
  local D = dictation()
  hs.pasteboard.writeAllData({ ["public.png"] = "PNGDATA" })
  D.paste("words ", { pid = 100, name = "Notes", win = 1 })
  S.runTimers()
  eq(S.board.items["public.png"], "PNGDATA"); eq(S.board.items["public.utf8-plain-text"], nil)
  done()
end)

check("something you copy meanwhile isn't overwritten", function()
  local D = dictation()
  hs.pasteboard.setContents("old")
  D.paste("words ", { pid = 100, name = "Notes", win = 1 })
  hs.pasteboard.setContents("copied just now")
  S.runTimers()
  eq(hs.pasteboard.getContents(), "copied just now")
  done()
end)

check("an empty clipboard is emptied again, so your words don't sit there", function()
  local D = dictation()
  D.paste("words ", { pid = 100, name = "Notes", win = 1 })
  S.runTimers()
  eq(hs.pasteboard.getContents(), nil)
  done()
end)

check("two quick dictations queue, and your clipboard survives both", function()
  local D = dictation()
  hs.pasteboard.setContents("mine")
  D.paste("one ", { pid = 100, name = "Notes", win = 1 })
  D.paste("two ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 1, "second waits")
  S.runTimers(); S.runTimers()
  eq(#S.pasted, 2); eq(S.pasted[2].text, "two "); eq(hs.pasteboard.getContents(), "mine")
  done()
end)

check("a clip that fails is kept to try again; one that works is deleted", function()
  local D = dictation()
  local clip = root .. "/tmp/dictation-1-1.wav"
  write(clip, string.rep("\0", 44) .. "audio")
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  D.transcribe(clip)
  S.posts[1].fn(500, "server error")
  eq(exists(clip), false, "original"); eq(exists(root .. "/tmp/earshot-retry.wav"), true, "kept for retry")
  D.transcribe(root .. "/tmp/earshot-retry.wav")
  S.posts[2].fn(200, "hello")
  eq(exists(root .. "/tmp/earshot-retry.wav"), false, "deleted once its words are back")
  done()
end)

check("a clip that comes back looping is asked again with the whole clip, and repeats are kept once", function()
  local D = dictation()
  local clip = root .. "/tmp/dictation-1-3.wav"
  write(clip, string.rep("\0", 44) .. string.rep("a", 32000 * 10))           -- ten seconds
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  D.transcribe(clip)
  assert(S.posts[1].body:find('name="audio_ctx"\r\n\r\n704', 1, true), "first try sized to the clip")
  local loop = "Can we make a list of everything in the package, please? "
  S.posts[1].fn(200, "Okay. " .. loop .. loop .. loop)
  eq(#S.posts, 2, "asked again")
  assert(S.posts[2].body:find('name="audio_ctx"\r\n\r\n1500', 1, true), "second try sees the whole clip")
  S.posts[2].fn(200, "Okay. " .. loop .. loop)
  S.runTimers(); S.runTimers()
  eq(#S.posts, 2, "asked only once more")
  local typed = S.pasted[#S.pasted].text
  eq(select(2, typed:gsub("package", "")), 1, "the repeat is typed once: " .. typed)
  eq(exists(clip), false, "clip deleted once the words are back")
  local same, cut = D.repeats("no no no I said no")
  eq(cut, 0, "short repeats people really say stay: " .. same)
  done()
end)

check("a frozen server is forced off and on, and the kept recording is typed by itself", function()
  local D = dictation()
  local clip = root .. "/tmp/dictation-1-4.wav"
  write(clip, string.rep("\0", 44) .. "audio")
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  S.now = 1000
  D.transcribe(clip)
  S.now = 1060                                                       -- a minute later the request gives up
  local killed = #S.executed
  S.posts[1].fn(-1, "")
  eq(exists(root .. "/tmp/earshot-retry.wav"), true, "kept")
  assert(#S.executed > killed and S.executed[#S.executed]:find("pkill %-9"), "the frozen server was forced off")
  local waiting = S.timers; S.timers = {}                            -- 12 seconds on: tried again by itself
  for _, t in ipairs(waiting) do if t.secs == 12 and not t.stopped then t.fn() end end
  eq(#S.posts, 2, "the kept recording was sent again")
  S.posts[2].fn(200, "every word I said")
  S.runTimers(); S.runTimers()
  eq(S.pasted[#S.pasted].text, "Every word I said ", "typed where you were")
  eq(exists(root .. "/tmp/earshot-retry.wav"), false, "and the recording deleted")
  S.now = nil
  done()
end)

check("a timeout keeps the clip too", function()
  local D = dictation()
  local clip = root .. "/tmp/dictation-1-2.wav"
  write(clip, string.rep("\0", 44) .. "audio")
  D.transcribe(clip)
  local waiting = S.timers; S.timers = {}
  for _, t in ipairs(waiting) do if t.secs == 20 and not t.stopped then t.fn() end end
  eq(exists(root .. "/tmp/earshot-retry.wav"), true)
  done()
end)

check("paused history saves nothing new", function()
  local D = dictation()
  hs.settings.set("earshot.historyPaused", true)
  D.paste("not saved ", { pid = 100, name = "Notes", win = 1 })
  eq((read(install .. "/history.txt") or ""):find("not saved"), nil)
  done()
end)

------------------------------------------------------------------ prompter.lua: the teleprompter
local SCRIPT = [[Hi, I'm Melissa. For twenty years I produced animation at studios like DreamWorks and Paramount.

Now I make AI films and the tools behind them. Today I want to show you how a teleprompter can follow your voice, so you never lose your place again.

Let's start with the basics. Write your script, paste it in, and read it out loud.]]

check("a pasted post's page leftovers are left out, so the end is the last thing you read", function()
  local P = dictation().prompter
  local script = "Hit reply and tell me which post you read first!\n\nFeel free to visit me here too : personal site!\n\n"
    .. "4 Likes\n∙\n1 Restack\nComments\nWrite your reply rules\nSet standards for community behavior\n\nWrite a comment...\n\n"
  local tokens = P.parse(script)
  eq(tokens[#tokens].t, "site!", "ends at the last line read aloud")
  local kept = P.parse("Leave a comment if you agree. Share this with a friend.")
  eq(kept[#kept].t, "friend.", "the same words inside a sentence stay")
  done()
end)

check("the teleprompter finds your place: reading, mishearing, skipping, going back, not ad-libs", function()
  local P = dictation().prompter
  local tokens, words = P.parse(SCRIPT)
  local function at(pos, said)
    local p = P.follow(words, pos, P.heard(said))
    return p and (words[p] and tokens[words[p].tok].t or "END") or "nowhere"
  end
  eq(at(1, "Hi, I'm Melissa. For 20 years"), "I", "the start, a number as digits")
  eq(at(9, "produced animation at studios like Dreamworks and"), "Paramount.", "reading on")
  eq(at(17, "now i make a i films and the tools behind them today"), "I", "a misheard word")
  eq(at(20, "let's start with the basics write your"), "script,", "a skipped sentence")
  eq(at(40, "today I want to show you how a teleprompter"), "can", "going back to redo a line")
  eq(at(30, "the"), "nowhere", "one common word moves nothing")
  eq(at(20, "um so yeah basically what I'm doing here is"), "nowhere", "an ad-lib moves nothing")
  eq(at(55, "paste it in and read it out loud"), "END", "the end")
  done()
end)

check("the teleprompter listens on this Mac only, keeps the call prompt away, and deletes its sound", function()
  local D = dictation()
  local P = D.prompter
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  eq(D.busy(), true, "busy while listening, so the call recorder doesn't ask")
  local mic = S.tasks[#S.tasks]
  assert(mic.path:find("ffmpeg"), "the mic is ffmpeg"); eq(mic.args[#mic.args], P.LIVE, "recording to its one temporary file")
  write(P.LIVE, string.rep("\0", 32000 * 2))                         -- two seconds of sound
  P.listenNow()
  eq(#S.posts, 1, "one check sent"); eq(S.posts[1].url, "http://127.0.0.1:8178/inference", "to the speech server on this Mac")
  S.posts[1].fn(200, " Hi, I'm Melissa. For twenty years")
  eq(P.where(), 7, "the place moved to the next word to read")
  P.message({ stop = true })
  eq(D.busy(), false, "not busy once stopped"); eq(mic.terminated, true, "the mic is off")
  eq(exists(P.LIVE), false, "the sound file is deleted")
  done()
end)

check("the teleprompter skips web addresses, and Control-Option-T turns it off when it's up", function()
  local D = dictation()
  local P = D.prompter
  local tokens, words = P.parse("Read this (https://example.com/p/one): then www.example.com and stop.")
  local shown = {}
  for _, t in ipairs(tokens) do shown[#shown + 1] = t.t end
  eq(table.concat(shown, " "), "Read this then and stop.", "addresses left out")
  eq(#words, 5, "and not listened for")
  local scr = { name = function() return "Built-in Retina Display" end,
                frame = function() return { x = 0, y = 37, w = 1512, h = 945 } end,
                fullFrame = function() return { x = 0, y = 0, w = 1512, h = 982 } end }
  hs.screen.allScreens = function() return { scr } end
  hs.screen.mainScreen = function() return scr end
  P.open()                                                         -- Control-Option-T: the panel comes up
  eq(P.win ~= nil, true, "open")
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  local mic = S.tasks[#S.tasks]
  P.open()                                                         -- Control-Option-T again, mid-read
  eq(P.win, nil, "turned off")
  eq(mic.terminated, true, "closing turns the mic off")
  eq(D.busy(), false, "and it's not busy")
  done()
end)

check("reaching the end of the script turns the teleprompter's mic off at once", function()
  local D = dictation()
  local P = D.prompter
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  local mic = S.tasks[#S.tasks]
  write(P.LIVE, string.rep("\0", 32000 * 2))
  P.message({ finished = true })
  eq(mic.terminated, true, "the mic is off"); eq(exists(P.LIVE), false, "the sound file is deleted")
  eq(D.busy(), false, "not busy, so the call recorder can ask again")
  P.message({ close = true })
  done()
end)

check("an answer that never comes doesn't freeze the teleprompter, and a late one is ignored", function()
  local P = dictation().prompter
  S.now = 1000
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  write(P.LIVE, string.rep("\0", 32000 * 2))
  P.listenNow(); eq(#S.posts, 1, "first check sent")
  S.now = 1003; P.listenNow(); eq(#S.posts, 1, "still waiting at 3 s")
  S.now = 1006; P.listenNow(); eq(#S.posts, 2, "gave up at 5 s and sent the next")
  S.posts[1].fn(200, " Hi, I'm Melissa. For twenty years I produced animation")
  eq(P.where(), 1, "the late answer is ignored")
  S.posts[2].fn(200, " Hi, I'm Melissa. For twenty years")
  eq(P.where(), 7, "the new answer moves you on")
  P.message({ close = true }); S.now = nil
  done()
end)

check("if the speech server fails three times, the teleprompter stops listening and scrolls instead", function()
  local P = dictation().prompter
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  write(P.LIVE, string.rep("\0", 32000 * 2))
  for i = 1, 3 do P.listenNow(); S.posts[i].fn(500, "error") end
  eq(P.busy(), false, "listening stopped"); eq(exists(P.LIVE), false, "the sound file is deleted")
  done()
end)

for _, c in ipairs(checks) do
  local ok, err = pcall(c.fn)
  if not ok then failed = failed + 1; print("FAIL  " .. c.name .. "\n      " .. tostring(err)); pcall(done)
  else print("ok    " .. c.name) end
end
print(string.format("\n%d of %d Lua checks passed.", #checks - failed, #checks))
os.exit(failed == 0 and 0 or 1)
