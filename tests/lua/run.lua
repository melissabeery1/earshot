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

check("follow-ups waiting for you are offered at the top of the menu, from the last two weeks only", function()
  fresh({ choice = "on" })
  local today = os.date("%Y-%m-%d")
  local new = call(today .. " 1000 made-up", '{"local_only": false}')
  write(new .. "/followups.json", '{"items": [{"id": "a1", "title": "Made-up task"}, {"id": "a2", "title": "Done one", "in_reminders": true}]}')
  local old = call("2020-01-01 1000 old", '{"local_only": false}')
  write(old .. "/followups.json", '{"items": [{"id": "b1", "title": "Long ago"}]}')
  local M = load("meetings.lua")
  local hits = {}
  for _, x in ipairs(M.menuItems()) do if x.title:find("^Choose follow%-ups") then hits[#hits + 1] = x.title end end
  eq(#hits, 1, "only the recent call"); assert(hits[1]:find("(1)", 1, true), hits[1])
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

check("people tab: a save from the page never wipes a brief, and a lookup sends the person and the call", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  local e = { id = "a", title = "Sample intro (made up)", is_call = true, start = "2031-12-10T13:00:00Z",
              start_ts = os.time() + 3600, end_ts = os.time() + 7200, people = {} }
  M.savePrep(e, { goal = "My made-up goal" })
  M.savePeople(e, { { id = "p1", name = "Sam Sample (made up)", linkedin = "", hint = "Made Up Studio" },
                    { id = "bad id!", name = "x" } })
  local P = function() return hs.json.read(meet .. "/prep.json").a end
  eq(#P().people, 1, "a person with a bad id is dropped")
  M.saveLook(e, "p1", { brief = { summary = "Made-up summary", they_care_about = { "x" } }, found = {} })
  M.savePeople(e, { { id = "p1", name = "Sam Sample (made up)", linkedin = "https://www.linkedin.com/in/x", hint = "" } })
  eq(P().people[1].look.brief.summary, "Made-up summary", "the brief survives a save from the page")
  eq(P().people[1].linkedin, "https://www.linkedin.com/in/x", "the new link is saved")
  eq(P().goal, "My made-up goal", "the goal is untouched")
  eq(#M.whoTheyAre(P()), 1, "Get ideas hears who they are")
  local inv = M.invitePeople({ people = { "Sam Sample <sam@example.com>", "jo@madeupstudio.com", "pat@gmail.com" } })
  eq(inv[1].name, "Sam Sample", "a name from the invite"); eq(inv[2].name, "", "no name from an email alone")
  eq(inv[2].hint, "works at madeupstudio.com", "its company as a hint"); eq(inv[3].hint, "", "not a personal mail domain")
  local said
  local before = #S.tasks
  M.lookUp(e, 0, "p1", function(code) said = code end, function() return true end)
  eq(#S.tasks, before + 1, "one lookup started")
  local t = S.tasks[#S.tasks]
  eq(t.args[1]:match("meeting_person%.py$") ~= nil, true, "it runs meeting_person.py")
  local job = hs.json.read(t.args[2])
  eq(job.person.name, "Sam Sample (made up)", "with the person"); eq(job.call.goal, "My made-up goal", "and the call's goal")
  t.done(0, hs.json.encode({ brief = { summary = "Fresh made-up brief" }, found = {} }), "")
  eq(said:sub(1, 7), "looked(", "the page is told")
  eq(P().people[1].look.brief.summary, "Fresh made-up brief", "and it's saved")
  -- photos (15 Dec 2026): a search photo is kept, survives a save from the page, and never replaces one she added
  local jpg = "data:image/jpeg;base64,/9j/madeUpPhoto=="
  t.done(0, hs.json.encode({ brief = { summary = "Brief with a photo" }, found = {}, photo = { src = jpg, page = "https://example.com/team" } }), "")
  eq(P().people[1].photo.by, "search", "the search's photo is saved"); eq(P().people[1].look.photo, nil, "apart from the brief")
  M.savePeople(e, { { id = "p1", name = "Sam Sample (made up)", linkedin = "", hint = "" } })
  eq(P().people[1].photo.src, jpg, "a save from the page keeps the photo")
  M.savePhoto(e, "p1", { src = jpg .. "AA", by = "you" })
  t.done(0, hs.json.encode({ brief = { summary = "Again" }, found = {}, photo = { src = jpg, page = "" } }), "")
  eq(P().people[1].photo.by, "you", "Look again never replaces your own photo")
  M.savePhoto(e, "p1", { no = jpg })
  t.done(0, hs.json.encode({ brief = { summary = "Again" }, found = {}, photo = { src = jpg, page = "" } }), "")
  eq(P().people[1].photo.src, nil, "and Not them keeps that one away")
  eq(M.photoOK("data:image/svg+xml;base64,PHN2Zz4="), false, "only JPEGs"); eq(M.photoOK(jpg), true, "a JPEG is fine")
  M.lookUp(e, 0, "nobody", function(code) said = code end, function() return true end)
  eq(said:find("Couldn't find", 1, true) ~= nil, true, "an unknown row is answered, not run")
  eq(#S.tasks, before + 1, "and nothing more is started")
  done()
end)

check("a meeting that moves keeps its prep; a repeating one never borrows another week's", function()
  fresh({ choice = "on" })
  local now = os.time()
  local function ev(id, series, t) return { id = id, series = series, title = "Made-up call " .. series, is_call = true,
    start = os.date("!%Y-%m-%dT%H:%M:%SZ", t), start_ts = t, end_ts = t + 1800, people = {} } end
  local old, new = now + 86400, now + 86400 + 5 * 3600
  local events = { ev("once@x@" .. new, "once@x", new), ev("weekly@x@" .. new, "weekly@x", new),
                   ev("weekly@x@" .. (new + 7 * 86400), "weekly@x", new + 7 * 86400) }
  write(meet .. "/upcoming-calendar.json", hs.json.encode(events))
  write(meet .. "/prep.json", hs.json.encode({ ["once@x@" .. old] = { goal = "Made-up goal, moved" },
    ["weekly@x@" .. old] = { goal = "Made-up weekly goal" }, ["once@x@" .. (now - 3 * 86400)] = { goal = "past" } }))
  local M = load("meetings.lua")
  eq(M.followMoves(now), 1, "one entry moved")
  local P = hs.json.read(meet .. "/prep.json")
  eq(P["once@x@" .. new] and P["once@x@" .. new].goal, "Made-up goal, moved", "the moved meeting has its prep")
  eq(P["once@x@" .. old], nil, "nothing left at the old time")
  eq(P["weekly@x@" .. new], nil, "a weekly call borrows nothing"); eq(P["weekly@x@" .. old].goal, "Made-up weekly goal", "its prep stays put")
  eq(M.followMoves(now), 0, "running it again changes nothing")
end)

check("past calls open again from their prep, and days with nothing prepped are skipped", function()
  fresh({ choice = "on" })
  local now = os.time()
  local function iso(t) return os.date("!%Y-%m-%dT%H:%M:%SZ", t) end
  local d3, d10 = now - 3 * 86400, now - 10 * 86400
  write(meet .. "/upcoming-calendar.json", hs.json.encode({}))
  write(meet .. "/prep.json", hs.json.encode({
    ["a@" .. d3] = { title = "Made-up call three days ago", start = iso(d3), goal = "Made-up goal",
                     people = { { id = "p1", name = "Sam Sample (made up)", look = { brief = { summary = "made up" } } } } },
    ["b@x"] = { title = "Made-up call ten days ago", start = os.date("%Y-%m-%dT%H:%M:%S-07:00", d10 - 7 * 3600 - (os.time(os.date("!*t", now)) - now)) },
    ["c@" .. (now + 86400)] = { title = "Made-up call tomorrow, not on the calendar", start = iso(now + 86400) } }))
  local M = load("meetings.lua")
  local days = M.pastDays(now)
  eq(#days, 2, "two past days have prep"); eq(days[1], -3, "the nearest first"); eq(days[2], -10, "then ten days back")
  local calls = M.dayCalls(-3, now, nil, true)
  eq(#calls, 1, "three days ago has its call"); eq(calls[1].title, "Made-up call three days ago", "by its saved title")
  eq(M.prepOf(hs.json.read(meet .. "/prep.json"), calls[1]).people[1].name, "Sam Sample (made up)", "with its people and briefs")
  eq(#M.dayCalls(-2, now, nil, true), 0, "a day with nothing prepped is empty")
  eq(#M.dayCalls(1, now, nil, true), 0, "a future call comes only from the calendar")
  eq(#M.dayCalls(-3, now), 0, "and nothing past shows without asking (the morning prep)")
  eq(M.startOf("2026-12-02T17:15:00-07:00"), M.startOf("2026-12-03T00:15:00Z"), "a time with an offset reads right")
end)

check("ticked questions are saved in order for the cheat sheet, and the card beside a call shows them", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  local ev = { id = "made-up@1", title = "Made-up call", start = "2030-01-01T10:00:00Z" }
  local p0 = M.savePrep(ev, { ideas = { opener = "Hi", questions = { "Claude one?", "Claude two?" } } })
  eq(p0.card.questions[1], "Claude one?", "without ticks, Claude's questions")
  local p = M.savePicks(ev, { { q = " Mine first? ", who = "Sam Sample", why = "Lets you place yourself as the bridge." }, { q = "Mine first?", who = "" }, { q = "", who = "x" },
                              { q = "Second?", who = "", own = true }, "junk" })
  eq(#p.picks, 2, "blank, repeated and broken ones dropped"); eq(p.picks[1].q, "Mine first?", "trimmed, in order")
  eq(p.picks[1].who, "Sam Sample", "who it's for"); eq(p.card.questions[1], "Mine first?", "the card shows her ticks")
  eq(#p.card.questions, 2, "only hers")
  eq(p.picks[1].why, "Lets you place yourself as the bridge.", "its note comes along")
  eq(p.picks[2].own, true, "one she typed is marked hers"); eq(p.picks[1].own, nil, "a ticked one isn't")
  local p2 = M.savePicks(ev, { { q = "Mine?", who = "" }, { q = "Their budget?", who = "Sam Sample may ask you", why = "About ten" } })
  eq(#p2.picks, 2, "a question they may ask is kept on the sheet")
  eq(#p2.card.questions, 1, "but the card beside the call only lists what she asks")
  local p3 = M.savePicks(ev, { { q = "Mine, reworded?", who = "", from = "Mine?" }, { q = "Their budget?", who = "Sam Sample may ask you", answer = "  About ten, made up " }, { q = "Blank answer?", who = "", answer = "   " } })
  eq(p3.picks[1].from, "Mine?", "an edited question remembers its first wording, so its tick box stays ticked")
  eq(p3.card.questions[1], "Mine, reworded?", "and the card shows the new wording")
  eq(p3.picks[2].answer, "  About ten, made up ", "her answer to what they may ask is kept"); eq(p3.picks[3].answer, nil, "a blank answer isn't")
end)

check("the search finds calls by name, title or company, each comma-separated term on its own", function()
  fresh({ choice = "on" })
  local now = os.time()
  local function iso(t) return os.date("!%Y-%m-%dT%H:%M:%SZ", t) end
  write(meet .. "/upcoming-calendar.json", hs.json.encode({ { id = "cal@" .. (now + 86400), series = "cal", title = "Made-up budget review",
    is_call = true, start = iso(now + 86400), start_ts = now + 86400, end_ts = now + 88200, people = { "Jo Example <jo@example.com>" } } }))
  write(meet .. "/prep.json", hs.json.encode({
    ["a@" .. (now - 3 * 86400)] = { title = "Made-up intro", start = iso(now - 3 * 86400), goal = "Talk about the pipeline",
      people = { { id = "p1", name = "Sam Sample", hint = "", look = { found = { headline = "Producer at Made Up Studio",
        career = { { org = "Another Made Up Studio", role = "Animator", years = "", work = "Made-up film" } } } } } } },
    ["b@" .. (now - 9 * 86400)] = { title = "Made-up coffee with Sam", start = iso(now - 9 * 86400) } }))
  local M = load("meetings.lua")
  local r = M.searchCalls("sam")
  eq(#r, 2, "both calls with Sam"); eq(r[1].title, "Made-up intro", "the nearer first")
  r = M.searchCalls("sam, another made up studio")
  eq(r[1].title, "Made-up intro", "matching both terms comes first"); eq(r[1].score, 2, "two terms matched")
  eq(#M.searchCalls("Jo Example"), 1, "an invited guest on the calendar"); eq(#M.searchCalls("pipeline"), 1, "your goal")
  eq(#M.searchCalls("budget"), 1, "a title"); eq(#M.searchCalls("x"), 0, "one letter finds nothing"); eq(#M.searchCalls("%."), 0, "no pattern tricks")
  eq(M.findCall(r[1].key).title, "Made-up intro", "a result opens its call"); eq(M.findCall("cal@" .. (now + 86400)).title, "Made-up budget review", "and a calendar one")
end)

check("holds: prep done on a hold is offered to the real call, and one click brings it across", function()
  fresh({ choice = "on" })
  local M = load("meetings.lua")
  local now = os.time()
  local function ev(id, title, h)
    return { id = id, title = title, is_call = true, start = os.date("!%Y-%m-%dT%H:%M:%SZ", now + h * 3600),
             start_ts = now + h * 3600, end_ts = now + h * 3600 + 3600, people = {} }
  end
  local hold, real, other = ev("h", "Hold: sample follow-up (made up)", 48), ev("r", "Sample follow-up with Sam (made up)", 50),
    ev("o", "Sample lunch (made up)", 30)
  M.events = { hold, real, other }
  eq(M.isHold(hold.title), true, "a hold"); eq(M.isHold("Household chores (made up)"), false, "not inside another word")
  eq(M.likelyCall(hold), true, "a hold is ticked as a call")
  M.savePrep(hold, { goal = "Made-up goal from the hold", notes = "made-up notes" })
  M.savePeople(hold, { { id = "p1", name = "Sam Sample (made up)" } })
  M.savePrep(other, { goal = "made-up lunch goal" })
  local h = M.heldPrep(real)
  eq(#h, 1, "the hold is offered, not another call's prep"); eq(h[1].key, "h", "by its key")
  eq(#M.heldPrep(hold), 0, "a hold isn't offered holds")
  M.events = { real, other }
  eq(#M.heldPrep(real), 1, "after the hold is deleted from the calendar, its prep is still offered")
  M.savePrep(real, { notes = "real notes" })
  local p = M.movePrep("h", real)
  eq(p.goal, "Made-up goal from the hold", "goal brought"); eq(p.notes, "real notes\n\nmade-up notes", "both notes kept")
  eq(#p.people, 1, "people brought"); eq(p.from_hold, "Hold: sample follow-up (made up)", "it says where it came from")
  eq(hs.json.read(meet .. "/prep.json").h, nil, "the hold's entry is gone")
  eq(#M.heldPrep(real), 0, "and isn't offered again")
  eq(M.movePrep("o", real), nil, "only an offered hold can be moved")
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
  -- links are kept with the prep, and a long goal makes the call card taller
  local long = string.rep("a real goal with room to say it ", 20)
  M.savePrep(M.events[1], { goal = long, links = "https://example.com/agenda" })
  saved = hs.json.read(meet .. "/prep.json")
  eq(saved.a.links, "https://example.com/agenda", "links saved"); eq(saved.a.goal, long, "a long goal is kept whole")
  eq(saved.a.notes, "my notes", "notes untouched by saving links")
  local _, _, hShort = M.showCard(M.events[1], { goal = "Short goal" }, nil, true)
  local _, _, hLong = M.showCard(M.events[1], { goal = long }, nil, true)
  eq(hLong > hShort + 200, true, "the card grows for a long goal")
  -- the real window: it opens and is filled in once the page has loaded
  local scr = { frame = function() return { x = 0, y = 25, w = 1440, h = 875 } end,
                fullFrame = function() return { x = 0, y = 0, w = 1440, h = 900 } end }
  hs.screen.mainScreen = function() return scr end
  local navFn, ran, pinned, lastLevel = nil, {}, nil, nil
  hs.webview.new = function()
    return setmetatable({ navigationCallback = function(self, fn) navFn = fn; return self end,
                          evaluateJavaScript = function(self, code) ran[#ran + 1] = code; return self end,
                          level = function(self, l) if l then lastLevel = l end; return self end,
                          bringToFront = function(self) pinned = true; return self end },
      { __index = function() return function(self) return self end end })
  end
  M.prepOverlay()
  navFn("didFinishNavigation")
  eq(#ran, 1, "the page is filled in"); eq(ran[1]:sub(1, 6), "load([", "with today's calls")
  eq(pinned, nil, "never pinned above other apps (Cmd-Tab can put another app in front)")
  eq(lastLevel, hs.drawing.windowLevels.normal, "an ordinary window level")
  M.closeOverlay()
  local realTime = os.time
  os.time = function(t) if t then return realTime(t) end return base end      -- the page reads today from the clock
  local _, _, at = M.prepOverlay(nil, true)
  os.time = realTime
  eq(at, 1, "opens on the first ticked call, not the lunch before it")
  local list, _, _, shownDay = M.prepOverlay(M.events[5], true)
  eq(list[1].title, "Sample call tomorrow (made up)", "a call picked from the menu leads, ticked")
  eq(list[1].tick, true, "picked call ticked")
  -- 15 Dec 2026: a call for tomorrow opens on tomorrow, not at the top of today's list
  os.time = function(t) if t then return realTime(t) end return base end
  eq(M.dayOf(M.events[5]), 1, "tomorrow's call is on day 1")
  list, _, _, shownDay = M.prepOverlay(M.events[5], true)
  eq(shownDay, 1, "it opens on tomorrow"); eq(#list, 1, "with tomorrow's calls only")
  eq(#M.dayCalls(1), 1, "the arrow to tomorrow shows it"); eq(#M.dayCalls(2), 0, "and the day after is empty")
  eq(#M.dayCalls(0), 3, "today is unchanged"); eq(M.dayOf(M.events[4]) , 0, "an earlier call today is still today")
  os.time = realTime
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

check("another window of the same app counts as moving, after a second's look", function()
  local D = dictation()
  S.front = { pid = 100, name = "Notes", win = 2 }; S.keysWin = 2
  D.paste("x ", { pid = 100, name = "Notes", win = 1 })
  eq(#S.pasted, 0, "not at once")
  for _ = 1, 5 do S.runTimers() end                                     -- five looks, a second in all
  eq(#S.pasted, 0, "never"); eq(D.held(), "x ")
  assert(S.alerts[#S.alerts]:find("another Notes window"), S.alerts[#S.alerts])
  done()
end)

check("a pop-up in the same app doesn't hold your words when your text box is still in your window", function()
  local D = dictation()
  S.front = { pid = 100, name = "Chrome", win = 9 }; S.keysWin = 1      -- a suggestion list in front, typing still yours
  D.paste("hello ", { pid = 100, name = "Chrome", win = 1 })
  eq(#S.pasted, 1); eq(S.pasted[1].text, "hello "); eq(D.held(), nil)
  done()
end)

check("if your window comes back within a moment, the words go in, and a quick second dictation follows in order", function()
  local D = dictation()
  S.front = { pid = 100, name = "Chrome", win = 9 }; S.keysWin = nil     -- can't tell where typing goes
  D.paste("one ", { pid = 100, name = "Chrome", win = 1 })
  D.paste("two ", { pid = 100, name = "Chrome", win = 1 })
  eq(#S.pasted, 0, "waits")
  S.front = { pid = 100, name = "Chrome", win = 1 }
  for _ = 1, 3 do S.runTimers() end
  eq(#S.pasted, 1); eq(S.pasted[1].text, "one two "); eq(D.held(), nil)
  assert(read(install .. "/history.txt"):find("one two"))
  done()
end)

check("moving to another app while the words wait still holds them", function()
  local D = dictation()
  S.front = { pid = 100, name = "Chrome", win = 9 }
  D.paste("private ", { pid = 100, name = "Chrome", win = 1 })
  S.front = { pid = 200, name = "Slack", win = 7 }
  S.runTimers()
  eq(#S.pasted, 0); eq(D.held(), "private ")
  assert(S.alerts[#S.alerts]:find("Slack"))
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

check("a dictation that comes back as nonsense is asked again, and never typed if it's nonsense twice", function()
  local D = dictation()
  eq(D.garbled("A Sexual, \u{0B9A}, Dr. Someone, Bur,\u{C778}\u{AC00}, in the Please designers"), true, "other alphabets")
  eq(D.garbled("caf\u{E9} \u{201C}quoted\u{201D} \u{2014} it\u{2019}s fine\u{2026}"), false, "accents and curly quotes")
  eq(D.garbled("bad \xff\xfe bytes"), true, "not proper text")
  local clip = root .. "/tmp/dictation-1-4.wav"
  write(clip, string.rep("\0", 44) .. string.rep("a", 32000 * 8))
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  D.transcribe(clip)
  S.posts[1].fn(200, "A Sexual, \u{0B9A}, Dr. Someone, Bur,\u{C778}\u{AC00}")
  eq(#S.posts, 2, "asked again")
  eq(S.posts[2].body:find('name="prompt"\r\n\r\n\r\n', 1, true) ~= nil, true, "without the word list")
  S.posts[2].fn(200, "Let's make sure the analog hours look empty.")
  S.runTimers()
  eq(S.pasted[#S.pasted].text, "Let's make sure the analog hours look empty. ")

  local clip2 = root .. "/tmp/dictation-1-5.wav"
  write(clip2, string.rep("\0", 44) .. string.rep("a", 32000 * 8))
  D.targets[clip2] = { pid = 100, name = "Notes", win = 1 }
  local before = #S.pasted
  D.transcribe(clip2)
  S.posts[3].fn(200, "Mr. Oh, \u{C778}\u{AC00}")
  S.posts[4].fn(200, "\u{0B9A} u, of.")
  S.runTimers()
  eq(#S.posts, 4, "asked only once more"); eq(#S.pasted, before, "nothing typed")
  assert(S.alerts[#S.alerts]:find("nonsense"))
  eq(exists(clip2), false, "clip deleted")
  done()
end)

check("a clip that comes back looping is asked again with the whole clip, and repeats are kept once", function()
  local D = dictation()
  local clip = root .. "/tmp/dictation-1-3.wav"
  write(clip, string.rep("\0", 44) .. string.rep("a", 32000 * 10))           -- ten seconds
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  D.transcribe(clip)
  assert(S.posts[1].body:find('name="audio_ctx"\r\n\r\n1500', 1, true), "every clip gets the full window")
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

check("the speech server's notes are read as they come, so it never stalls on a full pipe", function()
  local D = dictation()
  local srv
  for _, t in ipairs(S.tasks) do if t.path:find("whisper%-server") then srv = t end end
  assert(srv, "the speech server was started")
  assert(type(srv.stream) == "function", "something reads what the server writes")
  for i = 1, 200 do                                                  -- far more than a 64 KB pipe holds
    eq(srv.stream(srv, "", string.rep("x", 400) .. " clip " .. i .. "\n"), true, "keeps reading")
  end
  eq(#D.serverNotes, 40, "only the last 40 lines are kept")
  assert(D.serverNotes[40]:find("clip 200"), "the newest line is last")
  done()
end)

-- 11 Dec 2026 review: recovered words go back only where you were, once, and are never lost.
local function frozen(D, name)                                       -- a clip that got no answer, kept to try by itself
  local clip = root .. "/tmp/" .. name .. ".wav"
  write(clip, string.rep("\0", 44) .. "audio")
  D.targets[clip] = { pid = 100, name = "Notes", win = 1 }
  S.now = 1000
  D.transcribe(clip)
  S.now = 1060
  S.posts[#S.posts].fn(-1, "")
end
local function due(secs)                                             -- fire only the timers set for this many seconds
  local waiting = S.timers; S.timers = {}
  for _, t in ipairs(waiting) do if t.secs == secs and not t.stopped then t.fn() end end
end
local RETRY_WAV

check("recovered words aren't typed if you've moved app: clipboard, rescued/ and a notification instead", function()
  local D = dictation(); RETRY_WAV = root .. "/tmp/earshot-retry.wav"
  frozen(D, "dictation-9-1")
  S.front = { pid = 200, name = "Messages", win = 7 }
  due(12)
  S.posts[#S.posts].fn(200, "my private words")
  eq(D.held(), "My private words ", "ready for Control-Option-V")
  S.runTimers(); S.runTimers()
  eq(#S.pasted, 0, "nothing typed in Messages")
  eq(hs.pasteboard.getContents(), "My private words ", "on the clipboard")
  eq(#S.notes, 1, "a notification")
  assert(run("cat " .. sh(install) .. "/rescued/*.txt"):find("My private words"), "saved in rescued/")
  S.front = { pid = 100, name = "Notes", win = 1 }; S.now = nil
  done()
end)

check("recovered words aren't typed into a different text box, past secure typing, mid-typing, or after 3 minutes", function()
  for _, case in ipairs({ "box", "secure", "typing", "late" }) do
    local D = dictation()
    frozen(D, "dictation-9-2")
    if case == "box" then S.box = 2 elseif case == "secure" then S.secure = true; S.securePid = 999
    elseif case == "typing" then S.idle = 0.2 elseif case == "late" then S.now = 1060 + 181 end
    due(12)
    S.posts[#S.posts].fn(200, "words for here")
    S.runTimers(); S.runTimers()
    eq(#S.pasted, 0, case .. ": nothing typed")
    eq(hs.pasteboard.getContents(), "Words for here ", case .. ": on the clipboard")
    S.now = nil
    done()
  end
end)

check("a text box that can't be told counts as unsafe for recovered words", function()
  local D = dictation()
  S.box = nil
  frozen(D, "dictation-9-3")
  due(12)
  S.posts[#S.posts].fn(200, "words")
  S.runTimers(); S.runTimers()
  eq(#S.pasted, 0, "nothing typed"); eq(hs.pasteboard.getContents(), "Words ", "on the clipboard")
  S.now = nil
  done()
end)

check("recovered words are typed once, even with the menu's try and the automatic try both going", function()
  local D = dictation()
  frozen(D, "dictation-9-4")
  local retry = root .. "/tmp/earshot-retry.wav"
  D.targets[retry] = { pid = 100, name = "Notes", win = 1 }        -- Try my last dictation again, from the menu
  D.transcribe(retry)
  S.posts[#S.posts].fn(200, "said once")
  S.runTimers(); S.runTimers()
  local posts = #S.posts
  due(12)                                                            -- the automatic try comes due afterwards
  eq(#S.posts, posts, "the automatic try isn't sent: the recording is done with")
  local typed = 0
  for _, p in ipairs(S.pasted) do if p.text == "Said once " then typed = typed + 1 end end
  eq(typed, 1, "typed once")
  -- the same recovered answer arriving twice is typed once
  local r = { at = 1060, box = nil }
  local t = { pid = 100, name = "Notes", win = 1, recovery = r }
  D.paste("twice? ", t); D.paste("twice? ", t)
  local n = 0
  for _, p in ipairs(S.pasted) do if p.text == "twice? " then n = n + 1 end end
  eq(n <= 1, true, "never typed twice")
  S.now = nil
  done()
end)

check("automatic tries stop after two, the recording is kept and copied to rescued/, and a failed try never deletes it", function()
  local D = dictation()
  frozen(D, "dictation-9-5")
  local retry = root .. "/tmp/earshot-retry.wav"
  due(12); S.posts[#S.posts].fn(500, "error")                       -- try 1 fails at once
  eq(exists(retry), true, "a failed try keeps the recording")
  due(12); S.posts[#S.posts].fn(500, "error")                       -- try 2 fails
  eq(exists(retry), true, "still kept")
  local posts = #S.posts
  due(12); S.runTimers()
  eq(#S.posts, posts, "no third automatic try")
  eq(D.recovery(), nil, "recovery given up")
  assert(run("ls " .. sh(install) .. "/rescued/"):find("%.wav"), "copied to rescued/")
  eq(exists(retry), true, "and still there for the menu")
  S.now = nil
  done()
end)

check("a new failed dictation doesn't overwrite one still waiting: the older one goes to rescued/", function()
  local D = dictation()
  frozen(D, "dictation-9-7")
  frozen(D, "dictation-9-8")
  assert(run("ls " .. sh(install) .. "/rescued/"):find("%.wav"), "the first recording was saved")
  eq(exists(root .. "/tmp/earshot-retry.wav"), true, "the second is kept to try")
  S.now = nil
  done()
end)

check("if you're dictating when a try is due, it waits for you instead of being dropped", function()
  local D = dictation()
  frozen(D, "dictation-9-6")
  local realBusy = D.busy
  D.busy = function() return true end
  local posts = #S.posts
  due(12); eq(#S.posts, posts, "not sent while you're busy")
  D.busy = realBusy
  due(5); eq(#S.posts, posts + 1, "sent once you're free")
  S.posts[#S.posts].fn(200, "waited for you")
  S.runTimers(); S.runTimers()
  eq(S.pasted[#S.pasted].text, "Waited for you ", "typed where you were")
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
local SCRIPT = [[Hi, I'm Sam. For twenty years I produced animation at studios like NorthLight and Lantern.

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

check("cleaning a pasted script never cuts the script's own last words", function()
  local P = dictation().prompter
  local function last(script) local t = P.parse(script); return t[#t] and t[#t].t end
  eq(last("Thanks for watching.\n\nLike and subscribe"), "subscribe", "a sign-off")
  eq(last("If this helped, tell a friend.\nShare"), "Share", "one word on its own line, with no footer")
  eq(last("Which one would you pick?\nComments"), "Comments", "a word a footer uses, with no footer")
  eq(last("We read every one.\nReply"), "Reply", "reply")
  eq(last("And that's the top.\nTop"), "Top", "top")
  eq(last("Four likes is not a lot.\n4 likes, really?"), "really?", "a footer-like line with more words")
  eq(last("The end.\n\n\n"), "end.", "blank lines still go")
  eq(last("My closing line.\n\n12 Likes\n∙\n3 Restacks\nShare"), "line.", "a real footer still goes")
  done()
end)

check("the teleprompter finds your place: reading, mishearing, skipping, going back, not ad-libs", function()
  local P = dictation().prompter
  local tokens, words = P.parse(SCRIPT)
  local function at(pos, said)
    local p = P.follow(words, pos, P.heard(said))
    return p and (words[p] and tokens[words[p].tok].t or "END") or "nowhere"
  end
  eq(at(1, "Hi, I'm Sam. For 20 years"), "I", "the start, a number as digits")
  eq(at(9, "produced animation at studios like Northlight and"), "Lantern.", "reading on")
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
  S.posts[1].fn(200, " Hi, I'm Sam. For twenty years")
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
  S.posts[1].fn(200, " Hi, I'm Sam. For twenty years I produced animation")
  eq(P.where(), 1, "the late answer is ignored")
  S.posts[2].fn(200, " Hi, I'm Sam. For twenty years")
  eq(P.where(), 7, "the new answer moves you on")
  P.message({ close = true }); S.now = nil
  done()
end)

-- 11 Dec 2026 review: an answer that was asked before you did something is never used after it.
local function reading()
  local D = dictation()
  local P, ran = D.prompter, {}
  local scr = { name = function() return "Built-in Retina Display" end,
                frame = function() return { x = 0, y = 37, w = 1512, h = 945 } end,
                fullFrame = function() return { x = 0, y = 0, w = 1512, h = 982 } end }
  hs.screen.allScreens = function() return { scr } end
  hs.screen.mainScreen = function() return scr end
  hs.webview.new = function()
    return setmetatable({ evaluateJavaScript = function(self, code) ran[#ran + 1] = code; return self end },
      { __index = function() return function(self) return self end end })
  end
  P.open()
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  write(P.LIVE, string.rep("\0", 32000 * 2))
  P.message({ go = true, gen = 1 })
  return D, P, ran
end
local function follows(ran) local n = 0; for _, c in ipairs(ran) do if c:find("^follow%(") then n = n + 1 end end; return n end

check("a late teleprompter answer never undoes a jump, a pause, carrying on, or the end", function()
  local D, P, ran = reading()
  P.listenNow(); local asked = S.posts[#S.posts]
  P.message({ jump = 20, gen = 2 })                                  -- you clicked a word further on
  local at = P.where()
  asked.fn(200, " Hi, I'm Sam. For twenty years")
  eq(P.where(), at, "the jump stands"); eq(follows(ran), 0, "the page isn't told")
  P.listenNow(); asked = S.posts[#S.posts]
  P.message({ pause = true, gen = 3 }); P.message({ pause = false, gen = 4 })
  asked.fn(200, " Hi, I'm Sam")
  eq(P.where(), at, "an answer from before the pause is ignored after you carry on")
  P.listenNow(); asked = S.posts[#S.posts]
  P.message({ finished = true, gen = 5 })
  asked.fn(200, " Hi, I'm Sam")
  eq(P.where(), at, "an answer after the end is ignored"); eq(follows(ran), 0, "and the page isn't told")
  P.message({ close = true })
  done()
end)

check("a speech server restart forgets the teleprompter's answer without counting it as a failure", function()
  local D, P, ran = reading()
  P.listenNow(); local asked = S.posts[#S.posts]
  D.restartServer("a check")
  asked.fn(-1, "")                                                   -- the old server is gone
  P.listenNow(); P.listenNow(); P.listenNow()
  eq(P.busy(), true, "still listening, not given up")
  local fresh = S.posts[#S.posts]
  fresh.fn(200, " Hi, I'm Sam. For twenty years")
  eq(P.where(), 7, "the answer from the new server moves you on")
  assert(ran[#ran]:find(", 1%)$"), "the page is told which run the answer is for: " .. ran[#ran])
  P.message({ close = true })
  done()
end)

check("an answer from one teleprompter run never reaches the next, or a closed one", function()
  local D, P, ran = reading()
  P.listenNow(); local asked = S.posts[#S.posts]
  P.message({ stop = true })                                         -- Script: back to editing
  P.message({ start = true, script = SCRIPT, mode = "voice", height = 260 })
  write(P.LIVE, string.rep("\0", 32000 * 2))
  P.message({ go = true, gen = 2 })
  asked.fn(200, " Hi, I'm Sam. For twenty years")
  eq(P.where(), 1, "the new run starts at the top")
  P.listenNow(); asked = S.posts[#S.posts]
  P.message({ close = true })
  asked.fn(200, " Hi, I'm Sam")
  eq(P.where(), nil, "closed stays closed")
  done()
end)

check("the teleprompter page ignores a follow from an older run, and every action moves its counter on", function()
  local page = dictation().prompter.page("Hello there", "voice", 34, 40, 37)
  assert(page:find("function follow(t, w, sp, lg, g){ if(g !== gen) return;", 1, true), "follow checks the counter")
  for _, what in ipairs({ "post({jump: i, gen})", "post({pause: paused, gen})", "post({finished: true, gen})", "post({go: true, gen})" }) do
    assert(page:find(what, 1, true), what)
  end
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
