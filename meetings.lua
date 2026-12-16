-- Meeting recorder. Loaded after dictation.lua.
--
-- When a call app starts using the microphone, a small panel asks "Record this meeting?". Recording keeps
-- two tracks on one clock, both from meetcap: your microphone (me.wav) and what the Mac plays (them.wav), so the
-- transcript can say Me and Them. It stops when you click stop. After 10 minutes with nobody talking it counts down 2 more, with Keep recording.
-- meeting_finish.py then transcribes on this Mac and writes transcript.md. Notes come from Claude when you
-- ask (Recent meetings > Write notes with Claude copies a ready message). Audio is kept 30 days.

local HERE    = (debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$"))   -- the folder this file is in
local function readJSON(path)                -- a table, or nil when the file is missing or broken
  local ok, d = pcall(hs.json.read, path)
  return ok and type(d) == "table" and d or nil
end
local SETTINGS = readJSON(HERE .. "/settings.json") or {}
local MEET    = (SETTINGS.meetings_folder or "~/Earshot Meetings"):gsub("^~", os.getenv("HOME"))
local MEETCAP = HERE .. "/meetcap/meetcap"
local PYTHON  = HERE .. "/.venv/bin/python"       -- has numpy, for taking the speaker echo out of your mic
local QUIET_STOP = 600          -- seconds with nobody talking, on either side, before it offers to stop
local STOP_WARN  = 120          -- then it counts down this long, with a Keep recording button (long enough to walk back)
local MIC_ON     = 0.015        -- mic loudness that counts as you talking (the pitch timer's ME_ON)
local ASK_AFTER  = 6            -- seconds a call app holds the mic before you're asked

local M = {}
-- Opens a file, folder or Settings page. The path goes to `open` as an argument, never through a shell, so any name
-- (an apostrophe in a folder, say) is safe.
local function open(path) hs.task.new("/usr/bin/open", nil, { path }):start() end
M.open = open
local pitch = dofile(HERE .. "/pitch.lua")                          -- the live pitch timer
M.pitch = pitch
local _ = hs.json, hs.webview, hs.dialog, hs.notify, hs.pathwatcher   -- load these at startup, not mid-panel
local active                    -- the meeting being recorded: { folder, mic, sys, started, lastSound, open }
local prompted, micSince, panel = false, nil, nil

-- The privacy rule, the same as earshot_privacy.py (tests/ checks they agree). It fails closed: anything missing,
-- unreadable or unexpected keeps the call on the Mac.
-- Claude coaching, on or off for Earshot as a whole: asked once, saved outside the install folder.
local CHOICES = os.getenv("HOME") .. "/.config/earshot/choices.json"
local function cloudChoice()
  local c = readJSON(CHOICES)
  local v = c and c.cloud
  return (v == "on" or v == "off") and v or "unset"
end
-- A setting that can send something to Claude is on only when it is exactly true.
local function settingOn(key) return SETTINGS[key] == true end
-- What you chose for a recorded call: "local" (Keep this call on my Mac), "send", or "unknown" when its details
-- can't be read or no choice was saved.
local function privacy(folder)
  local meta = readJSON(folder .. "/meeting.json")
  if not meta or type(meta.local_only) ~= "boolean" then return "unknown" end
  return meta.local_only and "local" or "send"
end
-- Whether a call may go to Claude by itself, for a feature ("call_reviews" or "follow_ups").
local function maySend(folder, feature)
  return cloudChoice() == "on" and settingOn(feature) and privacy(folder) == "send"
end
-- Which sides were really recorded (capture.json, written with the transcript): "both", "me", "them" or "none".
-- "both" for a call from before that check.
local function sides(folder)
  local ok, got = pcall(hs.json.read, folder .. "/capture.json")
  if not ok or type(got) ~= "table" then return "both" end
  local function heard(w) return type(got[w]) == "table" and got[w].sound and (tonumber(got[w].seconds) or 0) >= 1 end
  if heard("me") and heard("them") then return "both" end
  return heard("me") and "me" or (heard("them") and "them" or "none")
end
M.privacy, M.sides, M.maySend, M.cloudChoice = privacy, sides, maySend, cloudChoice   -- for the checks
local ONE_SIDE = { me = "only your microphone was recorded", them = "only the other side was recorded",
  none = "nothing was recorded" }

-- Sending a call to Claude from the menu. A call that may go by itself just goes. Any other call is sent only after
-- you're told why it stayed and what goes, and say yes: that's --send, for this one time.
local function sendOK(folder, what, feature)
  if maySend(folder, feature) then return true, false end
  local p = privacy(folder)
  local why = p == "local" and "This call is marked Keep this call on my Mac."
    or p == "unknown" and "I couldn't find your privacy choice for this call."
    or cloudChoice() ~= "on" and "Claude coaching is off."
    or "This is off in settings.json."
  local answer = hs.dialog.blockAlert(why, "Send its transcript, your goal and notes, and the other people's names to "
    .. "Claude " .. what .. ", this once? It won't be used in later requests.", "Send this once", "Keep it on my Mac")
  return answer == "Send this once", true
end
M.sendOK = sendOK                                                    -- for the checks

-- Prep for one occurrence of an event. Occurrences of a repeating event are keyed id@start (from Meeting Prep), so
-- this week's weekly call has its own prep. Prep saved before that, under the bare id, is used only for the
-- occurrence it was made for (its saved start matches), so it's never lost and never spills onto next week.
local function prepOf(all, ev)
  if not ev or type(all) ~= "table" then return nil end
  if all[ev.id] then return all[ev.id] end
  local old = ev.series and ev.series ~= ev.id and all[ev.series]
  if old and old.start and old.start == ev.start then return old end
end
M.prepOf = prepOf                                                    -- for the checks

-- Which call app is open, for the transcript header. Browsers count too (Google Meet).
local APPS = { { "zoom.us", "Zoom" }, { "Microsoft Teams", "Teams" }, { "MSTeams", "Teams" }, { "Webex", "Webex" },
  { "FaceTime", "FaceTime" }, { "Slack", "Slack" }, { "Discord", "Discord" } }
local function callApp()
  for _, a in ipairs(APPS) do if hs.application.get(a[1]) then return a[2] end end
  return "Call"
end

------------------------------------------------------------------ the panels (web panels, so you can type)
-- the ask panel takes an optional goal for the call, and a self-rating panel opens when a call
-- ends. Both are small web panels at the top right. They never take focus from the call app: you click into
-- one to type. Whatever you type stays on this Mac (meeting.json, selfcheck.json).
local function closePanel()
  local p = panel
  panel = nil
  if p then pcall(function() p:delete() end) end                  -- already gone (closed with the red button) is fine
end

local CSS = [[
  * { box-sizing: border-box; } body { margin: 0; padding: 16px 18px; background: #FFFFFF; color: #17151A;
  font: 14px/1.4 -apple-system, sans-serif; } 
  h1 { font-size: 15px; margin: 0 0 10px; } .hint { color: #4A4550; font-size: 12.5px; margin: 0 0 8px; }
  input, textarea { width: 100%; font: 14px -apple-system, sans-serif; padding: 8px 10px; border: 1px solid #C9C4C7;
  border-radius: 8px; } textarea { height: 52px; resize: none; }
  .row { display: flex; gap: 8px; margin-top: 12px; } .row button { flex: 1; } button { font: 600 14px -apple-system, sans-serif; border-radius: 99px;
  padding: 7px 16px; cursor: pointer; border: 1px solid #2B1626; } .go { background: #2B1626; color: #FFFFFF; }
  .no { background: transparent; color: inherit; border-color: #8E878C; }
  .keep { display: block; margin-top: 10px; font-size: 13px; } .keep input { width: auto; margin: 0 6px 0 0; vertical-align: -2px; }
  .keep span { opacity: .7; }
  .q { margin: 10px 0 2px; font-weight: 700; } .q span { font-weight: 400; color: inherit; opacity: .75; }
  .scale { display: flex; gap: 4px; } .n { flex: 1; padding: 6px 0; border-radius: 8px; border: 1px solid #C9C4C7;
  background: #F6F5F4; color: #17151A; font-weight: 700; } .n.on { background: #2B1626 !important; color: #FFFFFF !important; border-color: #2B1626 !important; }
  @media (prefers-color-scheme: dark) { body { background: #1D1B1F; color: #F5F3F4; }
  input, textarea { background: #121113 !important; color: #F5F3F4 !important; border-color: #4A4550 !important; }
  .n { background: #2B282E !important; color: #F5F3F4 !important; border-color: #4A4550 !important; } .hint { color: #CFCACD !important; }
  body .go { background: #FFFFFF !important; color: #2B1626 !important; border-color: #FFFFFF !important; }
  body .n.on { background: #FFFFFF !important; color: #2B1626 !important; border-color: #FFFFFF !important; } }
]]

local function webPanel(w, h, html, onMessage, title)
  closePanel()
  local f = hs.screen.mainScreen():frame()
  local uc = hs.webview.usercontent.new("panel")
  uc:setCallback(function(msg) onMessage(msg.body) end)
  panel = hs.webview.new({ x = f.x + f.w - w - 18, y = f.y + 10, w = w, h = h }, { developerExtrasEnabled = false }, uc)
  panel:windowStyle({ "titled", "closable" }):windowTitle(title):allowTextEntry(true)
  local mine = panel
  panel:windowCallback(function(action) if action == "closing" and panel == mine then panel = nil end end)
  panel:level(hs.drawing.windowLevels.floating):html("<!doctype html><meta charset='utf-8'><style>" .. CSS .. "</style>" .. html)
  panel:show()
  M.panel = panel                                                   -- for checking a panel from the console
  return panel
end

local function send(js) return "window.webkit.messageHandlers.panel.postMessage(" .. js .. ")" end

-- Record this meeting? With an optional line: what does you want from the call?
-- What Claude gets after a call, for the "Keep this call on my Mac" line. Nil when nothing goes to Claude anyway.
local function cloudSteps()
  if cloudChoice() ~= "on" then return nil end
  local s = {}
  if settingOn("call_reviews") then s[#s + 1] = "review" end
  if settingOn("follow_ups") and hs.fs.attributes(HERE .. "/meeting_followups.py") then s[#s + 1] = "follow-ups" end
  return #s > 0 and table.concat(s, " or ") or nil
end

-- Claude coaching, or everything on this Mac? Asked once, before the first recording, and again from the menu.
-- Until you pick, every call stays on the Mac.
local function saveChoice(v)
  hs.fs.mkdir(os.getenv("HOME") .. "/.config"); hs.fs.mkdir(os.getenv("HOME") .. "/.config/earshot")
  local c = readJSON(CHOICES) or {}
  c.cloud, c.chosen = v, os.date("%Y-%m-%dT%H:%M:%S")
  if c.follow_ups_mode ~= "review" and c.follow_ups_mode ~= "auto" then
    -- A Mac that already has follow-ups in Reminders keeps adding them all; a new one asks first.
    local had = false
    local ok, iter, dir = pcall(hs.fs.dir, MEET)
    if ok and iter then
      for name in iter, dir do if hs.fs.attributes(MEET .. "/" .. name .. "/followups.json") then had = true end end
    end
    c.follow_ups_mode = had and "auto" or "review"
  end
  local f = io.open(CHOICES, "w")
  if f then f:write(hs.json.encode(c, true)); f:close() end
  hs.task.new("/bin/chmod", nil, { "600", CHOICES }):start()
end
M.saveChoice = saveChoice                                            -- for the checks
function M.chooseCloud(after)
  local now = cloudChoice()
  webPanel(440, 380, [[
    <h1>Claude coaching, or everything on this Mac?</h1>
    <p class="hint">Earshot records and transcribes on this Mac either way, and your audio never leaves it.</p>
    <p class="q">Keep everything on this Mac</p>
    <p class="hint">Dictation, recording, transcripts and your listening scorecard. Nothing&nbsp;goes to Claude.</p>
    <p class="q">Use Claude coaching</p>
    <p class="hint">After each call, its transcript, your goal and prep notes, the scorecard numbers and the other
      people's names from your calendar go to Claude, on your own Claude plan, for the call review and your follow-ups.
      Past&nbsp;reviews feed the patterns across calls and Get ideas. You&nbsp;can still keep any one call on your Mac.</p>
    <div class="row"><button class="]] .. (now == "on" and "no" or "go") .. [[" onclick="]] .. send("{cloud:'off'}") .. [[">Keep it on my Mac</button>
      <button class="]] .. (now == "on" and "go" or "no") .. [[" onclick="]] .. send("{cloud:'on'}") .. [[">Use Claude coaching</button></div>
    <p class="hint">Change it any time: Claude coaching, in this menu.</p>]],
    function(b)
      closePanel()
      if b.cloud == "on" or b.cloud == "off" then
        saveChoice(b.cloud)
        hs.alert.show(b.cloud == "on" and "Claude coaching is on." or "Everything stays on this Mac.", 3)
      end
      if after then after() end
    end, "Claude coaching")
end

local function ask(onRecord, asked, webinar)
  if cloudChoice() == "unset" and not M.choiceAsked then         -- once per session at most, never in the way twice
    M.choiceAsked = true
    return M.chooseCloud(function() ask(onRecord, asked, webinar) end)
  end
  local ev = M.eventNow and M.eventNow()
  local cloud = cloudSteps()
  local pre = ev and hs.fs.attributes(MEET .. "/prep.json") and prepOf(hs.json.read(MEET .. "/prep.json") or {}, ev) or {}
  local preGoal = (pre.goal or ""):gsub("&", "&amp;"):gsub('"', "&quot;"):gsub("<", "&lt;")
  M.pendingEvent = ev
  webPanel(360, cloud and 340 or 284, [[
    <h1>]] .. (asked and "A call started. Record this meeting?" or "Record a meeting and get a scorecard") .. [[</h1>
    <p class="hint">]] .. (preGoal ~= "" and "From your prep. Change it if you need to; the review judges the call against it."
      or "Optional: what do you want from this call? The review will judge it against this.") .. [[</p>
    <input id="g" placeholder="e.g. get Sam's take on our pricing" maxlength="2000" value="]] .. preGoal .. [["
      onkeydown="if(event.key==='Enter'){]] .. send("{go:true,goal:g.value,local:!!(window.k&&k.checked),nostop:w.checked}") .. [[}">]] .. (cloud and ([[
    <label class="keep"><input type="checkbox" id="k"> Keep this call on my Mac. <span>Nothing goes to Claude, so no ]] .. cloud .. [[.</span></label>]]) or "") .. [[
    <label class="keep"><input type="checkbox" id="w"]] .. (webinar and " checked" or "") .. [[> A webinar I'm watching. <span>Left out of my average, and won't stop on its own.</span></label>
    <p class="hint" style="margin-top:16px">Records your microphone and everything your Mac plays, not just the call. Let the others know you're recording.</p>
    <div class="row"><button class="go" onclick="]] .. send("{go:true,goal:g.value,local:!!(window.k&&k.checked),nostop:w.checked}") .. [[">Record</button>
      <button class="no" onclick="]] .. send("{go:false}") .. [[">]] .. (asked and "Not now" or "Cancel") .. [[</button></div>]],
    function(b)
      closePanel()
      if b.go then onRecord(((b.goal or ""):gsub("^%s+", ""):gsub("%s+$", "")), b["local"] == true, b.nostop == true) end
    end, "Record this meeting?")
  if asked then hs.timer.doAfter(90, function() if not active then closePanel() end end) end
end

-- Follow-ups waiting for you (review mode): each with the words from the call it came from. Ticked ones go to
-- Reminders. One that couldn't be found in the transcript starts unticked, marked so you can check it.
local function waitingFollowUps(folder)
  local fu = readJSON(folder .. "/followups.json")
  local out = {}
  for _, x in ipairs(fu and type(fu.items) == "table" and fu.items or {}) do
    if type(x) == "table" and x.id and not x.in_reminders and not x.declined and x.chosen == nil then out[#out + 1] = x end
  end
  return out
end
M.waitingFollowUps = waitingFollowUps
local function esc(s) return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")) end
local function dueLabel(d)                                         -- "2026-01-16" -> "Fri 16 Jan"
  local y, m, day = tostring(d or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
  if not y then return nil end
  return (os.date("%a %d %b", os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(day), hour = 12 })):gsub(" 0", " "))
end
function M.followUpsPanel(folder)
  local items = waitingFollowUps(folder)
  if #items == 0 then hs.alert.show("No follow-ups waiting for this call."); return end
  local rows = {}
  for _, x in ipairs(items) do
    local ok = x.found ~= false
    rows[#rows + 1] = '<label class="fu"><input type="checkbox" data-id="' .. esc(x.id) .. '"' .. (ok and " checked" or "") .. '> <b>'
      .. esc(x.title) .. "</b>" .. (dueLabel(x.due) and (" <span>· by " .. esc(dueLabel(x.due)) .. "</span>") or "")
      .. (x.quote and ('<span class="said">"' .. esc(x.quote) .. '" (' .. esc(x.time) .. ")</span>") or "")
      .. (ok and "" or '<span class="warn">Not found in the call. Check it before adding.</span>') .. "</label>"
  end
  webPanel(440, math.min(640, 160 + 78 * #items), [[
    <style>.fu{display:block;margin:10px 0;font-size:14px}.fu span{color:#6B6470}
      .fu input{display:inline;width:auto;margin:0 6px 0 0;vertical-align:-2px}.said{display:block;margin:3px 0 0 22px;font-style:italic}
      .warn{display:block;margin:3px 0 0 22px;color:#B3261E !important}</style>
    <h1>Your follow-ups from this call</h1>
    <p class="hint">Tick the ones to add to Reminders. Each shows the words from the call it came from.</p>]]
    .. table.concat(rows) .. [[
    <div class="row"><button class="go" onclick="]] .. send("{add:[].map.call(document.querySelectorAll('input[data-id]:checked'),function(b){return b.dataset.id})}") .. [[">Add to Reminders</button>
      <button class="no" onclick="]] .. send("{later:true}") .. [[">Not now</button></div>]],
    function(b)
      closePanel()
      if b.later or type(b.add) ~= "table" then return end
      hs.task.new(PYTHON, nil, { HERE .. "/meeting_followups.py", folder, "--approve", table.concat(b.add, ",") }):start()
      hs.alert.show(#b.add > 0 and "Adding to Reminders." or "None added.", 3)
    end, "Follow-ups")
end

-- How did you listen? The same three parts the review scores, before you see the review.
local function selfCheck(folder)
  local function scale(id)
    local out = {}
    for i = 1, 7 do out[#out + 1] = '<button class="n" data-p="' .. id .. '" data-v="' .. i .. '" onclick="pick(this)">' .. i .. "</button>" end
    return '<div class="scale">' .. table.concat(out) .. "</div>"
  end
  webPanel(400, 430, [[
    <h1>How did you listen?</h1>
    <p class="hint">20 seconds, before you see the review. 1 is not at all, 7 is fully. Your ratings sit next to the review's, so you can see the gap.</p>
    <p class="q">Sensing <span>· I caught what they said and meant</span></p>]] .. scale("sensing") .. [[
    <p class="q">Processing <span>· I remembered and connected it</span></p>]] .. scale("processing") .. [[
    <p class="q">Responding <span>· I showed them I understood</span></p>]] .. scale("responding") .. [[
    <p class="q">One thing I'd do differently <span>· optional</span></p><textarea id="t" maxlength="240"></textarea>
    <div class="row"><button class="go" onclick="save()">Save</button><button class="no" onclick="]] .. send("{skip:true}") .. [[">Skip</button></div>
    <script>
      var r = {};
      function pick(b) { r[b.dataset.p] = +b.dataset.v;
        document.querySelectorAll('[data-p="' + b.dataset.p + '"]').forEach(function (x) { x.classList.toggle('on', x === b); }); }
      function save() { r.note = document.getElementById('t').value; r.saved = true; ]] .. send("r") .. [[; }
    </script>]],
    function(b)
      closePanel()
      if b.skip or not (b.sensing or b.processing or b.responding) then return end
      local f = io.open(folder .. "/selfcheck.json", "w")
      if f then
        f:write(hs.json.encode({ sensing = b.sensing, processing = b.processing, responding = b.responding,
          note = b.note or "", at = os.time() }, true)); f:close()
      end
      -- If the review is already there, remake its page so your ratings show beside the review's.
      if hs.fs.attributes(folder .. "/review.json") then
        hs.task.new(PYTHON, nil, { HERE .. "/meeting_review.py", folder, "--page" }):start()
      end
      hs.alert.show("Saved. Your ratings will sit next to the review's.", 3)
    end, "How did you listen?")
  hs.timer.doAfter(900, function() if panel then closePanel() end end)
end


------------------------------------------------------------------ prep: goals for calls before they happen
-- you want to set a call's goal when it's booked, not in the scramble before it starts.
-- Meeting Prep.app (calcheck/, the only thing here with calendar access) lists your next 14 days of events into
-- Meetings/upcoming-calendar.json every 10 minutes. Prep you write goes in Meetings/prep.json, keyed by the
-- calendar event. When a call starts, the Record panel is filled in from it, and the review reads it.
local PREP_APP = HERE .. "/calcheck/Meeting Prep.app"
local CAL_FILE = MEET .. "/upcoming-calendar.json"
local PREP_FILE = MEET .. "/prep.json"
M.events, M.seen = {}, nil

local function readPrep() return hs.fs.attributes(PREP_FILE) and hs.json.read(PREP_FILE) or {} end
local function writePrep(t) hs.json.write(t, PREP_FILE, true, true) end

local function evTime(ev, which)                                    -- an event's start or end, as epoch seconds
  return ev[(which or "start") .. "_ts"]
end

local function when(ev)
  local t = evTime(ev)
  return t and (os.date("%a %d %b, %I:%M %p", t):gsub(" 0", " ")) or ev.start
end

-- The prep panel: what the call is about, what you want from it, and anything to remember.
-- "Get ideas" asks Claude (meeting_ideas.py) for things to touch on, questions to ask and your own habit to
-- watch, from what you typed, your learnings and any past call with the same people. The ideas show in the
-- panel; "Add" puts one in your notes. A call that isn't on the calendar has ev.adhoc and a title box.
local IDEAS_JS = [[
<script>
function el(t, c, x) { var e = document.createElement(t); if (c) e.className = c; if (x) e.textContent = x; return e; }
function addNote(txt) { var n = document.getElementById('n'); n.value = (n.value.trim() ? n.value.trim() + '\n' : '') + '- ' + txt; }
function line(box, txt, sub) {
  var r = el('div', 'idea'); var t = el('div', 'it'); t.appendChild(el('div', '', txt));
  if (sub) t.appendChild(el('div', 'sub', sub));
  var b = el('button', 'add', 'Add'); b.onclick = function () { addNote(txt); b.textContent = 'Added'; b.disabled = true; };
  r.appendChild(t); r.appendChild(b); box.appendChild(r);
}
function showIdeas(d) {
  var box = document.getElementById('ideas'); box.innerHTML = ''; document.getElementById('gi').disabled = false;
  document.getElementById('gi').textContent = 'Get new ideas';
  if (d.error) { box.appendChild(el('p', 'hint', d.error)); return; }
  if (d.from_before) { box.appendChild(el('p', 'q', 'From last time')); line(box, d.from_before); }
  box.appendChild(el('p', 'q', 'Open with')); line(box, d.opener);
  box.appendChild(el('p', 'q', 'Things to touch on'));
  (d.touch_on || []).forEach(function (x) { line(box, x.point, x.why); });
  box.appendChild(el('p', 'q', 'Questions to ask'));
  (d.questions || []).forEach(function (x, n) { line(box, x, (d.question_notes || [])[n]); });
  box.appendChild(el('p', 'q', 'Watch for')); line(box, d.watch_for);
  window.scrollTo(0, document.body.scrollHeight);
}
function thinking() {
  var b = document.getElementById('gi'); b.disabled = true; b.textContent = 'Thinking… about 15 seconds';
}
</script>
<style>
  body { overflow-y: auto; } textarea#a { height: 60px; }
  .idea { display: flex; gap: 10px; align-items: flex-start; padding: 7px 0; border-bottom: 1px solid rgba(128,128,128,.25); }
  .it { flex: 1; } .sub { font-size: 13px; opacity: .75; margin-top: 2px; }
  button.add { padding: 3px 12px; font-size: 13px; background: transparent; color: inherit; border-color: #8E878C; }
  button:disabled { opacity: .6; cursor: default; }
</style>]]

function M.prepFor(ev)
  if ev and not ev.adhoc and M.prepOverlay then return M.prepOverlay(ev) end   -- a calendar call: the overlay
  local all = readPrep()
  local p = prepOf(all, ev) or {}
  local function esc(x) return (x or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub('"', "&quot;") end
  local who = (#(ev.people or {}) > 0) and (" with " .. table.concat(ev.people, ", ")) or ""
  local head = ev.adhoc
    and ([[<h1>Prep a call</h1><p class="q">Who or what is the call?</p>
       <input id="t" maxlength="120" value="]] .. esc(p.title or "") .. [[" placeholder="e.g. Sam, about the pilot">]])
    or ([[<h1>]] .. esc(ev.title) .. [[</h1><p class="hint">]] .. esc(when(ev) .. who) .. [[</p>]])
  local fields = "{goal:g.value,notes:n.value,about:a.value,links:l.value" .. (ev.adhoc and ",title:t.value" or "") .. "}"
  local pnl                                                         -- named first, so the callback below can see it
  local ideas                                                       -- the last ideas shown, saved with your prep for the card
  pnl = webPanel(460, 640, IDEAS_JS .. head .. [[
    <p class="q">What's the call about?</p>
    <textarea id="a" maxlength="4000" placeholder="e.g. catching up with Sam about running a pilot with their team">]] .. esc(p.about) .. [[</textarea>
    <p class="q">What do you want from this call?</p>
    <textarea id="g" maxlength="2000" placeholder="e.g. find out what their team needs and whether there's paid work">]] .. esc(p.goal) .. [[</textarea>
    <p class="q">Prep notes <span>· questions to ask, things to mention</span></p>
    <textarea id="n" style="height:96px" maxlength="8000">]] .. esc(p.notes) .. [[</textarea>
    <p class="q">Links <span>· the meeting, their site, a doc. One per line</span></p>
    <textarea id="l" style="height:56px" maxlength="4000" placeholder="https://">]] .. esc(p.links) .. [[</textarea>
    <div class="row"><button class="go" onclick="]] .. send("Object.assign({save:true}," .. fields .. ")") .. [[">Save</button>
      <button class="no" id="gi" onclick="thinking();]] .. send("Object.assign({ideas:true}," .. fields .. ")") .. [[">Get ideas</button>
      <button class="no" onclick="]] .. send("{save:false}") .. [[">Close</button></div>
    <div id="ideas"></div>]],
    function(b)
      if b.ideas then
        local extra = {}
        if cloudChoice() ~= "on" then                                 -- coaching off: this one request only if you say so
          local answer = hs.dialog.blockAlert("Claude coaching is off.", "Get ideas sends what you typed about this call, "
            .. "and the names on its invite, to Claude. Send it this once?", "Send this once", "Cancel")
          if answer ~= "Send this once" then
            pnl:evaluateJavaScript("showIdeas(" .. hs.json.encode({ error = "Nothing was sent." }) .. ")")
            return
          end
          extra = { "--send" }
        end
        local call = { title = ev.adhoc and b.title or ev.title, when = ev.adhoc and "" or when(ev), people = ev.people or {},
                       about = b.about or "", goal = b.goal or "", notes = b.notes or "" }
        local file = os.getenv("TMPDIR") .. "call-ideas.json"         -- the call's details, read by meeting_ideas.py
        hs.json.write(call, file, false, true)
        M.ideasTask = hs.task.new(PYTHON, function(_, out)            -- kept on M so it isn't thrown away mid-run
          M.ideasTask = nil
          os.remove(file)
          local ok, d = pcall(hs.json.decode, out or "")
          if not ok or type(d) ~= "table" then d = { error = "Couldn't get ideas this time. Try again in a minute." } end
          if not d.error then ideas = d end
          if panel == pnl then pnl:evaluateJavaScript("showIdeas(" .. hs.json.encode(d) .. ")") end
        end, { HERE .. "/meeting_ideas.py", file, table.unpack(extra) })
        M.ideasTask:start()
        return
      end
      closePanel()
      if not b.save then return end
      local fresh = readPrep()
      local title = ev.adhoc and ((b.title or "") ~= "" and b.title or "A call") or ev.title
      local cardIdeas = ideas and { opener = ideas.opener, questions = ideas.questions, watch_for = ideas.watch_for }
        or (prepOf(fresh, ev) or {}).card                                -- no new ideas this time: keep the last ones
      local keep = prepOf(fresh, ev) or {}                             -- the rest of the entry (people, ideas) stays
      for k, v in pairs({ goal = b.goal or "", notes = b.notes or "", about = b.about or "", links = b.links or "", title = title,
                          start = ev.start, saved = os.time(), card = cardIdeas }) do keep[k] = v end
      fresh[ev.id] = keep
      writePrep(fresh)
      hs.alert.show("Prep saved for " .. title, 2)
    end, "Prep for this call")
end

-- Calls coming up, for the menu and for matching a call when recording starts.
-- If the calendar check hasn't finished yet, fall back to the last saved calendar file, so calls still show.
local function upcoming()
  if #M.events == 0 and hs.fs.attributes(CAL_FILE) then
    local saved = hs.json.read(CAL_FILE)
    if type(saved) == "table" and not saved.error then M.events = saved end
  end
  local out, now, seen = {}, os.time(), {}
  for _, ev in ipairs(M.events) do
    local t = evTime(ev)
    local link = (ev.video or ""):gsub("[%)%s]+$", "")
    local name = (ev.title or ""):gsub("%s+$", "")
    -- the same call on two calendars shows once: same start, and the same title or the same video link
    local key = tostring(t) .. "|" .. name
    if link ~= "" and seen[tostring(t) .. "|" .. link] then key = tostring(t) .. "|" .. link end
    if ev.is_call and t and t > now - 3600 and not seen[key] then
      seen[tostring(t) .. "|" .. name] = true
      if link ~= "" then seen[tostring(t) .. "|" .. link] = true end
      out[#out + 1] = ev
    end
  end
  table.sort(out, function(a, b) return evTime(a) < evTime(b) end)
  return out
end

-- The calendar event happening now (started up to 15 minutes ago or starting in the next 10), if any.
function M.eventNow()
  local now = os.time()
  for _, ev in ipairs(M.events) do
    local a, b = evTime(ev), evTime(ev, "end")
    if a and b and now >= a - 600 and now <= b then return ev end
  end
end

local function nudge(ev)
  local n = hs.notify.new(function() M.prepFor(ev) end, {
    title = "New call booked", subTitle = ev.title, informativeText = when(ev) .. ". Click to add your goal and prep notes.",
    withdrawAfter = 0 })
  local img = hs.image.imageFromPath(HERE .. "/icons/idle.png")
  if img then n:contentImage(img) end
  n:send(); table.insert(M.notes, n)
end

-- Refresh from the calendar. New calls (not seen before) get a nudge; the first run only takes note of them.
function M.refreshCalendar()
  if not hs.fs.attributes(PREP_APP) then return end
  hs.task.new("/usr/bin/open", function()
    local data = hs.json.read(CAL_FILE)
    if type(data) ~= "table" or data.error then return end
    M.events = data
    local state = hs.json.read(MEET .. "/upcoming-seen.json") or {}
    -- First run, or the first since ids became id@start: note what's there without a nudge for each.
    local first = true
    for k in pairs(state) do if tostring(k):find("@", 1, true) then first = false; break end end
    local fresh = {}
    for _, ev in ipairs(upcoming()) do
      if not state[ev.id] then
        state[ev.id] = ev.start
        if not first and not prepOf(readPrep(), ev) then fresh[#fresh + 1] = ev end
      end
    end
    -- One booking gets its own nudge; a crowd (say, a calendar just connected) gets one summary instead.
    if #fresh > 0 and #fresh <= 3 then
      for _, ev in ipairs(fresh) do nudge(ev) end
    elseif #fresh > 3 then
      local n = hs.notify.new(nil, { title = #fresh .. " upcoming calls found",
        informativeText = "Face menu > Upcoming calls: prep, to add a goal to any of them.", withdrawAfter = 0 })
      n:send(); table.insert(M.notes, n)
    end
    hs.json.write(state, MEET .. "/upcoming-seen.json", true, true)
    -- An hour before a call with prep, a reminder of what you want from it.
    local now = os.time()
    for _, ev in ipairs(upcoming()) do
      local t, p = evTime(ev), prepOf(readPrep(), ev)
      M.reminded = M.reminded or {}
      if t and p and (p.goal or "") ~= "" and t - now > 0 and t - now <= 3600 and not M.reminded[ev.id] then
        M.reminded[ev.id] = true
        local n = hs.notify.new(function() M.prepFor(ev) end, { title = "Coming up: " .. ev.title,
          subTitle = when(ev), informativeText = "Your goal: " .. p.goal, withdrawAfter = 0 })
        n:send(); table.insert(M.notes, n)
      end
    end
  end, { "-W", "-g", PREP_APP, "--args", CAL_FILE, "14" }):start()
end
M.calTimer = hs.timer.doEvery(600, M.refreshCalendar)
hs.timer.doAfter(20, M.refreshCalendar)

local function upcomingMenu()
  local items, prep = { { title = "Prep today's calls", fn = function() M.prepOverlay() end }, { title = "-" } }, readPrep()
  for i, ev in ipairs(upcoming()) do
    if i > 12 then break end
    local p = prepOf(prep, ev)
    local mark = (p and (p.goal or "") ~= "") and "✓ " or "    "
    local tag = ev.invited and "  (video)" or ""                    -- a link or guests on the invite
    items[#items + 1] = { title = mark .. when(ev) .. " · " .. ev.title .. tag, fn = function() M.prepFor(ev) end }
  end
  if #items == 0 then
    items = { { title = hs.fs.attributes(CAL_FILE) and "No calls in the next two weeks" or "Calendar not read yet", disabled = true } }
  end
  table.insert(items, { title = "-" })
  table.insert(items, { title = "Prep a call that's not on my calendar…", fn = function() M.prepFor({ id = "adhoc-" .. os.time(), adhoc = true }) end })
  for id, p in pairs(prep) do                                       -- earlier preps for calls not on the calendar
    if id:match("^adhoc%-") and tonumber(id:sub(7)) and os.time() - tonumber(id:sub(7)) < 14 * 86400 then
      table.insert(items, { title = "    " .. (p.title or "A call") .. " (your prep)", fn = function() M.prepFor({ id = id, adhoc = true }) end })
    end
  end
  table.insert(items, { title = "-" })
  table.insert(items, { title = "✓ means you've set a goal. Click any call to prep it.", disabled = true })
  return items
end

------------------------------------------------------------------ the card beside a call
-- A slim card at the right edge of the screen while you record: your goal for the call, the habit you're working
-- on (the "Focus right now" line in Learnings.md), an opening line and up to five questions. Click a question once
-- you've asked it. The goal comes from your prep or the Record panel. The opener and questions come from "Get ideas"
-- in the prep panel, saved with your prep. With only a goal, the card shows just that. It sits under the menu bar,
-- clear of the pitch timer at the top centre, and closes when recording stops. Ticks last for the call; nothing is saved.
-- Turn it off with "call_card": false in settings.json.
local card
local function closeCard() local c = card; card = nil; if c then pcall(function() c:delete() end) end end
local function hx(v) return (tostring(v or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")) end
local function focusNow()
  local f = io.open(MEET .. "/Learnings.md"); if not f then return "" end
  local s = f:read("*a"); f:close()
  local sec = s:match("## Focus right now%s*\n(.-)\n## ") or ""
  return sec:match("%*%*(.-)%*%*") or ""
end
local CARD_CSS = [[
  * { box-sizing: border-box; } body { margin: 0; padding: 14px 16px 12px; background: #2C2633; color: #FBF4F1;
  font: 14px/1.4 Georgia, serif; -webkit-user-select: none; overflow-y: auto; }
  .k { font: 600 10.5px/1.3 Optima, -apple-system, sans-serif; letter-spacing: .14em; text-transform: uppercase; color: #F6D5C0; margin: 12px 0 4px; }
  .k:first-child { margin-top: 0; } .goal { font-size: 16px; line-height: 1.35; } .soft { opacity: .8; }
  ol { margin: 0; padding: 0; list-style: none; } li { padding: 6px 0 6px 24px; position: relative; cursor: pointer; border-top: 1px solid rgba(255,236,232,.14); }
  li::before { content: ""; position: absolute; left: 0; top: 9px; width: 12px; height: 12px; border: 1.5px solid #F6D5C0; }
  li.done { opacity: .45; text-decoration: line-through; } li.done::before { background: #F6D5C0; }
  button { margin-top: 12px; font: 600 10.5px Optima, -apple-system, sans-serif; letter-spacing: .14em; text-transform: uppercase; color: #F6D5C0;
  background: transparent; border: 1px solid rgba(255,236,232,.35); border-radius: 0; padding: 6px 12px; cursor: pointer; }
]]
-- pre: this call's prep ({ goal, card = { opener, questions, watch_for } }). goal: what you typed in the Record panel.
function M.showCard(ev, pre, goal, dry)                               -- dry: return the page, open nothing (for checks)
  if not dry then closeCard() end
  pre = pre or {}
  local c = type(pre.card) == "table" and pre.card or {}
  goal = (goal and goal ~= "") and goal or (pre.goal or "")
  local qs = type(c.questions) == "table" and c.questions or {}
  local opener = c.opener or ""
  if goal == "" and #qs == 0 and opener == "" then return end
  local focus = focusNow()
  if focus == "" then focus = c.watch_for or "" end                 -- no reviewed calls yet: the habit from "Get ideas"
  local html = {}
  if goal ~= "" then html[#html + 1] = '<div class="k">Your goal</div><div class="goal">' .. hx(goal) .. '</div>' end
  if focus ~= "" then html[#html + 1] = '<div class="k">Your focus</div><div class="soft">' .. hx(focus) .. '</div>' end
  if opener ~= "" then html[#html + 1] = '<div class="k">Open with</div><div>' .. hx(opener) .. '</div>' end
  if #qs > 0 then
    local li = {}
    for i, q in ipairs(qs) do if i <= 5 then li[#li + 1] = '<li onclick="this.classList.toggle(\'done\')">' .. hx(q) .. '</li>' end end
    html[#html + 1] = '<div class="k">Questions</div><ol>' .. table.concat(li) .. '</ol>'
  end
  html[#html + 1] = '<button onclick="window.webkit.messageHandlers.card.postMessage({hide:true})">Hide</button>'
  local nq = math.min(#qs, 5)
  local goalH = goal ~= "" and (34 + 22 * math.ceil(#goal / 34)) or 0             -- about 34 characters to a line
  local w, h = 340, math.min(640, 96 + 44 * nq + goalH + (focus ~= "" and 70 or 0) + (opener ~= "" and 54 or 0))
  local page = "<!doctype html><meta charset='utf-8'><style>" .. CARD_CSS .. "</style>" .. table.concat(html)
  if dry then return page, w, h end
  local f = hs.screen.mainScreen():frame()
  local uc = hs.webview.usercontent.new("card")
  uc:setCallback(function(msg) if type(msg.body) == "table" and msg.body.hide then closeCard() end end)
  card = hs.webview.new({ x = f.x + f.w - w - 18, y = f.y + 10, w = w, h = h }, { developerExtrasEnabled = false }, uc)
  local mine = card
  card:windowStyle({ "titled", "closable", "resizable" }):windowTitle(ev and ev.title or "This call")
  card:windowCallback(function(action) if action == "closing" and card == mine then card = nil end end)
  card:level(hs.drawing.windowLevels.floating):html(page)
  card:show()
  M.card = card
end
M.closeCard = function() closeCard() end

------------------------------------------------------------------ recording
local function setIcon(on)
  local D = dictation
  if D and D.menu then D.menu:setIcon(on and M.recIcon or D.faceIdle, false) end
end

local finish, quietPanel, makeTranscript

-- Leave a call out of your average and trends, or count it again (leave-out.json in its folder). Its review stays.
-- rebuild: remake its review page, then All my calls and Learnings.md (and what keeps coming up, if that set changed).
function M.leaveOut(folder, out, why, rebuild)
  if out then
    local f = io.open(folder .. "/leave-out.json", "w")
    if f then f:write(hs.json.encode({ why = why or "you chose", at = os.time() })); f:close() end
  else
    os.remove(folder .. "/leave-out.json")
  end
  if not rebuild then return end
  hs.alert.show(out and "Left out of your average. Updating All my calls…" or "Counted in your average again. Updating All my calls…", 3)
  hs.task.new(PYTHON, function()
    hs.task.new(PYTHON, function()
      hs.alert.show("All my calls is up to date.", 3)
    end, { HERE .. "/meeting_history.py" }):start()
  end, { HERE .. "/meeting_review.py", folder, "--page" }):start()
end

-- The "Don't grade this one" and "Grade it again" links on All my calls:
-- hammerspoon://earshot-grade?call=<call folder name>&count=0 (leave it out) or 1 (grade it again).
-- Only a reviewed call's own folder, by name, is ever touched.
function M.gradeLink(params)
  local name = type(params) == "table" and params.call or ""
  if not name:match("^%d%d%d%d%-%d%d%-%d%d %d%d%d%d") or name:find("/", 1, true) or name:find("..", 1, true) then return false end
  local folder = MEET .. "/" .. name
  if not hs.fs.attributes(folder .. "/review.json") then return false end
  M.leaveOut(folder, params.count ~= "1", "you chose", true)
  return true
end
hs.urlevent.bind("earshot-grade", function(_, params) M.gradeLink(params) end)

function M.start(goal, localOnly, noStop)
  if active then return end
  closePanel()
  goal = type(goal) == "string" and goal or ""
  local app = callApp()
  -- Every recording gets its own folder: a second call in the same minute gets " 2" on the end, never the first one's.
  local base = MEET .. "/" .. os.date("%Y-%m-%d %H%M ") .. app
  local folder, n = base, 1
  while hs.fs.attributes(folder) do n = n + 1; folder = base .. " " .. n end
  hs.fs.mkdir(MEET); hs.fs.mkdir(folder)
  if not hs.fs.attributes(folder, "mode") then
    hs.alert.show("Couldn't make a folder for this call in " .. MEET .. ", so nothing is being recorded.", 8)
    return
  end
  local meta = io.open(folder .. "/meeting.json", "w")
  local ev = M.pendingEvent or (M.eventNow and M.eventNow())
  M.pendingEvent = nil
  local pre = ev and hs.fs.attributes(MEET .. "/prep.json") and prepOf(hs.json.read(MEET .. "/prep.json") or {}, ev) or {}
  if meta then meta:write(hs.json.encode({ started = os.time(), app = app, goal = goal, notes = pre.notes or "",
    event = ev and ev.title or "", people = ev and ev.people or {},
    -- the time the call was booked for: the review judges what got covered against it (meeting_review.time_budget)
    booked_start = ev and evTime(ev) or nil, booked_end = ev and evTime(ev, "end") or nil,
    local_only = localOnly == true or cloudChoice() ~= "on" })); meta:close() end   -- coaching off: kept on the Mac
  active = { folder = folder, started = os.time(), lastSound = os.time(), noStop = noStop == true }
  -- a webinar you only watch still gets its review, but stays out of your average (meeting_review.left_out)
  if noStop == true then M.leaveOut(folder, true, "webinar") end
  local function exited() finish() end
  -- meetcap records both tracks on one clock.
  -- meetcap's exit code says why it ended (see the Exit list in meetcap.swift): 0 a normal stop, 10 permission
  -- denied, 11 no display, 12 couldn't start, 20 macOS ended the capture partway. Only a real permission problem
  -- sends you to System Settings. Whatever was recorded is always turned into a transcript.
  active.sys = hs.task.new(MEETCAP, function(code, _, err)
      if code ~= 0 and code ~= 15 and active and not active.stopping then
        err = err or ""
        if code == 10 or err:find("permission denied", 1, true) then
          hs.alert.show("To hear the other side, allow Hammerspoon under Screen & System Audio Recording, then record again.", 8)
          open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        elseif code == 20 then
          local at = os.date("%I:%M %p"):gsub("^0", "")
          hs.notify.new(nil, { title = "Recording ended at " .. at,
            informativeText = "macOS stopped the capture (the screen may have locked, or a display changed). "
              .. "Everything recorded up to then is kept, and its transcript is on the way.",
            soundName = hs.notify.defaultNotificationSound, withdrawAfter = 0 }):send()
        elseif code == 11 then
          hs.alert.show("There's no display to record from, so the recording couldn't start.", 6)
        elseif active and os.time() - active.started > 10 then         -- it was recording, then stopped
          hs.notify.new(nil, { title = "Recording stopped unexpectedly at " .. os.date("%I:%M %p"):gsub("^0", ""),
            informativeText = "Everything recorded up to then is kept, and its transcript is on the way.",
            soundName = hs.notify.defaultNotificationSound, withdrawAfter = 0 }):send()
        else
          hs.alert.show("The recording couldn't start: " .. (err:gsub("^meetcap ", ""):gsub("%s+$", "")), 8)
        end
      end
      exited()
    end,
    function(_, out)                     -- "level 0.0123" once a second; "lv <them> <me>" five times a second
      for line in (out or ""):gmatch("[^\n]+") do
        local lvl = tonumber(line:match("^level ([%d%.]+)"))
        if lvl and lvl > 0.003 and active then active.lastSound = os.time() end
        local th, me = line:match("^lv ([%d%.]+) ([%d%.]+)")
        if th then pitch.level(tonumber(th), tonumber(me)) end
        -- You talking counts too, so a long stretch of you presenting to a muted room never stops the recording.
        if th and active and (tonumber(th) > 0.003 or tonumber(me) > MIC_ON) then active.lastSound = os.time() end
      end
      return true
    end, { folder .. "/them.wav", folder .. "/me.wav" })
  active.sys:start()
  pitch.start(folder)
  if SETTINGS.call_card ~= false then pcall(M.showCard, ev, pre, goal) end   -- your prep, beside the call
  setIcon(true)
  hs.alert.show("Recording this meeting. Click your face in the menu bar to stop.", 4)
end

-- While recording: add or change the goal (the review reads it from meeting.json).
-- The goal box is a web panel, not hs.dialog.textPrompt. A textPrompt is modal: until it's answered, all of
-- Hammerspoon stops (dictation included) and the app can't be quit. Lost behind other windows, it looks like a hang.
local function goalPanel(hint, current, onSave)
  local v = (current or ""):gsub("&", "&amp;"):gsub('"', "&quot;"):gsub("<", "&lt;")
  webPanel(360, 176, [[
    <h1>This call's goal</h1><p class="hint">]] .. hint .. [[</p>
    <input id="g" maxlength="2000" value="]] .. v .. [[" onkeydown="if(event.key==='Enter'){]] .. send("{go:true,goal:g.value}") .. [[}">
    <div class="row"><button class="go" onclick="]] .. send("{go:true,goal:g.value}") .. [[">Save</button>
      <button class="no" onclick="]] .. send("{go:false}") .. [[">Cancel</button></div>]],
    function(b)
      closePanel()
      if b.go then onSave(((b.goal or ""):gsub("^%s+", ""):gsub("%s+$", ""))) end
    end, "This call's goal")
end

function M.setGoal()
  if not active then return end
  local path = active.folder .. "/meeting.json"
  local meta = hs.json.read(path) or {}
  goalPanel("What do you want from this call? The review judges it against this.", meta.goal, function(text)
    meta.goal = text; hs.json.write(meta, path, true, true)
  end)
end

M.selfCheck = function(folder) selfCheck(folder) end

-- A goal for a call that's already happened: saved in meeting.json, then the review is redone against it.
function M.goalFor(folder)
  local path = folder .. "/meeting.json"
  local meta = hs.json.read(path)
  if not meta then        -- unreadable: rewriting it would lose "Keep this call on my Mac", so leave it be
    hs.alert.show("Couldn't read this call's details (meeting.json), so its goal can't be changed.", 5)
    return
  end
  goalPanel("What did you want from this call? The review will be redone against it (about a minute).", meta.goal,
    function(text)
      meta.goal = text
      hs.json.write(meta, path, true, true)
      local p, side = privacy(folder), sides(folder)
      if not ONE_SIDE[side] and p == "send" and not maySend(folder, "call_reviews") then
        hs.alert.show("Goal saved. Claude coaching or call reviews are off, so nothing was sent. "
          .. "To send it, choose Make the call review.", 6)
      elseif ONE_SIDE[side] then
        hs.alert.show("Goal saved. There's no review to redo: " .. ONE_SIDE[side] .. ".", 4)
      elseif p == "local" then
        hs.alert.show("Goal saved. This call is kept on your Mac, so there's no review to redo.", 4)
      elseif p == "unknown" then
        hs.alert.show("Goal saved. This call's privacy choice couldn't be found, so nothing was sent. "
          .. "To send it, choose Make the call review.", 6)
      elseif hs.fs.attributes(folder .. "/transcript.md") then
        hs.task.new(PYTHON, nil, { HERE .. "/meeting_review.py", folder, "--notify" }):start()
        hs.alert.show("Goal saved. Redoing the review; a notification will say when it's ready.", 4)
      end
    end)
end
M.currentPanel = function() return panel end             -- for testing the panels
M.closePanel = function() closePanel() end

-- Testing the pitch timer without a live call: replay a stretch of a recorded call in real time.
function M.pitchReplay(src, from, seconds, out)
  hs.fs.mkdir(out)
  pitch.start(out)
  M.replay = hs.task.new(PYTHON, function() pitch.stop() end, function(_, o)
    for line in (o or ""):gmatch("[^\n]+") do
      local th, me = line:match("^lv ([%d%.]+) ([%d%.]+)")
      if th then pitch.level(tonumber(th), tonumber(me)) end
    end
    return true
  end, { HERE .. "/pitch_replay.py", src, tostring(from), tostring(seconds), out })
  M.replay:start()
end
M.ask = function(asked) ask(M.start, asked) end

-- Nobody has spoken for a while: stop in 30 seconds unless you say otherwise.
function quietPanel()
  webPanel(350, 170, [[
    <h1>Nobody has spoken for ]] .. QUIET_STOP // 60 .. [[ minutes</h1>
    <p class="hint">Stopping in <b id="s">]] .. string.format("%d:%02d", STOP_WARN // 60, STOP_WARN % 60) .. [[</b>. Everything so far is saved.</p>
    <div class="row"><button class="go" onclick="]] .. send("{keep:true}") .. [[">Keep recording</button>
      <button class="no" onclick="]] .. send("{keep:false}") .. [[">Stop now</button></div>
    <script>var n = ]] .. STOP_WARN .. [[; setInterval(function () { if (n > 0) { n--;
      document.getElementById('s').textContent = Math.floor(n / 60) + ':' + ('0' + n % 60).slice(-2); } }, 1000);</script>]],
    function(b)
      closePanel()
      if not active then return end
      active.warned = nil
      if b.keep then active.lastSound = os.time() else M.stop() end
    end, "Still recording")
end
M.quietPanel = function() quietPanel() end
M.QUIET_STOP, M.STOP_WARN = QUIET_STOP, STOP_WARN                    -- for the checks

function M.stop()
  if not active or active.stopping then return end
  active.stopping = true
  for _, t in ipairs({ active.sys }) do if t and t:isRunning() then t:interrupt() end end
end

finish = function()
  local folder = active.folder
  pitch.stop()
  closeCard()
  os.remove(folder .. "/them-live.raw")                              -- the live copy was only for the pitch timer
  active = nil
  setIcon(false)
  hs.alert.show("Meeting saved. Writing the transcript…", 3)
  selfCheck(folder)
  makeTranscript(folder)
end

-- meeting_finish.py on a call's folder, then a notification. Used when a recording stops, and to finish a recording
-- that a Hammerspoon reload or crash left without a transcript.
M.finishing = {}
function makeTranscript(folder)
  M.finishing[folder] = true
  hs.task.new(PYTHON, function(code, out, err)
    M.finishing[folder] = nil
    if code == 0 then
      -- meeting_finish.py prints the transcript's path, then which sides came through.
      local path, sides = (out or ""):match("^([^\n]+)\n?([^\n]*)")
      local both = not sides or sides == "" or sides:match("^Both") ~= nil
      hs.notify.new(function() open(path or folder) end,
        { title = both and "Meeting transcript ready" or "Transcript ready, but only one side was recorded",
          informativeText = both and "Click to open. Notes: face menu > Recent meetings." or sides,
          withdrawAfter = 0 }):send()
    elseif (err or ""):find("Nothing was recorded", 1, true) then
      hs.notify.new(function() open("x-apple.systempreferences:com.apple.preference.security") end,
        { title = "Nothing was recorded", withdrawAfter = 0,
          informativeText = "Neither your microphone nor the call's sound came through. Click to check Privacy & Security." }):send()
    else
      hs.alert.show("The transcript didn't finish. The recording is safe in your Meetings folder.", 6)
    end
  end, { HERE .. "/meeting_finish.py", folder }):start()
end

------------------------------------------------------------------ noticing a call
M.watch = hs.timer.doEvery(2, function()
  local now = os.time()
  if active then
    if not active.stopping and not active.noStop and now - active.started > 60 and now - active.lastSound > QUIET_STOP then
      if not active.warned then
        active.warned = now
        quietPanel()
      elseif now - active.warned >= STOP_WARN then
        active.warned = nil
        closePanel()
        hs.alert.show("Nobody spoke for " .. QUIET_STOP // 60 .. " minutes, so I stopped recording.", 5)
        M.stop()
      end
    elseif active.warned then                                         -- someone spoke: carry on
      active.warned = nil
      closePanel()
    end
    return
  end
  local mic = hs.audiodevice.defaultInputDevice()
  local inUse = mic and mic:inUse()
  local dictating = dictation and dictation.busy and dictation.busy()
  if inUse and not dictating then
    micSince = micSince or now
    if not prompted and now - micSince >= ASK_AFTER then prompted = true; ask(M.start, true) end
  elseif not inUse then
    micSince, prompted = nil, false                                  -- the call ended: ask again next time
  end
  -- Webinars and livestreams, where you never unmute: at an event's start time you're asked once, mic or not.
  -- Turn it off with "webinar_offer": false in settings.json.
  if SETTINGS.webinar_offer == false or panel then return end
  local ev = M.eventNow and M.eventNow()
  if ev and M.offerNow(ev, now, prepOf(readPrep(), ev)) then
    M.offered[ev.id] = true
    prompted = true
    ask(M.start, true, true)                                         -- a webinar: don't stop on its own, ticked
  end
end)

-- The rule for the webinar offer, on its own so it can be checked without a panel opening. An event counts if
-- it has prep (a goal) or the calendar check marked it a call, and only in its first three minutes. All-day
-- events and calendars named "Family" are left alone. Each event is offered once.
function M.offerNow(ev, now, p)
  M.offered = M.offered or {}
  local t, e = evTime(ev), evTime(ev, "end")
  if not t or now < t or now - t > 180 or M.offered[ev.id] then return false end
  if e and e - t >= 20 * 3600 then return false end                   -- all-day
  if (ev.calendar or ""):lower():find("family") then return false end
  return ev.is_call == true or (p ~= nil and (p.goal or "") ~= "")
end

------------------------------------------------------------------ the menu
-- A recording a reload or crash left behind: Earshot's folder, its audio, but no transcript, and not the one
-- being recorded now (or still being written to in the last minute).
local function unfinished(name)
  local folder = MEET .. "/" .. name
  if not name:match("^%d%d%d%d%-%d%d%-%d%d %d%d%d%d ") or hs.fs.attributes(folder .. "/transcript.md")
      or not hs.fs.attributes(folder .. "/meeting.json") or (active and active.folder == folder) then
    return false
  end
  local newest = 0
  for _, f in ipairs({ "me.wav", "them.wav" }) do
    local a = hs.fs.attributes(folder .. "/" .. f)
    if a then newest = math.max(newest, a.modification) end
  end
  return newest > 0 and os.time() - newest > 60
end
M.unfinished = function(name) return unfinished(name) end

local function recent()
  local list, open = {}, {}
  local iter, dir = hs.fs.dir(MEET)
  if iter then
    for name in iter, dir do
      if name:match("^%d%d%d%d%-%d%d%-%d%d") and hs.fs.attributes(MEET .. "/" .. name .. "/transcript.md") then
        table.insert(list, name)
      elseif unfinished(name) then
        table.insert(list, name); open[name] = true
      end
    end
  end
  table.sort(list, function(a, b) return a > b end)
  local items = {}
  for i = 1, math.min(#list, 8) do
    local folder = MEET .. "/" .. list[i]
    local y, mo, d, hh, mm, app = list[i]:match("^(%d+)%-(%d+)%-(%d+) (%d%d)(%d%d) (.*)$")
    -- Lua's os.date has no %-d or %-I (that crashed this menu once), so leading zeros come off by hand.
    local when = y and os.time({ year = y, month = mo, day = d, hour = hh, min = mm })
    local label = (when and os.date("%a %d %b, %I:%M %p", when):gsub(" 0", " ") or list[i]) .. " · " .. (app or "")
    if open[list[i]] then                     -- no transcript yet: only what makes sense until there is one
      table.insert(items, { title = label .. " (unfinished)", menu = {
        M.finishing[folder] and { title = "Writing the transcript…", disabled = true }
          or { title = "Finish the transcript", fn = function()
            makeTranscript(folder)
            hs.alert.show("Writing the transcript. A notification will say when it's ready.", 4)
          end },
        { title = "Open transcript (not made yet)", disabled = true },
        { title = "Show the recording in Finder", fn = function() open(folder) end },
      } })
      goto next
    end
    table.insert(items, { title = label, menu = {
      { title = "Open transcript", fn = function() open(folder .. "/transcript.md") end },
      { title = "Write notes with Claude (copies a message to paste)", fn = function()
          hs.pasteboard.setContents('Write meeting notes for "' .. folder .. '/transcript.md": a short summary, the decisions, '
            .. 'and action items with who owns each. Save them as notes.md in the same folder and add them to my Latest folder as "Meeting, '
            .. label:gsub(" · .*", "") .. ' notes".')
          hs.alert.show("Copied. Paste it into a Claude session.")
        end },
      -- the listening scorecard (meeting_coach.py, free, on this Mac) and coaching on top of it.
      hs.fs.attributes(folder .. "/coach.md") and
        { title = "Listening scorecard", fn = function() open(folder .. "/coach.md") end }
        or { title = "Listening scorecard (not made for this one)", disabled = true },
      -- the call review page (meeting_review.py): feedback pinned to moments, with play buttons.
      hs.fs.attributes(folder .. "/review.html") and
        { title = "Call review", fn = function() open(folder .. "/review.html") end }
        or (ONE_SIDE[sides(folder)] and                 -- half a conversation can't be graded fairly
          { title = "No call review: " .. ONE_SIDE[sides(folder)], disabled = true })
        or { title = (not maySend(folder, "call_reviews")
              and "Make the call review (sends the transcript to Claude)" or "Make the call review (a few minutes)"),
            fn = function()
          -- your deliberate choice to send a call that may not go by itself: --send
          local ok, send = sendOK(folder, "for a review", "call_reviews")
          if not ok then return end
          local args = { HERE .. "/meeting_review.py", folder, "--notify" }
          if send then table.insert(args, "--send") end
          hs.task.new(HERE .. "/.venv/bin/python", nil, args):start()
          hs.alert.show("Reviewing the call. A notification will say when it's ready.")
        end },
      #waitingFollowUps(folder) > 0 and { title = "Choose follow-ups for Reminders (" .. #waitingFollowUps(folder) .. ")",
        fn = function() M.followUpsPanel(folder) end } or { title = "-" },
      -- your follow-ups (meeting_followups.py): found again, or retried if some didn't reach Reminders.
      hs.fs.attributes(HERE .. "/meeting_followups.py") and
        ((sides(folder) == "them" or sides(folder) == "none") and
          { title = "No follow-ups: your microphone wasn't recorded", disabled = true }
        or { title = (hs.fs.attributes(folder .. "/followups.json") and "Find my follow-ups again" or "Find my follow-ups")
            .. (not maySend(folder, "follow_ups") and " (sends the transcript to Claude)" or ""),
          fn = function()
            local ok, send = sendOK(folder, "to find your follow-ups", "follow_ups")
            if not ok then return end
            local args = { HERE .. "/meeting_followups.py", folder }
            if hs.fs.attributes(folder .. "/followups.json") then table.insert(args, "--again") end
            if send then table.insert(args, "--send") end
            hs.task.new(PYTHON, nil, args):start()
            hs.alert.show("Finding your follow-ups. A notification will say when they're ready.")
          end })
        or { title = "Follow-ups (not installed)", disabled = true },
      -- rate a past call, or give it a goal afterwards (the review is redone with the goal).
      { title = (hs.fs.attributes(folder .. "/selfcheck.json") and "Rate my listening again" or "Rate my listening"),
        fn = function() selfCheck(folder) end },
      hs.fs.attributes(folder .. "/review.json") and (hs.fs.attributes(folder .. "/leave-out.json")
        and { title = "Count this call in my average again", fn = function() M.leaveOut(folder, false, nil, true) end }
        or { title = "Leave this call out of my average (a webinar or talk)", fn = function() M.leaveOut(folder, true, "you chose", true) end })
        or { title = "-" },
      { title = "Add or change this call's goal", fn = function() M.goalFor(folder) end },
      { title = "Coach me with Claude (copies a message to paste)", fn = function()
          hs.pasteboard.setContents('Coach me on my call in "' .. folder .. '/transcript.md". I am Me. Read the transcript, '
            .. 'and coach.md beside it (my listening scorecard, from published benchmarks). Then: '
            .. '(1) rate my listening 1 to 7 on each of the three parts of the Active-Empathic Listening Scale '
            .. '(Bodie 2011): sensing (picking up what they said and what they meant), processing (remembering and '
            .. 'connecting it), and responding (showing them I understood), quoting the moments, with their times, '
            .. 'behind each score; (2) how I presented myself and my ideas: where I was clear, where I rambled, hedged '
            .. 'or undersold myself; count my reflections against my questions as the MITI coding manual does (a reflection gives back '
            .. 'what they said or meant; 1 per question is beginning proficiency, 2 is competent) and quote my best and my weakest; '
            .. '(3) the follow-up questions I missed, built on what the other person actually said; '
            .. '(4) a tighter version of the main thing I explained about my work, in my own voice; (5) three things '
            .. 'to do on my next call. Be direct and specific, no flattery. Save it as coaching.md in the same folder '
            .. 'and add it to my Latest folder as "Meeting, ' .. label:gsub(" · .*", "") .. ' coaching".')
          hs.alert.show("Copied. Paste it into a Claude session.")
        end },
    } })
    ::next::
  end
  if #items == 0 then items = { { title = "No meetings yet", disabled = true } } end
  return items
end

------------------------------------------------------------------ morning prep: today's calls, in an overlay
-- A large window over the middle of the screen (her ask, 10 Dec 2026: "a window overlay", not a menu). Today's events
-- on the left, each with a tick: ticked are the real calls (a guess from the invite and the title; she corrects it).
-- "Draft prep" asks Claude (meeting_ideas.py) for each ticked call in turn: a goal when she hasn't written one, an
-- opener, things to touch on, questions and the habit to watch. The right side is the call she clicked: her goal,
-- what it's about and her notes (saved as she types), and the ideas. Everything goes in Meetings/prep.json in the
-- same shape the Morning page's prep window uses (ideas, card), so the card beside a call shows it.
-- It opens by itself once a morning (the first time she's at the Mac after 7, with a call still to come today, not
-- while recording, dictating or reading the teleprompter), from "Prep today's calls" in the menu, and for any call
-- picked under Upcoming calls. Turn the morning one off with "morning_prep": false in settings.json.
local CALL_WORDS = { "call", "online", "zoom", "meet", "sync", "chat", "interview", "1:1", "1 on 1", "catch up", "catch-up",
  "check-in", "check in", "teams", "webinar", "livestream", "masterclass", "workshop", "training", "demo", "pitch", "hold" }
function M.likelyCall(ev, p)
  if ev.invited or (ev.video or "") ~= "" or #(ev.people or {}) > 0 then return true end
  if p and ((p.goal or "") ~= "" or type(p.ideas) == "table") then return true end
  local t = (ev.title or ""):lower()
  for _, w in ipairs(CALL_WORDS) do if t:find(w, 1, true) then return true end end
  return false
end

-- Today's events still to come (or under way), oldest first; plus `also`, a call picked from the menu on another day.
-- 15 Dec 2026, her: "the ability to tab through day as well ... an arrow next to TUESDAY 15 DECEMBER and then it would show the
-- next day". Day 0 is today (only what's still to come), 1 tomorrow, up to 13 (the calendar check reaches 14 days). A call
-- picked from Upcoming calls or a New call booked notice opens on its own day: before, a hold for tomorrow was added to the
-- top of today's list, under today's date.
M.MAX_DAY = 13
local function dayStart(day, now)                                    -- noon on that day, so a clock change can't skip it
  local d = os.date("*t", now or os.time()); d.day = d.day + day; d.hour, d.min, d.sec = 12, 0, 0
  return os.time(d)
end
-- 15 Dec 2026, her: "will all of this persist in the app after the meeting has come and gone?" It was all kept in
-- prep.json, but the window only showed calls still to come. Now the arrow steps back too. The calendar check only
-- reaches forward, so a call that has passed comes back from its saved prep: its title, its start and everything prepped.
-- Days with nothing prepped are skipped. `past` (the window) keeps today's finished calls as well.
local function startOf(s)                                            -- "2026-12-17T17:00:00Z", "...-07:00" or local time
  local y, mo, d, h, mi = tostring(s or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
  if not y then return nil end
  local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = 0 })
  local sign, oh, om = tostring(s):match("([%+%-])(%d%d):?(%d%d)$")
  local zulu = tostring(s):find("Z$")
  if zulu or sign then
    local n = os.time()
    t = t + os.difftime(n, os.time(os.date("!*t", n)))                -- read it as UTC
    if sign then t = t - (sign == "-" and -1 or 1) * (tonumber(oh) * 3600 + tonumber(om) * 60) end
  end
  return t
end
M.startOf = startOf
local function dayIndex(t, now)                                      -- whole days from today to t's day
  local a, b = os.date("*t", t), os.date("*t", now)
  a.hour, a.min, a.sec, b.hour, b.min, b.sec = 12, 0, 0, 12, 0, 0
  return math.floor(os.difftime(os.time(a), os.time(b)) / 86400 + 0.5)
end
local function pastPrep(now)                                         -- calls that have passed, from their saved prep
  local out = {}
  for key, p in pairs(readPrep()) do
    local t = type(p) == "table" and (startOf(p.start) or tonumber(tostring(key):match("@(%d+)$")))
    if t and t < now and type(key) == "string" and p.title then
      out[#out + 1] = { id = key, title = p.title, start = p.start, start_ts = t, calendar = "", people = {}, past = true }
    end
  end
  table.sort(out, function(a, b) return a.start_ts < b.start_ts end)
  return out
end
M.MIN_DAY = -400
function M.dayCalls(day, now, also, past)
  now = now or os.time()
  local want, out, have = os.date("%Y-%m-%d", dayStart(day, now)), {}, {}
  for _, ev in ipairs(day >= 0 and upcoming() or {}) do
    local t, e = evTime(ev), evTime(ev, "end")
    if t and os.date("%Y-%m-%d", t) == want and (day > 0 or past or (e or t) > now) then out[#out + 1] = ev; have[ev.id] = true end
  end
  if past and day <= 0 then
    for _, ev in ipairs(pastPrep(now)) do
      if not have[ev.id] and os.date("%Y-%m-%d", ev.start_ts) == want then out[#out + 1] = ev; have[ev.id] = true end
    end
    table.sort(out, function(a, b) return (evTime(a) or 0) < (evTime(b) or 0) end)
  end
  if also and not have[also.id] then table.insert(out, 1, also) end
  return out
end
function M.pastDays(now)                                             -- the past days that have prep, newest first
  now = now or os.time()
  local seen, out = {}, {}
  for _, ev in ipairs(pastPrep(now)) do
    local d = dayIndex(ev.start_ts, now)
    if d < 0 and d >= M.MIN_DAY and not seen[d] then seen[d] = true; out[#out + 1] = d end
  end
  table.sort(out, function(a, b) return a > b end)
  return out
end
function M.todaysCalls(now, also) return M.dayCalls(0, now, also) end
function M.dayOf(ev, now)                                            -- which day the window shows it on; nil if none
  local t = ev and evTime(ev)
  if not t then return nil end
  for day = 0, M.MAX_DAY do
    if os.date("%Y-%m-%d", dayStart(day, now)) == os.date("%Y-%m-%d", t) then return day end
  end
end
-- 15 Dec 2026, her: "a search field on the top to quickly search for past calls ... names and titles and companies all
-- separated by commas". Every call with prep (past or to come) and every call on the calendar is searched: its title, who
-- was invited, the people on its People tab (name, LinkedIn, what helps find them, their headline and the companies and
-- shows in their path), and the goal, about and notes. Each comma-separated term is looked for on its own: calls that
-- match more of them come first, then the nearest in time.
function M.searchCalls(q, now)
  now = now or os.time()
  local terms = {}
  for raw in tostring(q or ""):gmatch("[^,]+") do
    local t = raw:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if #t >= 2 and #terms < 8 then terms[#terms + 1] = t end
  end
  if #terms == 0 then return {} end
  local all, cands, seen = readPrep(), {}, {}
  for _, ev in ipairs(upcoming()) do cands[#cands + 1] = ev; seen[ev.id] = true end
  for key, p in pairs(all) do
    local t = type(p) == "table" and (startOf(p.start) or tonumber(tostring(key):match("@(%d+)$")))
    if t and not seen[key] and type(key) == "string" and p.title then
      cands[#cands + 1] = { id = key, title = p.title, start = p.start, start_ts = t, calendar = "", people = {}, past = t < now }
    end
  end
  local out = {}
  for _, ev in ipairs(cands) do
    local p = prepOf(all, ev) or {}
    local fields = { { ev.title, ev.title } }
    for _, who in ipairs(type(ev.people) == "table" and ev.people or {}) do fields[#fields + 1] = { who, (tostring(who):gsub("%s*<.*", "")) } end
    for _, q2 in ipairs(type(p.people) == "table" and p.people or {}) do
      if type(q2) == "table" then
        local name = q2.name or ""
        fields[#fields + 1] = { name, name }
        fields[#fields + 1] = { q2.linkedin, name }
        fields[#fields + 1] = { q2.hint, name }
        local F = type(q2.look) == "table" and type(q2.look.found) == "table" and q2.look.found or {}
        fields[#fields + 1] = { F.headline, F.headline }
        for _, c in ipairs(type(F.career) == "table" and F.career or {}) do
          if type(c) == "table" then fields[#fields + 1] = { (c.org or "") .. " " .. (c.role or "") .. " " .. (c.work or ""), c.org } end
        end
      end
    end
    for _, k in ipairs({ "goal", "about", "notes" }) do fields[#fields + 1] = { p[k], k == "goal" and "your goal" or k == "about" and "what it's about" or "your notes" } end
    local score, hits, got = 0, {}, {}
    for _, term in ipairs(terms) do
      for _, f in ipairs(fields) do
        if type(f[1]) == "string" and f[1]:lower():find(term, 1, true) then
          score = score + 1
          local label = tostring(f[2] or ""):sub(1, 70)
          if label ~= "" and not got[label] then got[label] = true; hits[#hits + 1] = label end
          break
        end
      end
    end
    local t = evTime(ev)
    if score > 0 and t then
      out[#out + 1] = { key = ev.id, title = ev.title or "A call", when = when(ev), past = t < now, score = score, hits = hits,
                        t = t, gap = math.abs(t - now) }
    end
  end
  table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.gap < b.gap end)
  for n = #out, 31, -1 do out[n] = nil end
  for _, r in ipairs(out) do r.gap, r.t = nil, nil end
  return out
end
function M.findCall(key, now)                                        -- the call a search result names, as an event
  now = now or os.time()
  for _, ev in ipairs(upcoming()) do if ev.id == key then return ev end end
  local p = readPrep()[key]
  local t = type(p) == "table" and (startOf(p.start) or tonumber(tostring(key):match("@(%d+)$")))
  if t then return { id = key, title = p.title or "A call", start = p.start, start_ts = t, calendar = "", people = {}, past = t < now } end
end

local function dayNav(day, now)
  local title = day == 0 and "Today's calls" or day == 1 and "Tomorrow's calls" or day == -1 and "Yesterday's calls"
    or (os.date("%A", dayStart(day, now)) .. "'s calls")
  local prev, nxt = day > 0 and day - 1 or nil, day < M.MAX_DAY and day + 1 or nil
  if day <= 0 then for _, d in ipairs(M.pastDays(now)) do if d < day then prev = d; break end end end
  if day < 0 then
    nxt = 0
    local days = M.pastDays(now)
    for n = #days, 1, -1 do if days[n] > day then nxt = days[n]; break end end
  end
  local date = os.date(day < -180 and "%A %d %B %Y" or "%A %d %B", dayStart(day, now)):gsub(" 0", " ")
  return { day = day, max = M.MAX_DAY, prev = prev, next = nxt, title = title, date = date }
end

local function names(people)                                       -- "Sam Lee <sam@x.com>" -> "Sam Lee"
  local out = {}
  for _, p in ipairs(people or {}) do
    local n = tostring(p):gsub("%s*<[^>]*>", ""):gsub("^%s+", ""):gsub("%s+$", "")
    out[#out + 1] = n ~= "" and n or tostring(p)
  end
  return out
end

local function clockOf(ev)
  local t = evTime(ev)
  if not t then return ev.start or "" end
  local s = os.date("%I:%M %p", t):gsub("^0", "")
  if os.date("%Y-%m-%d", t) ~= os.date("%Y-%m-%d") then s = (os.date("%a %d %b", t):gsub(" 0", " ")) .. ", " .. s end
  return s
end

-- One call's prep, merged into prep.json: what she typed is kept, ideas replace older ideas, and the card is rebuilt.
local function cardOf(p)
  local I = type(p.ideas) == "table" and p.ideas or {}
  local qs = {}
  -- the questions she ticked for her cheat sheet (15 Dec 2026) come first; without any, Claude's first five
  for _, q in ipairs(type(p.picks) == "table" and p.picks or {}) do
    -- the ones they may ask her are hers to answer, not to ask, so they stay off the card (16 Dec 2026)
    if type(q) == "table" and type(q.q) == "string" and #qs < 8
      and not (type(q.who) == "string" and q.who:find(" may ask you$")) then qs[#qs + 1] = q.q end
  end
  if #qs == 0 then
    for i, q in ipairs(type(I.questions) == "table" and I.questions or {}) do if i <= 5 then qs[#qs + 1] = q end end
  end
  return { goal = p.goal or "", opener = I.opener or "", questions = qs, watch_for = I.watch_for or "" }
end
function M.savePrep(ev, fields)
  local all = readPrep()
  local p = prepOf(all, ev) or {}
  for k, v in pairs(fields) do p[k] = v end
  p.title, p.start, p.saved = p.title or ev.title, p.start or ev.start, os.time()
  if type(p.ideas) == "table" or type(p.card) == "table" or type(p.picks) == "table" then p.card = cardOf(p) end
  all[ev.id] = p
  writePrep(all)
  return p
end

-- A meeting that moves keeps its prep (15 Dec 2026: an intro call moved five hours later, and its prep, with the
-- person's LinkedIn and her goal, stayed at the old time, so the meeting opened empty). Prep is keyed id@start, so a
-- move leaves it behind. For a meeting that happens once (only one occurrence of it on the calendar), prep saved under
-- another start within two weeks, still to come, is moved to the new time. A weekly call never borrows another week's
-- prep, and nothing is taken from a time that has passed (a call every two weeks keeps last time's prep where it was).
function M.followMoves(now)
  now = now or os.time()
  local all, evs, count, here = readPrep(), upcoming(), {}, {}
  for _, ev in ipairs(evs) do
    local base = ev.series or ev.id
    count[base] = (count[base] or 0) + 1; here[ev.id] = true
  end
  local moved = 0
  for _, ev in ipairs(evs) do
    local base, t = ev.series or ev.id, ev.start_ts
    if count[base] == 1 and t and not all[ev.id] then
      for key, entry in pairs(all) do
        local b, ts = tostring(key):match("^(.*)@(%d+)$")
        ts = tonumber(ts)
        if b == base and ts and ts ~= t and ts > now - 3600 and not here[key] and math.abs(ts - t) <= 14 * 86400
           and type(entry) == "table" then
          entry.moved_from, entry.start = entry.start, ev.start
          all[ev.id], all[key] = entry, nil
          moved = moved + 1
          break
        end
      end
    end
  end
  if moved > 0 then writePrep(all) end
  return moved
end

-- The People tab (15 Dec 2026): who she's meeting, each { id, name, linkedin, hint, look }. `look` is what
-- meeting_person.py found and wrote; the page never sends it back, so a save from the page can't wipe a brief that
-- arrived while she was typing. A person's id is made by the page; only letters and digits.
local function cut(v, n) return tostring(v or ""):sub(1, n) end
-- A string as a JavaScript literal (hs.json.encode takes only tables).
local function jsString(v) return (hs.json.encode({ tostring(v or "") }):sub(2, -2)) end
function M.savePeople(ev, list)
  local old = {}
  for _, q in ipairs(type((prepOf(readPrep(), ev) or {}).people) == "table" and prepOf(readPrep(), ev).people or {}) do
    if type(q) == "table" and q.id then old[q.id] = q end
  end
  local out = {}
  for _, q in ipairs(type(list) == "table" and list or {}) do
    local id = type(q) == "table" and tostring(q.id or ""):match("^%w+$")
    if id and #out < 12 then
      id = id:sub(1, 16)
      out[#out + 1] = { id = id, name = cut(q.name, 120), linkedin = cut(q.linkedin, 300), hint = cut(q.hint, 4000),
                        look = old[id] and old[id].look or nil, photo = old[id] and old[id].photo or nil }
    end
  end
  return M.savePrep(ev, { people = out })
end
-- 15 Dec 2026, her: "check boxes next to all the questions that then creates a cheat sheet ... the third tab". The
-- questions she ticked, in her order, each { q = the question, who = the person it's for, or "" for the call }.
function M.savePicks(ev, list)
  local out, seen = {}, {}
  for _, x in ipairs(type(list) == "table" and list or {}) do
    local q = type(x) == "table" and cut(x.q, 300):gsub("^%s+", ""):gsub("%s+$", "")
    if q and q ~= "" and not seen[q] and #out < 30 then
      seen[q] = true
      out[#out + 1] = { q = q, who = cut(x.who, 120), why = x.why and x.why ~= "" and cut(x.why, 300) or nil, own = x.own == true or nil,
                        from = type(x.from) == "string" and x.from ~= "" and cut(x.from, 300) or nil,    -- the wording before she edited it
                        answer = type(x.answer) == "string" and x.answer:find("%S") and cut(x.answer, 1500) or nil }  -- hers, to what they may ask
    end
  end
  return M.savePrep(ev, { picks = out })
end
function M.saveLook(ev, id, look)
  local list = (prepOf(readPrep(), ev) or {}).people
  if type(list) ~= "table" then return nil end
  for _, q in ipairs(list) do if type(q) == "table" and q.id == id then q.look = look end end
  return M.savePrep(ev, { people = list })
end
-- A person's photo (15 Dec 2026): { src = a small JPEG data URL, page = where the search found it, by = "search" or "you" },
-- or { no = src } once she says Not them, so Look again doesn't bring the same one back. Kept with the prep, never sent on.
local function photoOK(src)
  return type(src) == "string" and #src < 220000 and src:match("^data:image/jpeg;base64,[%w%+/=]+$") ~= nil
end
M.photoOK = photoOK
function M.savePhoto(ev, id, photo)
  local list = (prepOf(readPrep(), ev) or {}).people
  if type(list) ~= "table" then return nil end
  for _, q in ipairs(list) do if type(q) == "table" and q.id == id then q.photo = photo end end
  M.savePrep(ev, { people = list })
  return photo
end
-- What Claude found about the people on a call, short, for Get ideas: so the questions fit who they are.
local function whoTheyAre(p)
  local out = {}
  for _, q in ipairs(type(p and p.people) == "table" and p.people or {}) do
    local b = type(q) == "table" and type(q.look) == "table" and q.look.brief
    if type(b) == "table" and (b.summary or "") ~= "" then
      out[#out + 1] = { name = q.name or "", who = b.summary, cares = b.they_care_about }
    end
  end
  return out
end
M.whoTheyAre = whoTheyAre
local ABOUT_YOU = MEET .. "/about-you.md"
function M.aboutYou() local f = io.open(ABOUT_YOU); if not f then return "" end; local s = f:read("a"); f:close(); return s or "" end
function M.saveAboutYou(text)
  local f = io.open(ABOUT_YOU, "w"); if not f then return false end
  f:write(cut(text, 6000)); f:close(); return true
end
-- Who's on the invite, for the People tab before she adds anyone: "Sam Lee <sam@x.com>" gives Sam Lee; an email on its
-- own gives no name, and its company domain as a hint (not for a personal mail domain). The email itself never goes in.
local MAILHOSTS = { ["gmail.com"] = true, ["googlemail.com"] = true, ["icloud.com"] = true, ["me.com"] = true, ["mac.com"] = true,
  ["outlook.com"] = true, ["hotmail.com"] = true, ["live.com"] = true, ["yahoo.com"] = true, ["aol.com"] = true, ["proton.me"] = true,
  ["protonmail.com"] = true }
function M.invitePeople(ev)
  local out = {}
  for _, entry in ipairs(ev.people or {}) do
    local s = tostring(entry)
    local name = s:gsub("%s*<[^>]*>", ""):gsub("[%w._%%+-]+@[%w.-]+", ""):gsub("^[%s,;]+", ""):gsub("[%s,;]+$", "")
    local domain = (s:match("@([%w.-]+)") or ""):lower()
    out[#out + 1] = { name = name, hint = (name == "" and domain ~= "" and not MAILHOSTS[domain]) and ("works at " .. domain) or "" }
  end
  return out
end
-- Holds (15 Dec 2026, her: "proactively put a hold on my calendar for that meeting so I can start prepping for it. And
-- then when the meeting lands, just take off the hold and have all the prep ready"). Prep is kept per calendar event,
-- so the real invite starts empty. Its prep page offers the prep done on a hold, still on the calendar or already
-- deleted, and one click brings it across. A hold is any event with the word "hold" in its title.
local function isHold(title) return (" " .. tostring(title or ""):lower() .. " "):find("[^%a]hold[^%a]") ~= nil end
M.isHold = isHold
local function isoEpoch(s)                                           -- "2026-12-17T17:00:00Z" (or local time) to epoch
  local y, mo, d, h, mi = tostring(s or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
  if not y then return nil end
  local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = 0 })
  if tostring(s):find("Z$") then local n = os.time(); t = t + os.difftime(n, os.time(os.date("!*t", n))) end
  return t
end
local function hasPrep(p)
  if type(p) ~= "table" then return false end
  for _, k in ipairs({ "goal", "about", "notes", "links" }) do if (p[k] or "") ~= "" then return true end end
  if type(p.ideas) == "table" then return true end
  for _, q in ipairs(type(p.people) == "table" and p.people or {}) do
    if type(q) == "table" and ((q.name or "") ~= "" or q.look) then return true end
  end
  return false
end
-- The holds whose prep this call could take: { key, title, when }, nearest first, three at most.
function M.heldPrep(ev, now)
  now = now or os.time()
  if not ev or isHold(ev.title) then return {} end
  local all, onCal, series, out = readPrep(), {}, {}, {}
  for _, e in ipairs(upcoming()) do onCal[e.id] = e; if e.series then series[e.series] = true end end
  local mine = prepOf(all, ev)
  for key, p in pairs(all) do
    if type(p) == "table" and key ~= ev.id and p ~= mine and not series[key] and hasPrep(p) then
      local e = onCal[key]
      local t = e and evTime(e) or isoEpoch(p.start)
      local ok
      if e then ok = isHold(e.title)                                   -- still on the calendar: only a hold
      else ok = t and t < now + 14 * 86400 and (t > now or (isHold(p.title) and t > now - 2 * 86400)) end
      if ok then
        out[#out + 1] = { key = key, title = (e and e.title) or p.title or "A hold", t = t or 0,
                          when = t and (os.date("%a %d %b, %I:%M %p", t):gsub(" 0", " ")) or "" }
      end
    end
  end
  local mt = evTime(ev) or now
  table.sort(out, function(a, b) return math.abs(a.t - mt) < math.abs(b.t - mt) end)
  for i = #out, 4, -1 do out[i] = nil end
  for _, h in ipairs(out) do h.t = nil end
  return out
end
-- Bring a hold's prep to the real call. What's typed on both is kept (the call's own first); people are added;
-- the hold's ideas come along when the call has none. The hold's entry is then removed.
function M.movePrep(fromKey, ev)
  local okKey = false
  for _, h in ipairs(M.heldPrep(ev)) do if h.key == fromKey then okKey = true end end
  if not okKey then return nil end
  local all = readPrep()
  local from, to = all[fromKey], {}
  for k, v in pairs(prepOf(all, ev) or {}) do to[k] = v end
  for _, k in ipairs({ "goal", "about", "notes", "links" }) do
    local a, b = to[k] or "", from[k] or ""
    if a == "" then to[k] = b elseif b ~= "" and a ~= b then to[k] = a .. "\n\n" .. b end
  end
  if type(to.ideas) ~= "table" and type(from.ideas) == "table" then to.ideas = from.ideas end
  local people, have = type(to.people) == "table" and to.people or {}, {}
  for _, q in ipairs(people) do if type(q) == "table" then have[q.id or ""] = true end end
  for _, q in ipairs(type(from.people) == "table" and from.people or {}) do
    if type(q) == "table" and not have[q.id or ""] then people[#people + 1] = q end
  end
  to.people, to.from_hold = people, from.title or "a hold"
  all[fromKey] = nil
  writePrep(all)
  return M.savePrep(ev, to)
end

-- Look one person up (meeting_person.py): a web search for who they are, then a brief against About you and this call.
-- About a minute. Several can run at once; each is kept on M.lookTasks so it isn't thrown away mid-run.
M.lookTasks = {}
function M.lookUp(ev, i, id, js, open)
  local function tell(result, err)
    js("looked(" .. i .. "," .. jsString(id) .. "," .. (result and hs.json.encode(result) or "null") .. ","
       .. (err and jsString(err) or "null") .. ")")
  end
  if not ev or not id:match("^%w+$") then return end
  local p, person = prepOf(readPrep(), ev) or {}, nil
  for _, q in ipairs(type(p.people) == "table" and p.people or {}) do if type(q) == "table" and q.id == id then person = q end end
  if not person then tell(nil, "Couldn't find that person's row. Type their name again.") return end
  local extra = {}
  if cloudChoice() ~= "on" then                                     -- coaching off: only this once, if you say so
    local answer = hs.dialog.blockAlert("Claude coaching is off.", "Looking someone up sends their name, their LinkedIn link "
      .. "and what you typed to find them, with the call's title, to Claude to search the web. Then what it found, your "
      .. "About you and what you typed about the call go to Claude, without web access. Send it this once?",
      "Send this once", "Cancel")
    if answer ~= "Send this once" then tell(nil, "Nothing was sent.") return end
    extra = { "--send" }
  end
  local job = { person = { name = person.name or "", linkedin = person.linkedin or "", hint = person.hint or "" },
                call = { title = ev.title or "", when = when(ev), goal = p.goal or "", about = p.about or "", notes = p.notes or "" } }
  local file = os.getenv("TMPDIR") .. "call-person-" .. id .. ".json"
  hs.json.write(job, file, false, true)
  M.lookTasks[id] = hs.task.new(PYTHON, function(_, out)
    M.lookTasks[id] = nil
    os.remove(file)
    local ok, d = pcall(hs.json.decode, out or "")
    if ok and type(d) == "table" and not d.error and type(d.brief) == "table" then
      local found = type(d.photo) == "table" and d.photo or nil
      d.photo = nil
      M.saveLook(ev, id, d)
      local had
      for _, q in ipairs((prepOf(readPrep(), ev) or {}).people or {}) do if type(q) == "table" and q.id == id then had = q.photo end end
      if found and photoOK(found.src) and not (type(had) == "table" and (had.by == "you" or had.no == found.src)) then
        local page = tostring(found.page or "")
        d.photo = M.savePhoto(ev, id, { src = found.src, page = page:match("^https?://[^%s<>\"]+$") and page or "", by = "search" })
      end
      tell(d)
      if not open() then hs.alert.show("Brief ready: " .. ((person.name or "") ~= "" and person.name or "your guest"), 3) end
    else
      tell(nil, ok and type(d) == "table" and type(d.error) == "string" and d.error
        or "Couldn't look them up this time. Try again in a minute.")
    end
  end, { HERE .. "/meeting_person.py", file, table.unpack(extra) })
  M.lookTasks[id]:start()
end

local OVERLAY_HTML = [==[
<!doctype html><meta charset="utf-8">
<style>
/* Earshot's printed look, the same as All my calls and the review page (meeting_history.py): cream card stock,
   matchbook red and blue ink, Italiana capitals. Every colour is a variable, so this window follows those pages. */
@font-face { font-family: Italiana; src: url("fonts/Italiana-Regular.ttf"); }
:root { --paper: #F2E8D5; --card: #FBF6EC; --ink: #2B2326; --soft: #6E6264; --line: #DDCFB6;
  --red: #C2281C; --redbg: #F6DDD5; --blue: #557BA6; --bluebg: #E2E9F1; --btn: #F1E6D1; --hover: #FFFBF3;
  --display: "Italiana", "Didot", "Bodoni 72", Georgia, serif;
  --text: "Helvetica Neue", -apple-system, BlinkMacSystemFont, Helvetica, Arial, sans-serif; color-scheme: light;
  --grain: url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='260' height='260'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.8' numOctaves='3' stitchTiles='stitch'/><feColorMatrix values='0 0 0 0 .34 0 0 0 0 .26 0 0 0 0 .15 0 0 0 .1 0'/></filter><rect width='100%' height='100%' filter='url(%23n)'/></svg>"),
    radial-gradient(1000px 600px at 12% 8%, rgba(255,250,238,.55), transparent 70%); }
* { box-sizing: border-box; }
html, body { margin: 0; height: 100%; background: var(--paper); font: 16px/1.5 var(--text); color: var(--ink); }
#veil { position: fixed; inset: 0; background: rgba(43,35,38,.38); opacity: 0; transition: opacity .3s; }
/* 14 Dec 2026, her: "it can't just sit on top of the screen ... obscuring the video call that I'm on". The page is now its own
   window (move it, resize it, Cmd-Tab away), so the card fills the window instead of floating over a dimmed screen. */
#box { position: fixed; inset: 44px 0 0 0; opacity: 0; transition: opacity .25s;
  background-color: var(--paper);
  background-image: var(--grain);
  display: grid; grid-template-columns: minmax(230px, 21%) 1fr; overflow: hidden; }
body.in #box { opacity: 1; }
.k { font: 600 12px/1.3 var(--text); letter-spacing: .1em; text-transform: uppercase; color: var(--blue); }
#left { border-right: 2px solid var(--line); padding: 26px 18px 18px; display: flex; flex-direction: column; min-height: 0; }
#left h1 { font: 400 clamp(28px, 2.3vw, 38px)/1.02 var(--display); text-transform: uppercase; color: var(--red); margin: 8px 0 4px; }
#left .hint { color: var(--soft); font-size: 13.5px; margin: 6px 0 12px; }
/* the day on show, with arrows to step through the next two weeks (15 Dec 2026) */
.day { display: flex; align-items: center; gap: 8px; }
.day .k { flex: 0 1 auto; }
.arr { width: 30px; height: 30px; padding: 0; border-radius: 99px; background: var(--btn); color: var(--red); border: 1px solid var(--line);
  font: 600 20px/1 var(--text); display: inline-flex; align-items: center; justify-content: center; padding-bottom: 2px; }
.arr:hover { background: var(--hover); border-color: var(--red); filter: none; }
#rows { flex: 1; overflow-y: auto; margin: 0 -8px; padding: 0 8px; display: flex; flex-direction: column; gap: 8px; }
.r { display: grid; grid-template-columns: 18px 1fr; gap: 8px; align-items: start; padding: 9px 10px; cursor: pointer;
  background: var(--card); border: 1px solid var(--line); border-radius: 12px; }
.r:hover { background: var(--hover); border-color: var(--red); } .r.on { border-color: var(--red); box-shadow: inset 4px 0 0 var(--red); }
.r input { width: 16px; height: 16px; margin: 3px 0 0; accent-color: var(--red); cursor: pointer; }
.r .t { font-size: 12.5px; color: var(--blue); } .r .n { font-size: 15px; font-weight: 600; line-height: 1.3; }
.r.off { background: transparent; } .r.off .n, .r.off .t { opacity: .5; }
.chip { font-size: 11px; font-weight: 600; letter-spacing: .06em; text-transform: uppercase; padding: 3px 9px;
  border-radius: 99px; white-space: nowrap; margin-top: 1px; }
.r .chip { grid-column: 2; justify-self: start; margin-top: -2px; } .chip.ready { color: var(--blue); background: var(--bluebg); } .chip.busy, .chip.bad { color: var(--red); background: var(--redbg); }
#left .foot { padding-top: 16px; border-top: 2px solid var(--line); display: flex; flex-direction: column; gap: 10px; }
button { font: 600 15px var(--text); cursor: pointer; color: var(--card); background: var(--red); border: 0; border-radius: 99px; padding: 12px 20px; }
button:hover { filter: brightness(1.08); }
button.ghost { background: var(--btn); color: var(--ink); border: 1px solid var(--line); padding: 8px 16px; font-weight: 500; }
button.ghost:hover { background: var(--hover); border-color: var(--red); filter: none; }
button:disabled { opacity: .45; cursor: default; filter: none; }
#right { padding: 0 40px 26px; overflow-y: auto; position: relative; }
/* 15 Dec 2026, her: "for call prep lets keep the top sticky nav please". The time, title, who it's with, their photos and
   the tabs stay at the top while the prep scrolls under them; once scrolled, the photos shrink so the prep keeps the room. */
.top { position: sticky; top: 0; z-index: 5; margin: 0 -40px; padding: 30px 40px 0; background-color: var(--paper);
  background-image: var(--grain); background-attachment: fixed; transition: box-shadow .2s; }
.top.stuck { box-shadow: 0 8px 14px -10px rgba(43,35,38,.25); }
.top.stuck .head { padding-bottom: 8px; }
.top.stuck .face img, .top.stuck .drop { width: 64px; height: 64px; font-size: 0; padding: 0; }
.top.stuck .faces .fc { width: auto; }
.top.stuck .face .from, .top.stuck .face .tiny, .top.stuck .faces .fn { display: none; }
/* 14 Dec 2026, her: "the title bar is transparent so it's difficult to drag around ... make it the same red". A solid red
   bar of its own: drag it to move the window, drag the corner to resize it. */
#bar { position: fixed; inset: 0 0 auto 0; height: 44px; z-index: 3; background: var(--red); color: var(--card);
  display: flex; align-items: center; gap: 14px; padding: 0 8px 0 18px; cursor: grab; -webkit-user-select: none; user-select: none; }
#bar .bt { flex: 0 1 auto; font: 600 13px/1 var(--text); letter-spacing: .12em; text-transform: uppercase; white-space: nowrap; }
#qbox { flex: 1; position: relative; max-width: 720px; margin: 0 auto; }
#q { width: 100%; height: 30px; border-radius: 99px; border: 0; padding: 0 16px; font: 14.5px var(--text); color: var(--ink);
  background: var(--card); outline: none; }
#q::placeholder { color: var(--soft); }
#found { position: absolute; top: 38px; left: 0; right: 0; max-height: 70vh; overflow-y: auto; background: var(--card); color: var(--ink);
  border: 1px solid var(--line); border-radius: 14px; box-shadow: 0 18px 40px -12px rgba(43,35,38,.35); padding: 6px; z-index: 40; }
#found .qr { padding: 10px 12px; border-radius: 10px; cursor: pointer; }
#found .qr.on, #found .qr:hover { background: var(--redbg); }
#found .qw { font: 600 12px/1.3 var(--text); letter-spacing: .08em; text-transform: uppercase; color: var(--blue); }
#found .qp { color: var(--soft); border: 1px solid var(--line); border-radius: 99px; padding: 0 7px; margin-left: 6px; font-size: 10.5px; }
#found .qt { font-size: 16px; font-weight: 600; margin-top: 2px; }
#found .qh { font-size: 13.5px; color: var(--soft); margin-top: 2px; }
#found .qn { padding: 14px; color: var(--soft); }
/* 14 Dec 2026, her: "collapse the TODAY'S CALLS panel to give even more room to the call I am on" */
body.slim #box { grid-template-columns: 1fr; } body.slim #left { display: none; }
#bar button { background: transparent; color: var(--card); border: 1.5px solid rgba(251,246,236,.75); padding: 6px 16px; font-size: 14px; }
#bar button:hover { background: var(--card); color: var(--red); filter: none; }
#bar #x { background: var(--card); color: var(--red); border-color: var(--card); }
#status { font-size: 14px; color: rgba(251,246,236,.85); white-space: nowrap; } #status.ok { color: var(--card); font-weight: 600; }
.rz { position: fixed; z-index: 4; }
.rz[data-e=n] { top: 0; left: 10px; right: 10px; height: 5px; cursor: ns-resize; }
.rz[data-e=s] { bottom: 0; left: 10px; right: 22px; height: 6px; cursor: ns-resize; }
.rz[data-e=e] { right: 0; top: 10px; bottom: 22px; width: 6px; cursor: ew-resize; }
.rz[data-e=w] { left: 0; top: 10px; bottom: 10px; width: 6px; cursor: ew-resize; }
.rz[data-e=nw] { left: 0; top: 0; width: 10px; height: 10px; cursor: nwse-resize; }
.rz[data-e=ne] { right: 0; top: 0; width: 10px; height: 10px; cursor: nesw-resize; }
.rz[data-e=sw] { left: 0; bottom: 0; width: 10px; height: 10px; cursor: nesw-resize; }
#grip { position: fixed; right: 0; bottom: 0; width: 22px; height: 22px; z-index: 3; cursor: nwse-resize;
  background: linear-gradient(135deg, transparent 50%, var(--line) 50%, var(--line) 60%, transparent 60%, transparent 70%, var(--line) 70%, var(--line) 80%, transparent 80%); }
#right h2 { font: 400 clamp(30px, 2.8vw, 44px)/1.05 var(--display); text-transform: uppercase; color: var(--red); margin: 8px 0 6px; }
#right .when { color: var(--soft); font-size: 15px; padding-bottom: 14px; border-bottom: 2px solid var(--line); }
#right .when .with { display: block; font: 34px/1.15 var(--display); color: var(--ink); letter-spacing: .02em; margin-top: 4px; }
label { display: block; margin: 18px 0 7px; }
input[type=text], textarea { width: 100%; font: 16px/1.5 var(--text); color: var(--ink); background: var(--card);
  border: 1px solid var(--line); border-radius: 12px; padding: 11px 14px; outline: none; transition: border-color .2s; }
input[type=text]:focus, textarea:focus { border-color: var(--red); }
input::placeholder, textarea::placeholder { color: #A89C93; }
textarea { resize: vertical; min-height: 52px; overflow-y: auto; }
#lk { margin-top: 8px; line-height: 2.2; } #lk a { margin-right: 8px; white-space: nowrap; }
#lk a { font-size: 14px; color: var(--blue); background: var(--bluebg); border-radius: 99px; padding: 4px 12px; cursor: pointer;
  text-decoration: none; max-width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
#lk a:hover { color: var(--card); background: var(--blue); }
.drafted { font-size: 13px; color: var(--soft); margin-top: 6px; }
/* practise next: the matchbook label box, as on All my calls */
.focus { margin-top: 20px; border: 3px solid var(--red); border-radius: 18px; padding: 14px 18px;
  font: 400 clamp(20px, 1.7vw, 26px)/1.1 var(--display); text-transform: uppercase; color: var(--red); }
.focus .k { color: var(--red); margin-bottom: 6px; }
.empty { color: var(--soft); margin-top: 30px; }
/* 15 Dec 2026, her: "i suspect we will need to add tabs". The call (goal, notes, ideas) and the people on it. */
#tabs { display: flex; gap: 6px; margin: 16px 0 0; border-bottom: 2px solid var(--line); }
#tabs button { background: transparent; color: var(--soft); border: 0; border-radius: 0; padding: 10px 18px 9px; margin-bottom: -2px;
  font: 600 13px/1 var(--text); letter-spacing: .1em; text-transform: uppercase; border-bottom: 3px solid transparent; }
#tabs button:hover { color: var(--red); filter: none; }
#tabs button.on { color: var(--red); border-bottom-color: var(--red); }
#tabs .n { display: inline-block; margin-left: 7px; min-width: 20px; padding: 2px 6px; border-radius: 99px; font-size: 11px;
  letter-spacing: 0; color: var(--blue); background: var(--bluebg); }
[hidden] { display: none !important; } #tabs .n:empty { display: none; }
.soft { color: var(--soft); }
.you { margin-top: 18px; background: var(--card); border: 1px solid var(--line); border-radius: 14px; padding: 12px 18px; }
.you summary { cursor: pointer; } .you summary span { color: var(--soft); font: 400 14px/1.4 var(--text); letter-spacing: 0;
  text-transform: none; margin-left: 8px; }
.you textarea { margin-top: 10px; }
.person { margin-top: 18px; background: var(--card); border: 1px solid var(--line); border-top: 4px solid var(--red);
  border-radius: 14px; padding: 16px 20px 18px; }
.head { display: flex; gap: 28px; align-items: flex-start; border-bottom: 2px solid var(--line); padding-bottom: 14px; }
.head .ht { flex: 1; min-width: 0; }
#right .head .when { border-bottom: 0; padding-bottom: 0; }
.faces { display: flex; gap: 18px; flex-wrap: wrap; justify-content: flex-end; }
.faces .fc { width: auto; }
/* 16 Dec 2026, her: move the call's name up "so I can have more space for questions". The title sits at the top, and
   the photo's source and Not them go to its left, so the header is only as tall as the photo. */
.face { display: grid; grid-template-columns: auto auto; grid-template-rows: auto 1fr auto auto; column-gap: 12px; justify-items: end; }
.face > img, .face > .drop { grid-column: 2; grid-row: 1 / span 4; }
.face > :not(img):not(.drop) { grid-column: 1; text-align: right; max-width: 130px; }
.face > .fn { grid-row: 1; margin-top: 0; } .face > .from { grid-row: 3; } .face > .tiny { grid-row: 4; }
.faces .fn { font-size: 14px; font-weight: 600; margin-top: 6px; line-height: 1.3; }
.faces .fn:empty { display: none; }
.face.over .drop, .person.over { border-color: var(--red); background: var(--hover); }
.face img { width: 132px; height: 132px; object-fit: cover; object-position: 50% 25%; border-radius: 12px; display: block;
  border: 1px solid var(--line); background: var(--btn); }
.face .from { font-size: 12.5px; color: var(--soft); margin-top: 6px; line-height: 1.3; overflow-wrap: anywhere; }
.face .from a { color: var(--blue); cursor: pointer; text-decoration: underline; }
.face .tiny { margin-top: 4px; padding: 3px 10px; font-size: 12.5px; }
.drop { width: 132px; height: 132px; border: 2px dashed var(--line); border-radius: 12px; display: flex; align-items: center;
  justify-content: center; text-align: center; padding: 12px; font-size: 13px; line-height: 1.35; color: var(--soft); cursor: text; }
.drop:focus { outline: none; border-color: var(--red); color: var(--red); }
.pin { display: grid; grid-template-columns: 1fr 1.5fr auto; gap: 14px; align-items: end; }
.pin .phint { grid-column: 1 / -1; }
.pin .phint .soft { color: var(--soft); text-transform: none; letter-spacing: 0; font-weight: 400; margin-left: 6px; }
.pin .phint textarea { width: 100%; min-height: 54px; resize: vertical; }
.pin label { margin: 0 0 6px; }
.pin .pb { display: flex; gap: 8px; }
.pin .x { padding: 8px 13px; }
.brief { margin-top: 14px; }
.chips { margin-top: 8px; line-height: 2.1; }
.chips span { margin-right: 6px; white-space: nowrap; font-size: 13.5px; color: var(--blue); background: var(--bluebg); border-radius: 99px; padding: 3px 11px; }
.src { margin-top: 8px; line-height: 1.9; } .src a { margin-right: 14px; }
.src a { font-size: 13px; color: var(--blue); cursor: pointer; text-decoration: underline; }
.unsure { margin-top: 14px; font-size: 14px; color: var(--red); background: var(--redbg); border-radius: 10px; padding: 8px 12px; }
.lookedat { font-size: 13px; color: var(--soft); }
/* the call tab at a glance (15 Dec 2026, E) */
.pcards { display: grid; gap: 14px; margin-top: 20px; }
.pc { background: var(--card); border: 1px solid var(--line); border-left: 5px solid var(--line); border-radius: 12px; padding: 12px 16px;
  cursor: pointer; display: flex; flex-direction: column; align-items: flex-start; gap: 3px; }
.pc:hover { border-color: var(--red); background: var(--hover); }
.pc b { font-size: 17px; font-weight: 600; } .pc > span:not(.chip) { font-size: 14px; color: var(--soft); } .pc .chip { margin-top: 6px; }
.pc.close { border-left-color: var(--red); } .pc.met { border-left-color: var(--blue); }
.pc.add { border-style: dashed; border-left-width: 1px; justify-content: center; }
.before { margin-top: 18px; background: var(--bluebg); border-radius: 12px; padding: 10px 16px; font-size: 15.5px; }
.before b { font-weight: 600; margin-right: 6px; }
#ideas { margin-top: 20px; background: var(--card); border: 1px solid var(--line); border-radius: 16px; padding: 22px 26px; }
#ideas ul { margin: 6px 0 0; padding: 0; list-style: none; }
#ideas li { padding: 8px 0; border-top: 1px solid var(--line); } #ideas li:first-child { border-top: 0; }
#ideas li .why { display: block; font-size: 13.5px; color: var(--soft); margin-top: 2px; }
.glance3 { display: grid; grid-template-columns: 1.1fr 1fr 1fr; gap: 0 32px; }
.glance3 .big, .gopen p, .gask p, .fb p { text-wrap: pretty; }
.glance3 .big { font: 400 clamp(22px, 1.8vw, 28px)/1.3 var(--display); margin: 8px 0 0; }
.ideabar { display: flex; align-items: center; gap: 20px; }
.glance3 + .ideabar { margin-top: 16px; padding-top: 14px; border-top: 1px solid var(--line); }
.ideabar span { flex: 1; font-size: 15px; color: var(--soft); } .ideabar b { color: var(--ink); font-weight: 600; margin-right: 6px; }
.ideabar button { white-space: nowrap; }
/* folded rows: a label, the first line of what's inside, and Open */
.folds { margin-top: 20px; border-top: 1px solid var(--line); }
.fhead { margin-top: 28px; } .fhead + .folds { margin-top: 8px; }
.fold { border-bottom: 1px solid var(--line); }
.fold > summary { list-style: none; display: flex; align-items: baseline; gap: 16px; padding: 12px 2px; cursor: pointer; }
.fold > summary::-webkit-details-marker { display: none; }
.fold > summary b { flex: none; width: 170px; font-weight: 600; font-size: 15px; }
.fold > summary .pv { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--soft); font-size: 15px; }
.fold > summary .go::after { content: 'Open \203A'; color: var(--blue); font-size: 14px; white-space: nowrap; }
.fold[open] > summary .go::after { content: 'Close'; } .fold[open] > summary .pv { visibility: hidden; }
.fold > summary:hover b { color: var(--red); }
.fb { display: grid; padding: 0 2px 16px 188px; font-size: 15.5px; }
.fb ul { margin: 0; padding: 0; list-style: none; } .fb li { padding: 7px 0; border-top: 1px solid var(--line); } .fb li:first-child { border-top: 0; }
#ideas li:has(.why), .fb li:has(.why) { display: grid; }
input.pk { width: 18px; height: 18px; accent-color: var(--red); cursor: pointer; margin: 3px 0 0; }
li.pq { display: grid !important; grid-template-columns: 22px 1fr; gap: 10px; align-items: start; }
li.pq .why { display: block; font-size: 13.5px; color: var(--soft); margin-top: 2px; }
.k .tick { text-transform: none; letter-spacing: 0; font-weight: 400; color: var(--soft); margin-left: 6px; }
.gask .q { position: relative; } .gask .q input.pk { position: absolute; top: 16px; right: 16px; }
.sheet-empty { font-size: 17px; color: var(--soft); margin: 18px 0 0; }
.own { margin-top: 28px; } .own label { margin: 0 0 7px; }
.ownrow { display: flex; gap: 10px; align-items: center; } .ownrow input { flex: 1; }
.ownrow select { font: 15px var(--text); color: var(--ink); background: var(--card); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; max-width: 260px; }
.sg li p .mine { font: 600 11px/1 var(--text); letter-spacing: .08em; text-transform: uppercase; color: var(--blue); background: var(--bluebg);
  border-radius: 99px; padding: 4px 9px; margin-left: 12px; vertical-align: middle; }
.sgoal { margin-top: 22px; font-size: 16px; color: var(--soft); } .sgoal .k { margin-right: 10px; }
.sg { margin-top: 26px; } .sg ol { list-style: none; margin: 8px 0 0; padding: 0; }
.sg li { display: grid; grid-template-columns: 18px 34px 1fr auto; gap: 12px; align-items: baseline; padding: 10px 0; border-top: 1px solid var(--line); }
.sg li b { font: 400 24px/1 var(--display); color: var(--red); }
.sg li p { margin: 0; font: 400 20px/1.35 var(--display); text-wrap: pretty; }
.sg li p .swhy { display: block; font: 14px/1.4 var(--text); color: var(--soft); margin-top: 4px; }
.gask .q .why { display: block; font-size: 13.5px; color: var(--soft); margin-top: 6px; }
.sg .sb { display: inline-flex; gap: 4px; opacity: .3; } .sg li:hover .sb { opacity: 1; }
.sg .sb button { padding: 3px 10px; } .sg .sb { grid-column: 4; grid-row: 1; }
.sg li .grip { grid-row: 1; cursor: grab; color: var(--soft); font-size: 18px; line-height: 1; opacity: .45; user-select: none; -webkit-user-select: none; }
.sg li:hover .grip { opacity: 1; } .sg li.dragging { opacity: .35; }
.sg li.drop-above { box-shadow: inset 0 3px 0 var(--red); } .sg li.drop-below { box-shadow: inset 0 -3px 0 var(--red); }
.sg li p[ondblclick] { cursor: text; }
.sedit { display: grid; gap: 8px; grid-column: 3 / 5; grid-row: 1; } .sedit textarea, .sedit input { width: 100%; box-sizing: border-box; border: 1px solid var(--red); border-radius: 10px;
  background: var(--card); color: var(--ink); padding: 8px 12px; }
.sedit textarea { font: 400 20px/1.35 var(--display); resize: none; overflow: hidden; } .sedit input { font: 14px/1.4 var(--text); }
.sedit .srow { display: flex; gap: 8px; }
.sg li .sans { grid-column: 3 / 5; grid-row: 2; width: 100%; box-sizing: border-box; font: 15px/1.45 var(--text); color: var(--ink); background: var(--card);
  border: 1px solid var(--line); border-radius: 10px; padding: 8px 12px; resize: none; overflow: hidden; margin-top: -2px; }
.sg li .sans:focus { border-color: var(--red); outline: none; }
a.lnk { font-size: 13px; color: var(--blue); cursor: pointer; text-decoration: none; border-bottom: 1px solid var(--bluebg); white-space: nowrap; margin-left: 4px; }
a.lnk:hover { color: var(--red); border-color: var(--red); }
.fb li .why { display: block; font-size: 13.5px; color: var(--soft); margin-top: 2px; }
.fb .k { margin-top: 14px; } .fb p { margin: 0; } .fb label { margin: 0; }
/* each person's cheat sheet (15 Dec 2026, A); about 20% smaller on 16 Dec, her: "too much precious screen real estate" */
.ghero { display: grid; grid-template-columns: minmax(280px, 1fr) 1.6fr; gap: 20px; align-items: center; }
.ghero.solo { grid-template-columns: 1fr; }
.gname { font: 400 clamp(28px, 2.25vw, 38px)/1.05 var(--display); }
.gline { font-size: 15px; margin-top: 5px; } .grole { font-size: 13px; color: var(--soft); margin-top: 2px; }
.gtags { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin-top: 9px; }
.gacts { display: inline-flex; gap: 6px; margin-left: auto; } .gacts button { padding: 5px 13px; font-size: 13px; }
.chip { display: inline-block; border-radius: 99px; padding: 5px 12px; font: 600 11.5px/1.2 var(--text); letter-spacing: .08em; text-transform: uppercase; }
.chip.close { background: var(--redbg); color: var(--red); } .chip.met { background: var(--bluebg); color: var(--blue); }
.chip.new { background: var(--btn); color: var(--soft); } .chip.warn { background: #F5E6C8; color: #A86B12; }
.gfacts { display: grid; gap: 11px; }
.fact { background: var(--paper); border-radius: 12px; padding: 10px 14px; }
.fact b { display: block; font: 400 clamp(24px, 2.1vw, 35px)/1 var(--display); color: var(--red); }
.fact span { display: block; margin-top: 5px; font-size: 13px; }
.gopen { margin-top: 22px; border-left: 5px solid var(--red); padding: 2px 0 2px 20px; } .gopen .k { color: var(--red); }
.gopen p { margin: 6px 0 0; font: 400 clamp(22px, 1.9vw, 30px)/1.3 var(--display); }
.gask { display: grid; gap: 14px; margin-top: 18px; }
.gask .q { border: 1px solid var(--line); border-radius: 14px; padding: 14px 18px; }
.gask i { font: normal 400 30px/1 var(--display); color: var(--blue); }
.gask p { margin: 6px 0 0; font-size: 17px; font-weight: 600; line-height: 1.35; }
.pedit { border-bottom: 0; } .pedit .pin { padding: 4px 0 10px; }
.held { margin-top: 18px; display: flex; align-items: center; gap: 16px; justify-content: space-between; background: var(--bluebg);
  border: 1px solid var(--blue); border-radius: 14px; padding: 12px 16px 12px 18px; }
.held b { font-weight: 600; } .held button { white-space: nowrap; }
/* a narrower window (dragged smaller, or beside a video call): one column */
@media (max-width: 1100px) { .pin { grid-template-columns: 1fr 1fr; } .ghero { grid-template-columns: 1fr; }
  .glance3 { grid-template-columns: 1fr; gap: 18px; } .fb { padding-left: 2px; } }
@media (max-width: 760px) { #box { grid-template-columns: 1fr; grid-template-rows: auto 1fr; } #left { border-right: 0;
  border-bottom: 2px solid var(--line); max-height: 40vh; } }
</style>
<div id="box">
  <div id="left">
    <div class="day"><button class="arr" id="prev" onclick="go(-1)" title="The day before">&#8249;</button><div class="k" id="date"></div><button class="arr" id="next" onclick="go(1)" title="The next day">&#8250;</button></div><h1 id="dayt">Today's calls</h1>
    <p class="hint" id="lhint">Tick the real calls. Earshot drafts a goal, an opener and questions for each, from your learnings.</p>
    <div id="rows"></div>
    <div class="foot"><button id="go" onclick="draft()">Draft prep</button></div>
  </div>
  <div id="right"><div id="pane"></div></div>
</div>
<div id="bar"><button id="tg" onclick="slim()">&#9666; Hide today's calls</button><span class="bt">Prep today's calls</span><div id="qbox"><input id="q" type="search" autocomplete="off" spellcheck="false" placeholder="Search calls: names, titles, companies, separated by commas"><div id="found" hidden></div></div><span id="status">Saves as you type</span><button id="x" onclick="done()">Done</button></div>
<div id="grip" title="Drag to resize"></div>
<div class="rz" data-e="n"></div><div class="rz" data-e="s"></div><div class="rz" data-e="e"></div><div class="rz" data-e="w"></div>
<div class="rz" data-e="nw"></div><div class="rz" data-e="ne"></div><div class="rz" data-e="sw"></div>
<script>
const post = m => window.webkit.messageHandlers.prep.postMessage(m);
document.addEventListener('mousedown', e => {                    // the red bar moves the window, the corner resizes it
  if(e.button !== 0) return;
  const rz = e.target.closest('.rz');
  if(rz) { e.preventDefault(); post({drag: 'size', edge: rz.dataset.e}) }
  else if(e.target.closest('#grip')) { e.preventDefault(); post({drag: 'size', edge: 'se'}) }
  else if(e.target.closest('#bar') && !e.target.closest('button') && !e.target.closest('#qbox')) { e.preventDefault(); post({drag: 'move'}) }
});
const $ = id => document.getElementById(id);
const esc = s => String(s ?? '').replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]);
let C = [], cur = 0, busy = {}, timer = null, waiting = null;
function flush(){ clearTimeout(timer); timer = null; if(waiting){ post(waiting); waiting = null; saved() }
  if(pwaiting || ytimer) pflush() }
function saved(){ const t = new Date().toLocaleTimeString([], {hour: 'numeric', minute: '2-digit'});
  $('status').textContent = 'Saved ' + t; $('status').className = 'ok' }
function done(){ flush(); document.body.classList.remove('in'); setTimeout(() => post({close: true}), 260) }
function chip(c, i){
  if(busy[i] === 'busy') return '<span class="chip busy">Drafting…</span>';
  if(busy[i] === 'bad') return '<span class="chip bad">Try again</span>';
  if(c.prep && c.prep.ideas) return '<span class="chip ready">Ready</span>';
  if(c.prep && c.prep.goal) return '<span class="chip ready">Goal set</span>';
  return '';
}
function rows(){
  $('rows').innerHTML = C.map((c, i) => `<div class="r${i === cur ? ' on' : ''}${c.tick ? '' : ' off'}" onclick="pick(${i})">
    <input type="checkbox" ${c.tick ? 'checked' : ''} onclick="event.stopPropagation(); tick(${i}, this.checked)">
    <div><div class="t">${esc(c.time)}</div><div class="n">${esc(c.title)}</div></div>${chip(c, i)}</div>`).join('')
    || `<p class="empty">${NAV.day < 0 ? 'Nothing prepped this day.' : NAV.day ? 'Nothing on your calendar this day.' : 'Nothing on your calendar today.'}</p>`;
  const n = todo().length, ticked = C.filter(c => c.tick).length, going = Object.values(busy).includes('busy');
  $('go').disabled = !n || going;
  $('go').textContent = going ? 'Drafting…' : n ? `Draft prep for ${n} ${n === 1 ? 'call' : 'calls'}` : ticked ? 'Your ticked calls are ready' : 'Tick a call to draft its prep';
}
function tick(i, v){ C[i].tick = v; post({tick: i, on: v}); if(v) pick(i); else rows() }
function pick(i){ flush(); cur = i; rows(); pane() }
function list(a){ return (a || []).map(x => typeof x === 'string' ? `<li>${esc(x)}</li>` : `<li><span>${esc(x.point)}${ln(x.link)}</span><span class="why">${esc(x.why)}</span></li>`).join('') }
// 15 Dec 2026, her: "the AI should also provide links where it can". A small link after the line, to the page that shows
// it (only addresses the search found, About you or the call held: the Python side drops any other). Opens in the browser.
function ln(u){ u = String(u || '').trim(); if(!/^https?:\/\/[^\s<>"]+$/.test(u)) return '';
  let h = u; try { h = new URL(u).hostname.replace(/^www\./, '') } catch(e){}
  return ` <a class="lnk" data-u="${esc(u)}" title="${esc(u)}">${esc(h)}&nbsp;&#8599;</a>` }
document.addEventListener('click', e => { const a = e.target.closest && e.target.closest('a[data-u]'); if(a){ e.preventDefault(); post({open: a.dataset.u}) } });
function pane(){
  const c = C[cur];
  if(!c){ $('pane').innerHTML = '<p class="empty">Pick a call on the left.</p>'; return }
  const p = c.prep || {}, I = p.ideas;
  const drafted = I && p.goal && p.goal === I.goal ? '<div class="drafted">Drafted by Claude. Change it to your own words.</div>' : '';
  $('pane').innerHTML = `<div class="top" id="top"><div class="head"><div class="ht"><div class="k">${esc(c.time)}</div><h2>${esc(c.title)}</h2><div class="when" id="cwho">${whoLine(c)}</div></div>
    <div class="faces" id="faces">${faces(c)}</div></div>
    <div id="tabs"><button id="tb-call" onclick="show('call')">The call</button><button id="tb-people" onclick="show('people')"><span id="ptab">${esc(tabName(c))}</span><span class="n" id="pn"></span></button><button id="tb-sheet" onclick="show('sheet')">Cheat sheet<span class="n" id="sn">${picks(c).length || ''}</span></button></div></div>
    <div id="t-people">${peoplePane(c)}</div>
    <div id="t-sheet">${sheetPane(c)}</div>
    <div id="t-call">${(c.held || []).map((h, n) => `<div class="held"><span>You prepped a hold: <b>${esc(h.title)}</b>${h.when ? ', ' + esc(h.when) : ''}. Bring its goal, notes, people and ideas here?</span><button class="ghost" onclick="bring(${n})">Bring that prep here</button></div>`).join('')}
    ${p.from_hold ? `<div class="drafted">Prep brought over from ${esc(p.from_hold)}. You can delete the hold from your calendar.</div>` : ''}
    ${C.focus ? `<div class="focus"><div class="k">Your focus right now</div>${esc(C.focus)}</div>` : ''}
    ${pcards(c)}
    ${I && I.from_before ? `<div class="before"><b>From last time</b> ${esc(I.from_before)}</div>` : ''}
    <div id="ideas">${I ? `<div class="glance3">
      <div><div class="k">Open with</div><p class="big">${esc(I.opener)}</p></div>
      <div><div class="k">Ask <span class="tick">tick to use</span></div><ul>${li(I.questions, (q, n) => { const why = (I.question_notes || [])[n] || '';
        return `<li class="pq">${pk(q, '', why)}<span><span>${esc(q)}</span>${why ? `<span class="why">${esc(why)}</span>` : ''}</span></li>` })}</ul></div>
      <div><div class="k">Have ready</div><ul>${list(I.touch_on)}</ul></div></div>` : ''}
      <div class="ideabar"><span>${I ? (I.watch_for ? `<b>Watch for</b> ${esc(I.watch_for)}` : '') : 'No ideas yet. Claude drafts an opener, questions and what to have ready, from your goal, your notes and the people on the call.'}</span>
      <button class="ghost" onclick="one()" ${busy[cur] === 'busy' ? 'disabled' : ''}>${busy[cur] === 'busy' ? 'Drafting… about 20 seconds' : I ? 'Get fresh ideas' : 'Get ideas for this call'}</button></div>
    </div>
    <div class="k fhead">What Claude works from</div>
    <div class="folds">
      ${callFold(c, 'goal', 'Your goal', p.goal, `<textarea id="g" rows="2" maxlength="2000" placeholder="e.g. find out what their team needs and whether there's paid work">${esc(p.goal)}</textarea>${drafted}`)}
      ${callFold(c, 'about', "What it's about", p.about, `<textarea id="a" rows="3" maxlength="4000">${esc(p.about)}</textarea>`)}
      ${callFold(c, 'notes', 'Your notes', p.notes, `<textarea id="nt" rows="4" maxlength="8000">${esc(p.notes)}</textarea>`)}
      ${callFold(c, 'links', 'Links', urls(p.links).map(x => x.replace(/^https?:\/\/(www\.)?/, '')).join(' · '), `<div class="soft" style="font-size:13.5px;margin-bottom:6px">The meeting, their site, a doc. One per line.</div><textarea id="ln" rows="2" maxlength="4000" placeholder="https://">${esc(p.links)}</textarea><div id="lk"></div>`)}
    </div></div>`;
  ['g', 'a', 'nt', 'ln'].forEach(id => { grow($(id)); $(id).addEventListener('input', () => { grow($(id)); save();
    const d = $(id).closest('details'), v = $(id).value.trim().replace(/\s+/g, ' ');   // the folded row's first line follows what's typed
    if(d) d.querySelector('.pv').innerHTML = !v ? '<span class="soft">Nothing yet</span>'
      : esc(id === 'ln' ? urls(v).map(x => x.replace(/^https?:\/\/(www\.)?/, '')).join(' · ') : v) }) });
  links(); show(tab); peopleWire();
}
// ---- the People tab (15 Dec 2026). Her: "put in linkedin and name and claude would do a search for that person,
// referencing the purpose of the meeting ... colleagues in common, interests in common ... questions I can ask".
let tab = 'call', looking = {}, lookErr = {}, ptimer = null, pwaiting = null, aboutYou = '', ytimer = null;
function show(t){ tab = t; if(t === 'call' && $('pcards') && C[cur]) $('pcards').outerHTML = pcards(C[cur]);
  ['call', 'people', 'sheet'].forEach(x => { const on = x === t;
  if($('t-' + x)) $('t-' + x).hidden = !on; if($('tb-' + x)) $('tb-' + x).className = on ? 'on' : '' });
  if(t === 'people') document.querySelectorAll('#t-people textarea').forEach(grow); if(t === 'sheet') growAns() }
function growAns(){ document.querySelectorAll('#t-sheet textarea.sans').forEach(el => { if(el.offsetParent) grow(el) }) }
const newId = () => Math.random().toString(36).slice(2, 10) + Date.now().toString(36).slice(-4);
function people(c){ c = c || C[cur]; if(!c) return []; c.prep = c.prep || {};
  if(!Array.isArray(c.prep.people)) c.prep.people = (c.invite || []).map(x => ({id: newId(), name: x.name || '', linkedin: '', hint: x.hint || ''}));
  return c.prep.people }
// 15 Dec 2026, her: "Person's name should show up here. It shouldn't just say people. It should say in larger letters
// her name or his name." The names typed on the People tab lead, under the call's title and on the tab itself.
function named(c){ return people(c).map(p => (p.name || '').trim()).filter(Boolean) }
function whoLine(c){ const N = named(c);
  return N.length ? `<span class="with">With ${esc(N.length > 1 ? N.slice(0, -1).join(', ') + ' and ' + N[N.length - 1] : N[0])}</span>` : esc(c.who) }
function tabName(c){ const N = named(c);
  return !N.length ? 'People' : N.length === 1 ? N[0] : N.length === 2 ? N.join(' & ') : `${N[0]} + ${N.length - 1} more` }
function count(){ const c = C[cur], n = people().filter(p => (p.name || p.linkedin || '').trim()).length;
  if($('pn')) $('pn').textContent = n && !named(c).length ? n : '';
  if($('ptab')) $('ptab').textContent = tabName(c); if($('cwho')) $('cwho').innerHTML = whoLine(c);
  people(c).forEach(p => { if($('fn-' + p.id)) $('fn-' + p.id).textContent = (p.name || '').trim() }) }
function peoplePane(c){
  const P = people(c);
  return `<details class="you"${aboutYou.trim() ? '' : ' open'}><summary class="k">About you<span>Claude compares each person with this, for every call. Your roles, companies, years, shows, school, interests.</span></summary>
    <textarea id="me" rows="5" maxlength="6000" placeholder="e.g. Producer, 20 years in animation. Studio A 2008-2012 (Show One), Studio B 2015-2017. School. Interests.">${esc(aboutYou)}</textarea></details>
    <div id="plist">${P.map(card).join('')}</div>
    <div style="margin-top:16px"><button class="ghost" onclick="addPerson()">+ Add a person</button></div>`;
}
function face(p){ const F = p.photo || {};
  const fn = people().length > 1 ? `<div class="fn" id="fn-${p.id}">${esc((p.name || '').trim())}</div>` : '';
  if(F.src){ let from = 'Your photo'; try { if(F.by !== 'you') from = F.page ? 'From ' + new URL(F.page).hostname.replace(/^www\./, '') : 'From the search' } catch(e){}
    return `<img src="${F.src}" alt="">${fn}
      <div class="from">${F.page && F.by !== 'you' ? `<a onclick="openPhoto('${p.id}')">${esc(from)}</a>` : esc(from)}</div>
      <button class="ghost tiny" onclick="nophoto('${p.id}')">${F.by === 'you' ? 'Remove' : 'Not them'}</button>` }
  return `<div class="drop" tabindex="0" title="Click here, then paste (Cmd-V), or drag a picture in">Drop or paste a photo</div>${fn}` }
// 15 Dec 2026, her: the brief "doesn't pass the squint test". Once someone is looked up, their card leads with the cheat
// sheet (who, three numbers, the line to open with, three questions) and the rest folds into rows. Name, LinkedIn and
// what helps find them fold away too, under the brief.
function pin(p, buttons){
  return `<div class="pin">
    <div><label class="k">Name</label><input type="text" data-id="${p.id}" data-f="name" maxlength="120" value="${esc(p.name)}" placeholder="Their full name"></div>
    <div><label class="k">LinkedIn</label><input type="text" data-id="${p.id}" data-f="linkedin" maxlength="300" value="${esc(p.linkedin)}" placeholder="https://www.linkedin.com/in/…"></div>
    ${buttons ? `<div class="pb">${acts(p)}</div>` : '<div></div>'}
    <div class="phint"><label class="k">Anything that helps find them <span class="soft">as much as you like</span></label><textarea data-id="${p.id}" data-f="hint" maxlength="4000" rows="2" placeholder="Company, role, city, shows or products they worked on, what their LinkedIn says, who introduced you…">${esc(p.hint)}</textarea></div>
    </div>` }
function acts(p){ return `<button id="lb-${p.id}" class="${p.look ? 'ghost' : ''}" onclick="look('${p.id}')" ${looking[p.id] ? 'disabled' : ''}>${looking[p.id] ? 'Looking…' : p.look ? 'Look again' : 'Look them up'}</button>
      <button class="ghost x" title="Take them off this call" onclick="drop('${p.id}')">&times;</button>` }
function card(p){
  const done = p.look && p.look.brief && !looking[p.id];
  return done ? `<div class="person" id="p-${p.id}"><div class="brief" id="b-${p.id}">${brief(p)}</div>
      <details class="fold pedit" data-k="${p.id}:edit"${openF[p.id + ':edit'] ? ' open' : ''}><summary><b>Who this is</b><span class="pv">Name, LinkedIn and what helps find them</span><span class="go"></span></summary>${pin(p, false)}</details></div>`
    : `<div class="person" id="p-${p.id}">${pin(p, true)}<div class="brief" id="b-${p.id}">${brief(p)}</div></div>`;
}
// 15 Dec 2026, her: "lets put the pic here", beside the call's title, top right: each person's photo, named when
// there's more than one, so their faces are the first thing you see on either tab.
function faces(c){ const P = people(c);
  return P.map(p => `<div class="fc"><div class="face" id="f-${p.id}" data-id="${p.id}">${face(p)}</div></div>`).join('') }
function refreshFaces(){ if($('faces')){ $('faces').innerHTML = faces(C[cur]); photoWire() } }
function nophoto(id){ const p = people().find(x => x.id === id); if(!p || !p.photo) return;
  const was = p.photo; p.photo = was.by === 'you' ? null : {no: was.src};
  post(was.by === 'you' ? {photo: cur, id: id} : {photo: cur, id: id, no: was.src}); $('f-' + id).innerHTML = face(p) }
// a picture from the clipboard or a drag, shrunk to 360 pixels on its longest side, as a JPEG
function takePhoto(id, file){ if(!file || !/^image\//.test(file.type)) return; const p = people().find(x => x.id === id); if(!p) return;
  const r = new FileReader(); r.onload = () => { const img = new Image(); img.onload = () => {
    const k = Math.min(1, 360 / Math.max(img.width, img.height)), c = document.createElement('canvas');
    c.width = Math.round(img.width * k); c.height = Math.round(img.height * k); c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
    let src = c.toDataURL('image/jpeg', .82); if(src.length > 200000) src = c.toDataURL('image/jpeg', .6);
    p.photo = {src: src, by: 'you'}; post({photo: cur, id: id, src: src}); $('f-' + id).innerHTML = face(p) }; img.src = r.result };
  r.readAsDataURL(file) }
function photoWire(){
  document.querySelectorAll('#t-people .person, #faces .face').forEach(el => { if(el._wired) return; el._wired = true; const id = el.dataset.id || el.id.slice(2);
    el.addEventListener('dragover', e => { e.preventDefault(); el.classList.add('over') });
    el.addEventListener('dragleave', () => el.classList.remove('over'));
    el.addEventListener('drop', e => { e.preventDefault(); el.classList.remove('over');
      takePhoto(id, [...(e.dataTransfer.files || [])].find(f => /^image\//.test(f.type))) });
    el.addEventListener('paste', e => { if(e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA') return;
      const it = [...(e.clipboardData.items || [])].find(x => /^image\//.test(x.type));
      if(it){ e.preventDefault(); takePhoto(id, it.getAsFile()) } }) }) }
function li(a, f){ return (a || []).map(f).join('') }
let openF = {};                                     // which folded rows are open, by person or call, across redraws
document.addEventListener('toggle', e => { const d = e.target; if(!d.dataset || !d.dataset.k) return;
  openF[d.dataset.k] = d.open; if(d.open) d.querySelectorAll('textarea').forEach(grow) }, true);
function fold(k, label, pv, body){ return `<details class="fold" data-k="${esc(k)}"${openF[k] ? ' open' : ''}><summary><b>${label}</b><span class="pv">${pv}</span><span class="go"></span></summary><div class="fb">${body}</div></details>` }
const KNEW = {'worked closely': ['close', "You've worked together"], 'likely crossed paths': ['met', "You've likely crossed paths"],
  'probably never met': ['new', 'Probably a first meeting']};
function chip(k){ if(!k || !k.level) return ''; const L = KNEW[k.level] || ['new', k.level]; return `<span class="chip ${L[0]}">${esc(L[1])}</span>` }
// the note for one of a person's three questions, from the full list when the same question is there
function whyOf(B, q){ const x = (B.questions || []).find(y => y.q === q); return x ? x.why : '' }
// a lookup from before the cheat sheet (no glance): the parts it can be made from
function glance(L){ const B = L.brief || {}, F = L.found || {};
  return B.glance || {who: '', facts: [], opener: '', ask: (B.questions || []).slice(0, 3).map(x => x.q)} }
function brief(p){
  if(looking[p.id]) return `<p class="soft">Searching the web for ${esc(p.name || 'them')}, then comparing what it finds with About you and this call. About a minute or two. You can keep working.</p>`;
  const L = p.look; if(!L || !L.brief) return lookErr[p.id] ? `<p class="unsure">${esc(lookErr[p.id])}</p>` : `<p class="soft">Add their name and LinkedIn, then Look them up. Claude searches the web for who they are, then compares it with About you and what this call is for.</p>`;
  const F = L.found || {}, B = L.brief, G = glance(L), k = p.id + ':', when = L.at ? new Date(L.at).toLocaleDateString([], {day: 'numeric', month: 'short'}) : '';
  const facts = (G.facts || []).slice(0, 3), ask = (G.ask || []).slice(0, 3), dot = a => a.map(esc).join(' · '), who = (p.name || F.name || '').trim();
  return `${lookErr[p.id] ? `<p class="unsure">${esc(lookErr[p.id])}</p>` : ''}
    <div class="ghero${facts.length ? '' : ' solo'}"><div class="gwho">
      <div class="gname">${esc((p.name || F.name || '').trim())}</div>
      ${G.who ? `<div class="gline">${esc(G.who)}</div>` : ''}
      <div class="grole">${esc([F.headline, F.location].filter(Boolean).join(' · '))}</div>
      <div class="gtags">${chip(B.know_them)}${F.identified === false ? '<span class="chip warn">Not sure it\'s them</span>' : ''}<span class="gacts">${acts(p)}</span></div>
    </div>${facts.length ? `<div class="gfacts" style="grid-template-columns:repeat(${facts.length},1fr)">${li(facts, x => `<div class="fact"><b>${esc(x.big)}</b><span>${esc(x.small)}</span></div>`)}</div>` : ''}</div>
    ${B.unsure || F.identified === false ? `<div class="unsure">${esc(B.unsure || F.confidence_note)}</div>` : ''}
    ${G.opener ? `<div class="gopen"><div class="k">Open with</div><p>${esc(G.opener)}</p></div>` : ''}
    ${ask.length ? `<div class="gask" style="grid-template-columns:repeat(${ask.length},1fr)">${li(ask, (x, n) => { const q = typeof x === 'string' ? x : x.q, why = typeof x === 'string' ? whyOf(B, x) : x.why;
      return `<div class="q">${pk(q, who, why)}<i>${n + 1}</i><p>${esc(q)}</p>${why ? `<span class="why">${esc(why)}</span>` : ''}</div>` })}</div>` : ''}
    <div class="folds">
    ${B.know_them && B.know_them.why ? fold(k + 'knew', 'How you know them', esc(B.know_them.why), `<p>${esc(B.know_them.why)}</p>`) : ''}
    ${fold(k + 'common', 'In common', (B.in_common || []).length ? dot(B.in_common.map(x => x.what)) : 'Nothing solid found',
        `<ul>${li(B.in_common, x => `<li><span>${esc(x.what)}${ln(x.link)}</span><span class="why">${esc(x.use_it)}</span></li>`) || '<li class="soft">Nothing solid found.</li>'}</ul>`)}
    ${(B.they_care_about || []).length ? fold(k + 'care', 'They care about', dot(B.they_care_about), `<ul>${li(B.they_care_about, x => `<li>${esc(x)}</li>`)}</ul>`) : ''}
    ${(B.questions || []).length ? fold(k + 'qs', 'All the questions', dot(B.questions.map(x => x.q)), `<ul>${li(B.questions, x => `<li class="pq">${pk(x.q, who, x.why)}<span><span>${esc(x.q)}</span><span class="why">${esc(x.why)}</span></span></li>`)}</ul>`) : ''}
    ${(B.bring || []).length ? fold(k + 'bring', 'Worth telling them', dot(B.bring), `<ul>${li(B.bring, x => `<li>${esc(x)}</li>`)}</ul>`) : ''}
    ${(B.they_may_ask || []).length ? fold(k + 'mayask', 'They may ask you', dot(B.they_may_ask.map(x => x.q)), `<ul>${li(B.they_may_ask, x => `<li class="pq">${pk(x.q, (who || 'They') + ' may ask you', x.answer)}<span><span>${esc(x.q)}</span><span class="why">${esc(x.answer)}</span></span></li>`)}</ul>`) : ''}
    ${(B.careful || []).length ? fold(k + 'careful', 'Careful with', dot(B.careful), `<ul>${li(B.careful, x => `<li>${esc(x)}</li>`)}</ul>`) : ''}
    ${(B.may_both_know || []).length ? fold(k + 'both', 'You may both know', dot(B.may_both_know.map(x => x.who)), `<ul>${li(B.may_both_know, x => `<li><span>${esc(x.who)}${ln(x.link)}</span><span class="why">${esc(x.why)}</span></li>`)}</ul>`) : ''}
    ${(F.career || []).length ? fold(k + 'path', 'Their path', dot(F.career.map(x => x.org + (x.years ? ' ' + x.years : ''))),
        `<ul>${li(F.career, x => `<li><span>${esc(x.org)}${x.years ? ' · ' + esc(x.years) : ''}${ln(x.url)}</span><span class="why">${esc([x.role, x.work].filter(Boolean).join('. '))}</span></li>`)}</ul>`) : ''}
    ${fold(k + 'more', 'More about them', esc(B.summary), `<p>${esc(B.summary)}</p>
        ${(F.interests || []).length ? `<div class="k">Interests</div><div class="chips">${li(F.interests, x => `<span>${esc(x)}</span>`)}</div>` : ''}
        ${(F.education || []).length ? `<div class="k">School</div><ul>${li(F.education, x => `<li>${esc(x)}</li>`)}</ul>` : ''}
        ${(F.recent || []).length ? `<div class="k">Lately</div><ul>${li(F.recent, x => `<li>${esc(x)}</li>`)}</ul>` : ''}`)}
    ${(F.sources || []).length ? fold(k + 'src', 'Sources', esc(`${(F.sources || []).length} page${(F.sources || []).length === 1 ? '' : 's'}${when ? ' · looked up ' + when : ''}`),
        `<div class="src">${li(F.sources, (x, n) => `<a title="${esc(x.url)}" onclick="openSrc('${p.id}', ${n})">${esc(x.title || x.url.replace(/^https?:\/\/(www\.)?/, '').slice(0, 40))}</a>`)}</div>`) : ''}
    </div>`;
}
// 15 Dec 2026, E: the call tab at a glance. Your goal is the headline, everyone on the call is a small card with how you
// know them (a click opens their cheat sheet), Claude's ideas sit in three columns, and about, notes and links fold away.
function callFold(c, key, label, text, body){ const t = String(text || '').trim().replace(/\s+/g, ' ');
  return fold((c.time || '') + '|' + (c.title || '') + ':' + key, label, t ? esc(t) : '<span class="soft">Nothing yet</span>', body) }
function pcards(c){ const P = people(c).filter(p => (p.name || p.linkedin || '').trim());
  const n = Math.min(P.length + 1, 4);
  return `<div class="pcards" id="pcards" style="grid-template-columns:repeat(${n},1fr)">${P.map(p => { const L = p.look || {}, F = L.found || {}, B = L.brief || {};
      const k = B.know_them && KNEW[B.know_them.level];
      return `<div class="pc ${k ? k[0] : ''}" onclick="toPerson('${p.id}')"><b>${esc((p.name || F.name || 'Someone').trim())}</b>
        <span>${esc(F.headline || (p.hint || '').slice(0, 80) || (looking[p.id] ? 'Looking them up…' : 'Not looked up yet'))}</span>
        ${chip(B.know_them)}</div>` }).join('')}
    <div class="pc add" onclick="show('people'); addPerson()"><b>+ Add a person</b><span>Their name and LinkedIn, for a cheat sheet on them</span></div></div>` }
function toPerson(id){ show('people'); const el = $('p-' + id); if(el) el.scrollIntoView({behavior: 'smooth', block: 'start'}) }
// ---- the Cheat sheet tab (15 Dec 2026). Her: "check boxes next to all the questions that then creates a cheat sheet
// and that cheat sheet can be the third tab". Every question (Claude's ideas for the call, each person's three and all
// their questions) has a tick box; the ticked ones gather here, by who they're for, in the order she ticked them.
function picks(c){ c = c || C[cur]; if(!c) return []; c.prep = c.prep || {}; if(!Array.isArray(c.prep.picks)) c.prep.picks = []; return c.prep.picks }
function picked(q){ return picks().some(x => x.q === q || x.from === q) }
function pk(q, who, why){ return `<input type="checkbox" class="pk" data-q="${esc(q)}" data-who="${esc(who)}" data-why="${esc(why || '')}"${picked(q) ? ' checked' : ''} title="Put it on your cheat sheet">` }
document.addEventListener('change', e => { const b = e.target; if(!b.classList || !b.classList.contains('pk')) return;
  const P = picks(), q = b.dataset.q, i = P.findIndex(x => x.q === q || x.from === q);
  if(b.checked && i < 0) P.push({q: q, who: b.dataset.who || '', why: b.dataset.why || ''}); if(!b.checked && i >= 0) P.splice(i, 1);
  syncPicks() });
function syncPicks(){ document.querySelectorAll('input.pk').forEach(x => x.checked = picked(x.dataset.q));
  post({picks: cur, list: picks()}); saved();
  if($('sn')) $('sn').textContent = picks().length || ''; if($('t-sheet')) $('t-sheet').innerHTML = sheetPane(C[cur]); growAns() }
function unpick(i){ picks().splice(i, 1); syncPicks() }
// 16 Dec 2026, her: the up and down arrows "just goes up one and then it pops back down" (after a move, the row under
// her mouse is the one that came down, so a second click puts it back). Now a grip to drag each question, within its list.
let dragI = null;
function sameList(a, b){ const P = picks(), c = C[cur]; return P[a] && P[b] && head(c, P[a].who) === head(c, P[b].who) }
function pickRow(e){ const li = e.target.closest && e.target.closest('#t-sheet li[id^="pick-"]'); return li ? [li, +li.id.slice(5)] : [null, -1] }
function dropMarks(){ document.querySelectorAll('#t-sheet .drop-above, #t-sheet .drop-below, #t-sheet .dragging').forEach(x => x.classList.remove('drop-above', 'drop-below', 'dragging')) }
document.addEventListener('mousedown', e => { const g = e.target.closest && e.target.closest('#t-sheet .grip'); if(g) g.closest('li').draggable = true });
document.addEventListener('dragstart', e => { const [li, i] = pickRow(e); if(!li || !li.draggable) return;
  dragI = i; li.classList.add('dragging'); e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', String(i)) });
document.addEventListener('dragover', e => { if(dragI === null) return; const [li, j] = pickRow(e); if(!li || !sameList(dragI, j)) return;
  e.preventDefault(); const r = li.getBoundingClientRect(), above = e.clientY < r.top + r.height / 2;
  document.querySelectorAll('#t-sheet .drop-above, #t-sheet .drop-below').forEach(x => x.classList.remove('drop-above', 'drop-below'));
  if(j !== dragI) li.classList.add(above ? 'drop-above' : 'drop-below') });
document.addEventListener('drop', e => { if(dragI === null) return; const [li, j] = pickRow(e); const i = dragI;
  if(!li || !sameList(i, j) || i === j){ return } e.preventDefault();
  const r = li.getBoundingClientRect(), above = e.clientY < r.top + r.height / 2, P = picks(), x = P.splice(i, 1)[0];
  let k = j > i ? j - 1 : j; if(!above) k++; P.splice(k, 0, x); dragI = null; dropMarks(); syncPicks() });
document.addEventListener('dragend', e => { dragI = null; dropMarks(); document.querySelectorAll('#t-sheet li[draggable="true"]').forEach(x => x.draggable = false) });
// 15 Dec 2026, her: "i should have the ability to type in my own questions too on the cheat sheet"
function ownBox(c){ const N = named(c);
  return `<div class="own"><label class="k" for="oq">Add your own question</label><div class="ownrow">
    <input type="text" id="oq" maxlength="300" placeholder="Type a question, then Return" onkeydown="if(event.key==='Enter'){event.preventDefault(); addOwn()}">
    ${N.length === 1 ? `<select id="ow" title="Which list"><option value="">You ask ${esc(first(N[0]))}</option><option value="${esc(N[0])} may ask you">${esc(first(N[0]))} may ask you</option></select>`
      : N.length ? `<select id="ow" title="Who it's for"><option value="">For the call</option>${N.map(n => `<option>${esc(n)}</option>`).join('')}</select>` : ''}
    <button onclick="addOwn()">Add</button></div></div>` }
function addOwn(){ const q = ($('oq').value || '').trim(); if(!q) return; const who = $('ow') ? $('ow').value : '';
  const P = picks(); if(!P.some(x => x.q === q)) P.push({q: q, who: who, own: true});
  syncPicks(); if($('ow')) $('ow').value = who; $('oq').focus() }
// a question ticked before notes came along with it: its note from the ideas or a brief, when the question is still there
function noteFor(c, q){ const p = c.prep || {}, I = p.ideas || {};
  const n = (I.questions || []).indexOf(q); if(n >= 0 && (I.question_notes || [])[n]) return I.question_notes[n];
  for(const x of (p.people || [])){ const B = ((x.look || {}).brief) || {};
    for(const y of (B.questions || [])) if(y.q === q) return y.why || '';
    for(const y of ((B.glance || {}).ask || [])) if(y && y.q === q) return y.why || '';
    for(const y of (B.they_may_ask || [])) if(y.q === q) return y.answer || '' }
  return '' }
// 16 Dec 2026: "for the call" should be questions you might ask, and the person's name questions they might ask you.
// With one person on the call: "You ask Sam", then "Sam may ask you". With several, by person as before.
function first(n){ return String(n || '').trim().split(/\s+/)[0] }
function head(c, who){ const N = named(c); who = who || '';
  const m = who.match(/^(.*) may ask you$/);
  if(N.length === 1) return m ? first(m[1]) + ' may ask you' : 'You ask ' + first(N[0]);
  return who || 'For the call' }
function sheetPane(c){ const P = picks(c), p = c.prep || {};
  P.forEach(x => { if(!x.why && !x.own && !x.from) x.why = noteFor(c, x.q) || undefined });
  if(!P.length) return ownBox(c) + `<p class="sheet-empty">Tick the questions you want to ask: in Ask on The call, and on each person's card. They gather here, ready to read during the call, with any you type above. The card beside a call shows them too.</p>`;
  const groups = []; P.forEach((x, i) => { const h = head(c, x.who); let g = groups.find(g => g.h === h);
    if(!g) groups.push(g = {h: h, theirs: / may ask you$/.test(x.who || ''), items: []}); g.items.push(i) });
  groups.sort((a, b) => a.theirs - b.theirs);                // what she asks first, then what they may ask her
  let n = 0;
  return `${p.goal ? `<div class="sgoal"><span class="k">Your goal</span>${esc(p.goal)}</div>` : ''}
    ${groups.map(g => `<div class="sg"><div class="k">${esc(g.h)}</div><ol>${g.items.map(i => `<li id="pick-${i}"><span class="grip" title="Drag to move">&#9776;</span><b>${++n}</b><p ondblclick="editPick(${i})" title="Double-click to edit">${esc(P[i].q)}${P[i].own ? '<span class="mine">yours</span>' : ''}${P[i].why ? `<span class="swhy">${g.theirs ? 'Suggested: ' : ''}${esc(P[i].why)}</span>` : ''}</p>
      ${g.theirs ? `<textarea class="sans" rows="2" maxlength="1500" placeholder="Your answer" oninput="ansPick(${i}, this)">${esc(P[i].answer || '')}</textarea>` : ''}
      <span class="sb"><button class="ghost tiny" title="Edit" onclick="editPick(${i})">&#9998;</button><button class="ghost tiny" title="Take it off" onclick="unpick(${i})">&times;</button></span></li>`).join('')}</ol></div>`).join('')}
    ${ownBox(c)}` }
// 16 Dec 2026, her: "give me the ability to edit the questions once they have been put onto the cheat sheet".
// The pencil (or a double-click) opens the question and its note for editing; Return saves, Escape puts it back.
function editPick(i){ const x = picks()[i], li = $('pick-' + i); if(!x || !li || li.querySelector('.sedit')) return;
  const p = li.querySelector('p'); const d = document.createElement('div'); d.className = 'sedit';
  d.innerHTML = `<textarea class="eq" rows="1" maxlength="300">${esc(x.q)}</textarea>
    <input class="ew" type="text" maxlength="300" placeholder="A note under it, if you want one" value="${esc(x.why || '')}">
    <span class="srow"><button onclick="savePick(${i})">Save</button><button class="ghost" onclick="syncPicks()">Cancel</button></span>`;
  p.replaceWith(d); li.querySelector('.sb').style.display = 'none';
  d.addEventListener('keydown', e => { if(e.key === 'Escape'){ e.preventDefault(); syncPicks() }
    if(e.key === 'Enter' && !e.shiftKey){ e.preventDefault(); savePick(i) } });
  const t = d.querySelector('.eq'); grow(t); t.addEventListener('input', () => grow(t)); t.focus(); t.setSelectionRange(t.value.length, t.value.length) }
function savePick(i){ const P = picks(), x = P[i], li = $('pick-' + i); if(!x || !li) return;
  const q = li.querySelector('.eq').value.replace(/\s+/g, ' ').trim(), w = li.querySelector('.ew').value.trim();
  if(q && !P.some((y, j) => j !== i && y.q === q)){ if(q !== x.q || w !== (x.why || '')){ x.from = x.from || x.q; x.q = q; x.why = w || undefined } }
  syncPicks() }
// 16 Dec 2026, her: for what they may ask, "a section right underneath it where I could put in my answer", smaller.
// It saves as she types, without redrawing the sheet, so the box keeps her cursor.
let ansTimer; function ansPick(i, el){ grow(el); const x = picks()[i]; if(!x) return; x.answer = el.value;
  clearTimeout(ansTimer); ansTimer = setTimeout(() => { post({picks: cur, list: picks()}); saved() }, 400) }
document.addEventListener('focusin', e => { if(e.target.classList && e.target.classList.contains('sans')) grow(e.target) });
function bring(n){ const h = (C[cur].held || [])[n]; if(!h) return; flush(); post({bring: cur, key: h.key}) }
function brought(i, prep, key, j){ C[i].prep = prep; C.forEach(c => c.held = (c.held || []).filter(h => h.key !== key));
  if(j >= 0 && C[j]) C[j].prep = {}; rows(); if(i === cur) pane() }
function openPhoto(id){ const p = people().find(x => x.id === id); if(p && p.photo && p.photo.page) post({open: p.photo.page}) }
function openSrc(id, n){ const p = people().find(x => x.id === id), s = p && p.look && p.look.found && (p.look.found.sources || [])[n]; if(s) post({open: s.url}) }
function peopleWire(){
  document.querySelectorAll('#t-people [data-id][data-f]').forEach(el => { if(el._wired) return; el._wired = true;
    if(el.tagName === 'TEXTAREA') grow(el);
    el.addEventListener('input', () => { if(el.tagName === 'TEXTAREA') grow(el);
      const p = people().find(x => x.id === el.dataset.id); if(p){ p[el.dataset.f] = el.value; savePeople(); count() } }) });
  if($('me')){ grow($('me')); $('me').addEventListener('input', () => { grow($('me')); aboutYou = $('me').value;
    $('status').textContent = 'Saving…'; $('status').className = ''; clearTimeout(ytimer);
    ytimer = setTimeout(() => { ytimer = null; post({aboutme: aboutYou}); saved() }, 600) }) }
  photoWire(); count();
}
function plain(){ return people().map(p => ({id: p.id, name: p.name, linkedin: p.linkedin, hint: p.hint})) }
function savePeople(){ pwaiting = {people: cur, list: plain()}; $('status').textContent = 'Saving…'; $('status').className = '';
  clearTimeout(ptimer); ptimer = setTimeout(pflush, 500) }
function pflush(){ clearTimeout(ptimer); ptimer = null; if(pwaiting){ post(pwaiting); pwaiting = null; saved() }
  if(ytimer){ clearTimeout(ytimer); ytimer = null; post({aboutme: aboutYou}) } }
function addPerson(){ const p = {id: newId(), name: '', linkedin: '', hint: ''}; people().push(p);
  $('plist').insertAdjacentHTML('beforeend', card(p)); refreshFaces(); peopleWire(); savePeople();
  const el = document.querySelector(`#p-${p.id} input`); if(el) el.focus() }
function drop(id){ const P = people(), i = P.findIndex(x => x.id === id); if(i < 0) return;
  P.splice(i, 1); const el = $('p-' + id); if(el) el.remove(); refreshFaces(); savePeople(); count() }
function look(id){ const p = people().find(x => x.id === id); if(!p) return;
  if(!(p.name || '').trim() && !/linkedin\.com\//i.test(p.linkedin || '')){ lookErr[id] = 'Add their name or their LinkedIn link first.'; redraw(id); return }
  pwaiting = {people: cur, list: plain()}; pflush(); flush();
  delete lookErr[id]; looking[id] = true; redraw(id); post({look: cur, id: id}) }
function redraw(id){ const p = people().find(x => x.id === id), el = $('p-' + id); if(!p || !el) return;
  const a = document.activeElement;                 // never rebuild a box she's typing in
  if(el.contains(a) && /INPUT|TEXTAREA/.test(a.tagName)){ if($('b-' + id)) $('b-' + id).innerHTML = brief(p) }
  else { el.outerHTML = card(p); peopleWire() }
  if(tab === 'call' && $('pcards')) $('pcards').outerHTML = pcards(C[cur]) }
function looked(i, id, result, err){ delete looking[id]; if(!C[i]) return;
  const p = people(C[i]).find(x => x.id === id);
  if(p){ if(result){ const ph = result.photo; delete result.photo; p.look = result; if(ph){ p.photo = ph; if($('f-' + id)) $('f-' + id).innerHTML = face(p) } }
    if(err) lookErr[id] = err; else delete lookErr[id] }
  if(i === cur){ redraw(id); count() } }
function grow(el){ const want = el._mine || 0; el.style.height = 'auto';
  el.style.height = Math.max(el.scrollHeight + 2, want) + 'px' }
document.addEventListener('mouseup', e => { const t = e.target; if(t.tagName === 'TEXTAREA') t._mine = t.offsetHeight });
function urls(t){ return (String(t || '').match(/https?:\/\/[^\s<>"]+/g) || []).map(u => u.replace(/[).,;]+$/, '')) }
function links(){ const u = urls($('ln') && $('ln').value); if(!$('lk')) return;
  $('lk').innerHTML = u.map((x, n) => `<a title="${esc(x)}" onclick="post({open: urls($('ln').value)[${n}]})">Open ${esc(x.replace(/^https?:\/\/(www\.)?/, '').slice(0, 48))}</a>`).join('') }
function fields(){ return {goal: $('g').value, about: $('a').value, notes: $('nt').value, links: $('ln').value} }
function save(){
  const c = C[cur], f = fields(); c.prep = Object.assign(c.prep || {}, f); links();
  waiting = Object.assign({save: cur}, f); $('status').textContent = 'Saving…'; $('status').className = '';
  clearTimeout(timer); timer = setTimeout(flush, 500);
}
function todo(){ return C.map((c, i) => c.tick && !(c.prep && c.prep.ideas) && busy[i] !== 'busy' ? i : -1).filter(i => i >= 0) }
function draft(){ const ids = todo(); ids.forEach(i => busy[i] = 'busy'); post({draft: ids}); rows(); pane() }
function one(){ flush(); if($('g')) post(Object.assign({save: cur}, fields())); busy[cur] = 'busy'; post({draft: [cur]}); rows(); pane() }
function drafted(i, prep, err){ busy[i] = err ? 'bad' : '';
  if(prep){ if(i === cur && $('g')){ flush(); const f = fields(); for(const k in f) if(f[k].trim()) prep[k] = f[k] }
    if(C[i].prep && Array.isArray(C[i].prep.people)) prep.people = C[i].prep.people;   // the page's list, with any brief it has
    C[i].prep = prep }
  rows(); if(i === cur) pane() }
function nope(ids){ ids.forEach(i => busy[i] = ''); rows(); pane() }
function slim(v, quiet){ if(v === undefined) v = !document.body.classList.contains('slim');
  document.body.classList.toggle('slim', v);
  $('tg').innerHTML = v ? 'Show today\'s calls &#9656;' : '&#9666; Hide today\'s calls';
  if(!quiet) post({slim: v}) }
let NAV = {day: 0, max: 13, title: "Today's calls"};
function go(n){ const d = n < 0 ? NAV.prev : NAV.next; if(d === undefined || d === null) return; flush(); post({day: d}) }
function load(calls, at, focus, date, slimmed, about, nav){ if(slimmed) slim(true, true); aboutYou = about || ''; busy = {};
  const R = $('right'); if(R && !R._stick){ R._stick = true;
    R.addEventListener('scroll', () => { const t = $('top'); if(!t) return;
      if(R.scrollTop > 60) t.classList.add('stuck'); else if(R.scrollTop < 8) t.classList.remove('stuck') }) }
  NAV = nav || NAV; $('dayt').textContent = NAV.title;
  if(!$('lhint').dataset.now) $('lhint').dataset.now = $('lhint').textContent;
  $('lhint').textContent = NAV.day < 0 ? 'Calls you prepped, with everything you prepped for them. The arrow skips days with none.' : $('lhint').dataset.now; $('prev').disabled = NAV.prev === undefined || NAV.prev === null; $('next').disabled = NAV.next === undefined || NAV.next === null;
  $('prev').title = NAV.prev === undefined || NAV.prev === null ? 'No earlier calls with prep' : 'The day before';
  document.querySelector('#bar .bt').textContent = (NAV.day < 0 ? 'Your prep for ' : 'Prep ') + NAV.title.charAt(0).toLowerCase() + NAV.title.slice(1); C = calls; C.focus = focus; cur = Math.max(0, at); $('date').textContent = date; rows(); pane();
  requestAnimationFrame(() => requestAnimationFrame(() => document.body.classList.add('in')));
  setTimeout(() => document.body.classList.add('in'), 80) }      // in case the frames don't come: never stay invisible
document.addEventListener('keydown', e => { if(e.key === 'Escape'){ if($('q').value || !$('found').hidden){ clearQ(); return } done() } });
// the search box: each comma-separated term is searched on its own, in every call with prep and every call on the calendar
let qtimer = null, qsel = 0, Q = [];
function clearQ(){ $('q').value = ''; $('found').hidden = true; Q = []; $('q').blur() }
$('q').addEventListener('input', () => { clearTimeout(qtimer); const v = $('q').value;
  if(!v.trim()){ $('found').hidden = true; return } qtimer = setTimeout(() => post({search: v}), 220) });
$('q').addEventListener('keydown', e => {
  if(e.key === 'ArrowDown' || e.key === 'ArrowUp'){ e.preventDefault(); if(!Q.length) return;
    qsel = (qsel + (e.key === 'ArrowDown' ? 1 : -1) + Q.length) % Q.length; drawQ() }
  if(e.key === 'Enter' && Q[qsel]) openQ(qsel) });
$('q').addEventListener('focus', () => { if(Q.length && $('q').value.trim()) $('found').hidden = false });
document.addEventListener('mousedown', e => { if(!$('qbox').contains(e.target)) $('found').hidden = true });
function found(q, list){ if(q !== $('q').value) return; Q = list || []; qsel = 0; drawQ(); $('found').hidden = false }
function drawQ(){
  $('found').innerHTML = Q.length ? Q.map((r, n) => `<div class="qr${n === qsel ? ' on' : ''}" onmousedown="openQ(${n})">
      <div class="qw">${esc(r.when)}${r.past ? ' <span class="qp">past</span>' : ''}</div><div class="qt">${esc(r.title)}</div>
      <div class="qh">${(r.hits || []).filter(h => h !== r.title).map(esc).join(' · ')}</div></div>`).join('')
    : '<div class="qn">No calls match. Try a first name, a company or part of a title.</div>';
  const on = $('found').querySelector('.on'); if(on) on.scrollIntoView({block: 'nearest'}) }
function openQ(n){ const r = Q[n]; if(!r) return; flush(); post({find: r.key}); clearQ() }
</script>]==]

local overlay
function M.closeOverlay() local o = overlay; overlay = nil; M.overlay = nil; if o then pcall(function() o:delete() end) end end

-- dry: return what the page would be loaded with, open nothing (for the checks).
function M.prepOverlay(focusEv, dry)
  local shown = focusEv and M.dayOf(focusEv) or 0                    -- the day on show
  local calls, list, at, loadJS
  local function build(day, focus)                                   -- that day's calls, for the page
    pcall(M.followMoves)
    local all, ticks = readPrep(), hs.settings.get("earshot.prepTicks") or {}
    calls, list, at = M.dayCalls(day, os.time(), focus, true), {}, 0
    for i, ev in ipairs(calls) do
      local p = prepOf(all, ev)
      local tick = ticks[ev.id]
      if tick == nil then tick = M.likelyCall(ev, p) end
      if focus and ev.id == focus.id then at, tick = i - 1, true end
      local who = #(ev.people or {}) > 0 and ("With " .. table.concat(names(ev.people), ", ")) or (ev.calendar or "")
      list[i] = { title = ev.title or "A call", time = clockOf(ev), who = who, tick = tick, prep = p or {}, invite = M.invitePeople(ev),
                  held = (evTime(ev, "end") or evTime(ev) or 0) > os.time() and M.heldPrep(ev) or {}, past = ev.past or nil }
    end
    if not focus then                                    -- 14 Dec 2026: it opened on a 10:00 nail appointment, and the
      for i, c in ipairs(list) do                        -- prep typed for the 5:15 call went in under the nails
        if c.tick then at = i - 1; break end
      end
    end
  end
  build(shown, focusEv)
  if dry then return list, calls, at, shown end
  M.closeOverlay(); closePanel()
  local sf = hs.screen.mainScreen():frame()                 -- a window of its own, centred, with room around it
  local w, h = math.min(1500, math.floor(sf.w * 0.84)), math.min(980, math.floor(sf.h * 0.9))
  local f = { x = sf.x + math.floor((sf.w - w) / 2), y = sf.y + math.floor((sf.h - h) / 2), w = w, h = h }
  local uc = hs.webview.usercontent.new("prep")
  overlay = hs.webview.new(f, { developerExtrasEnabled = false }, uc)
  M.overlay = overlay
  local mine = overlay
  local queue, running = {}, false
  local function js(code) if overlay == mine then mine:evaluateJavaScript(code) end end
  local function nextDraft()
    if running or #queue == 0 then return end
    running = true
    local item = table.remove(queue, 1)                              -- { i, ev, day }: the page may show another day by now
    local i, ev = item.i, item.ev
    local p = prepOf(readPrep(), ev) or {}
    local call = { title = ev.title, when = when(ev), people = ev.people or {}, about = p.about or "", goal = p.goal or "",
                   notes = p.notes or "" }
    if #whoTheyAre(p) > 0 then call.who_they_are = whoTheyAre(p) end   -- from the People tab, when looked up
    local file = os.getenv("TMPDIR") .. "call-ideas-" .. i .. ".json"
    hs.json.write(call, file, false, true)
    M.draftTask = hs.task.new(PYTHON, function(_, out)
      M.draftTask = nil; running = false
      os.remove(file)
      local ok, d = pcall(hs.json.decode, out or "")
      if ok and type(d) == "table" and not d.error then
        local fresh = prepOf(readPrep(), ev) or {}
        local goal = (fresh.goal or "") ~= "" and fresh.goal or (d.goal or "")    -- her own goal always wins
        d.at = os.time() * 1000                                                   -- milliseconds, as the Morning page keeps it
        local saved = M.savePrep(ev, { goal = goal, ideas = d })
        if shown == item.day then js("drafted(" .. i .. "," .. hs.json.encode(saved) .. ")") end
      elseif shown == item.day then
        js("drafted(" .. i .. ",null,true)")
      end
      if #queue == 0 and overlay ~= mine then
        hs.alert.show("Prep is ready for " .. ev.title, 3)                       -- drafted after the window was closed
      end
      nextDraft()
    end, { HERE .. "/meeting_ideas.py", file, table.unpack(M.draftExtra or {}) })
    M.draftTask:start()
  end
  -- Moving and resizing by hand: the page says the mouse went down on the bar (or the corner), and the window follows the
  -- mouse until it's let go. Only while the button is still held, so a quick click never starts a drag.
  local function dragWindow(kind, edge)
    if not hs.eventtap.checkMouseButtons()["left"] then return end
    local m0, f0 = hs.mouse.absolutePosition(), mine:frame()
    if M.dragTap then M.dragTap:stop() end
    local T = hs.eventtap.event.types
    M.dragTap = hs.eventtap.new({ T.leftMouseDragged, T.leftMouseUp }, function(e)
      if e:getType() == T.leftMouseUp or overlay ~= mine then
        if M.dragTap then M.dragTap:stop(); M.dragTap = nil end
        return false
      end
      local m = hs.mouse.absolutePosition()
      local dx, dy = m.x - m0.x, m.y - m0.y
      if kind == "size" then
        edge = tostring(edge or "se")
        local x, y, w, h = f0.x, f0.y, f0.w, f0.h
        if edge:find("e") then w = math.max(560, f0.w + dx) end
        if edge:find("w") then w = math.max(560, f0.w - dx); x = f0.x + f0.w - w end
        if edge:find("s") then h = math.max(420, f0.h + dy) end
        if edge:find("n") then h = math.max(420, f0.h - dy); y = f0.y + f0.h - h end
        mine:frame({ x = x, y = y, w = w, h = h })
      else mine:topLeft({ x = f0.x + dx, y = f0.y + dy }) end
      return false
    end):start()
  end
  uc:setCallback(function(msg)
    local b = msg.body or {}
    if b.close then M.closeOverlay()
    elseif b.tick then
      local t = hs.settings.get("earshot.prepTicks") or {}
      local ev = calls[b.tick + 1]; if ev then t[ev.id] = b.on == true; hs.settings.set("earshot.prepTicks", t) end
    elseif b.drag then dragWindow(b.drag, b.edge)
    elseif b.slim ~= nil then hs.settings.set("earshot.prepSlim", b.slim == true)   -- remembered for next time
    elseif b.save then
      local ev = calls[b.save + 1]
      if ev then M.savePrep(ev, { goal = b.goal or "", about = b.about or "", notes = b.notes or "", links = b.links or "" }) end
    elseif b.people then                                -- the People tab: names, LinkedIn links, hints (never the briefs)
      local ev = calls[b.people + 1]
      if ev then M.savePeople(ev, b.list) end
    elseif b.picks then                                 -- the questions ticked for the Cheat sheet tab
      local ev = calls[b.picks + 1]
      if ev then M.savePicks(ev, b.list) end
    elseif b.aboutme ~= nil then M.saveAboutYou(b.aboutme)
    elseif b.photo then                                 -- a photo dropped or pasted on a card, or Not them / Remove
      local ev, id = calls[b.photo + 1], tostring(b.id or "")
      if ev and id:match("^%w+$") then
        if photoOK(b.src) then M.savePhoto(ev, id, { src = b.src, by = "you" })
        elseif b.no then M.savePhoto(ev, id, { no = photoOK(b.no) and b.no or nil })
        else M.savePhoto(ev, id, nil) end
      end
    elseif b.search then                                -- the search box in the bar
      js("found(" .. jsString(tostring(b.search)) .. "," .. hs.json.encode(M.searchCalls(b.search)) .. ")")
    elseif b.find then                                  -- a search result: that call, on its own day
      local ev = M.findCall(tostring(b.find))
      if ev then
        local d = math.max(M.MIN_DAY, dayIndex(evTime(ev), os.time()))
        shown = d; build(d, ev); js(loadJS())
      end
    elseif b.day then                                   -- the arrows beside the date
      local d = math.floor(tonumber(b.day) or 999)
      if d >= M.MIN_DAY and d <= M.MAX_DAY then shown = d; build(d); js(loadJS()) end
    elseif b.bring then                                 -- a hold's prep, brought to the real call
      local ev, key = calls[b.bring + 1], tostring(b.key or "")
      local moved = ev and M.movePrep(key, ev)
      if moved then
        local j = -1
        for n, e in ipairs(calls) do if e.id == key then j = n - 1 end end
        js("brought(" .. b.bring .. "," .. hs.json.encode(moved) .. "," .. jsString(key) .. "," .. j .. ")")
      end
    elseif b.look then M.lookUp(calls[b.look + 1], b.look, tostring(b.id or ""), js, function() return overlay == mine end)
    elseif b.open then                                  -- a link from the Links box, in your browser (web links only)
      local u = tostring(b.open)
      if u:match("^https?://[^%s]+$") then hs.urlevent.openURL(u) end
    elseif b.draft then
      M.draftExtra = {}
      if cloudChoice() ~= "on" then                                   -- coaching off: only this once, if you say so
        local answer = hs.dialog.blockAlert("Claude coaching is off.", "Drafting prep sends each call's title, what you "
          .. "typed about it and the names on its invite to Claude. Send it this once?", "Send this once", "Cancel")
        if answer ~= "Send this once" then js("nope(" .. hs.json.encode(b.draft) .. ")"); return end
        M.draftExtra = { "--send" }
      end
      for _, i in ipairs(b.draft) do
        if calls[i + 1] then queue[#queue + 1] = { i = i, ev = calls[i + 1], day = shown } end
      end
      nextDraft()
    end
  end)
  -- 14 Dec 2026: an ordinary Mac window (title bar, move, resize, minimise, Cmd-Tab), not a sheet over every app.
  overlay:windowStyle({ "borderless", "resizable", "miniaturizable" }):allowTextEntry(true):shadow(true)
  overlay:windowTitle("Prep today's calls")
  overlay:level(hs.drawing.windowLevels.normal)
  -- The red button: a closing page can't send messages, so Earshot reads any words still waiting and saves them itself.
  overlay:windowCallback(function(action)
    if action ~= "closing" or overlay ~= mine then return end
    mine:evaluateJavaScript("(() => { clearTimeout(timer); const w = waiting; waiting = null; return JSON.stringify(w) })()",
      function(out)
        local ok, b = pcall(hs.json.decode, out or "")
        local ev = ok and type(b) == "table" and b.save and calls[b.save + 1]
        if ev then M.savePrep(ev, { goal = b.goal or "", about = b.about or "", notes = b.notes or "", links = b.links or "" }) end
        if overlay == mine then M.closeOverlay() end
      end)
  end)
  local focus = focusNow()
  loadJS = function()
    local nav = dayNav(shown)
    return "load(" .. (#list > 0 and hs.json.encode(list) or "[]") .. "," .. at .. "," .. jsString(focus) .. "," .. jsString(nav.date)
      .. "," .. tostring(hs.settings.get("earshot.prepSlim") == true) .. "," .. jsString(M.aboutYou()) .. "," .. hs.json.encode(nav) .. ")"
  end
  local loaded = false
  overlay:navigationCallback(function(action)
    if action == "didFinishNavigation" and not loaded then
      loaded = true
      js(loadJS())
    end
  end)
  overlay:html(OVERLAY_HTML, "file://" .. HERE .. "/")
  -- 14 Dec 2026: bringToFront(true) set the window to the screen-saver level (1000), above every app, so Cmd-Tab couldn't put
  -- anything in front of it. Show it, keep the normal level, and give it the keyboard the ordinary way.
  overlay:show()
  overlay:level(hs.drawing.windowLevels.normal)
  local hw = overlay:hswindow()
  if hw then hw:focus() end
  return overlay
end

-- Once a morning: the first time after 7 (morning_prep_hour) that you're at the Mac with a call still to come today.
function M.morningPrep(now)
  now = now or os.time()
  if SETTINGS.morning_prep == false then return false end
  local day = os.date("%Y-%m-%d", now)
  if hs.settings.get("earshot.morningPrepDay") == day then return false end
  if tonumber(os.date("%H", now)) < (tonumber(SETTINGS.morning_prep_hour) or 7) then return false end
  if active or panel or overlay or (dictation and dictation.busy and dictation.busy()) then return false end
  if hs.host.idleTime() > 120 then return false end                      -- not at the Mac: wait until you are
  local any = false
  for _, ev in ipairs(M.todaysCalls(now)) do if M.likelyCall(ev, prepOf(readPrep(), ev)) then any = true; break end end
  if not any then return false end
  hs.settings.set("earshot.morningPrepDay", day)
  M.prepOverlay()
  return true
end
M.morningTimer = hs.timer.doEvery(120, function() pcall(M.morningPrep) end)

function M.menuItems()
  -- Built item by item: a missing item left as a gap (nil) in the list would cut off everything after it.
  local items = {}
  local function add(x) if x then items[#items + 1] = x end end
  add(active and { title = "● Recording a meeting · click to stop", fn = M.stop }
    or { title = "Record a meeting now", fn = function() ask(M.start, false) end })
  if active then add({ title = "Set this call's goal", fn = M.setGoal }) end
  -- 15 Dec 2026, her: "i have never seen this work". Follow-ups waiting for you to choose were only a notification and
  -- then three menus deep, so the calls from the last two weeks with some waiting are offered here, at the top.
  local iter, dir = hs.fs.dir(MEET)
  local cutoff = os.date("%Y-%m-%d", os.time() - 14 * 86400)
  local waiting = {}
  if iter then
    for name in iter, dir do
      if name:match("^%d%d%d%d%-%d%d%-%d%d") and name:sub(1, 10) >= cutoff
         and hs.fs.attributes(MEET .. "/" .. name .. "/followups.json") then    -- reading a missing file logs an error
        local n = #waitingFollowUps(MEET .. "/" .. name)
        if n > 0 then waiting[#waiting + 1] = { name = name, n = n } end
      end
    end
  end
  table.sort(waiting, function(a, b) return a.name > b.name end)
  for _, w in ipairs(waiting) do
    local d = os.time({ year = tonumber(w.name:sub(1, 4)), month = tonumber(w.name:sub(6, 7)), day = tonumber(w.name:sub(9, 10)), hour = 12 })
    add({ title = "Choose follow-ups from " .. os.date("%a ", d) .. tonumber(os.date("%d", d)) .. os.date(" %b", d) .. "'s call (" .. w.n .. ")",
          fn = function() M.followUpsPanel(MEET .. "/" .. w.name) end })
  end
  add({ title = "Pitch timer during calls: " .. (pitch.enabled() and "on" or "off"), fn = pitch.toggle })
  add({ title = "Upcoming calls: prep", menu = upcomingMenu() })
  add({ title = "Recent meetings", menu = recent() })
  add({ title = "Claude coaching: " .. (({ on = "on", off = "off" })[cloudChoice()] or "not chosen yet"),
        fn = function() M.chooseCloud() end })
  if cloudChoice() == "on" and settingOn("follow_ups") then
    local c = readJSON(CHOICES) or {}
    local auto = SETTINGS.follow_ups_mode == "auto" or (SETTINGS.follow_ups_mode ~= "review" and c.follow_ups_mode == "auto")
    add({ title = "Follow-ups: " .. (auto and "add them all to Reminders" or "ask me first"), fn = function()
      c.follow_ups_mode = auto and "review" or "auto"
      local f = io.open(CHOICES, "w")
      if f then f:write(hs.json.encode(c, true)); f:close() end
      hs.alert.show(auto and "Follow-ups will ask you first." or "Follow-ups will all go to Reminders.", 3)
    end })
  end
  if hs.fs.attributes(MEET .. "/calls.html") then
    add({ title = "All my calls: grades and trends", fn = function() open(MEET .. "/calls.html") end })
  end
  if hs.fs.attributes(MEET .. "/Learnings.md") then                 -- the reviews as markdown (meeting_learnings.py)
    add({ title = "My learnings, across all calls", fn = function() open(MEET .. "/Learnings.md") end })
  end
  add({ title = "Open my Meetings folder", fn = function() open(MEET) end })
  return items
end

------------------------------------------------------------------ setup
M.recIcon = (function()
  local img = hs.image.imageFromPath(HERE .. "/icons/recording.png")
  return img and img:setSize({ w = 26, h = 26 }) or nil
end)()
-- when a call review finishes, meeting_review.py leaves "review-new" in the meeting's folder. This
-- turns it into a notification: the grade, the call and the verdict. Click it for the review; "All calls" opens
-- the history page. A review that couldn't run (Claude signed out) gets a notification saying what to do.
M.notes, M.seenProblems = {}, {}
function M.reviewReady(folder)
  local r = hs.json.read(folder .. "/review.json") or {}
  local f, page = io.open(folder .. "/review.html"), ""
  if f then page = f:read("*a"); f:close() end
  local letter = page:match('class="letter">([^<]+)<') or ""
  local n = hs.notify.new(function(note)
    if note:activationType() == hs.notify.activationTypes.actionButtonClicked then
      open(MEET .. "/calls.html")
    else
      open(folder .. "/review.html")
    end
  end, { title = "Call review ready" .. (letter ~= "" and (" · " .. letter) or "")
           .. (hs.fs.attributes(folder .. "/leave-out.json") and " (not in your average)" or ""),
         subTitle = r.call_title or "", informativeText = r.verdict or "Click to open it.",
         hasActionButton = true, actionButtonTitle = "All calls", soundName = hs.notify.defaultNotificationSound,
         withdrawAfter = 0 })
  local img = hs.image.imageFromPath(HERE .. "/icons/idle.png")
  if img then n:contentImage(img) end
  n:send()
  table.insert(M.notes, n)                                  -- kept, so a click still reaches it later
end
M.reviewWatch = hs.pathwatcher.new(MEET, function(paths)
  for _, p in ipairs(paths) do
    if p:match("/review%-new$") and hs.fs.attributes(p) then
      os.remove(p)
      M.reviewReady((p:gsub("/review%-new$", "")))
    elseif p:match("/followups%-new$") and hs.fs.attributes(p) then  -- review mode: found, waiting for you to choose
      os.remove(p)
      local folder = p:gsub("/followups%-new$", "")
      local n = #waitingFollowUps(folder)
      if n > 0 then
        local note = hs.notify.new(function() M.followUpsPanel(folder) end, { title = n .. " follow-up" .. (n > 1 and "s" or "")
          .. " from your call", informativeText = "Click to choose which go to Reminders.",
          soundName = hs.notify.defaultNotificationSound, withdrawAfter = 0 })
        note:send()
        table.insert(M.notes, note)
      end
    else
      -- A review or follow-ups that failed leave a reason beside the transcript. Each new one is shown once, with
      -- the Mac's own notification sound, so a failure is never silent.
      local kind = p:match("/(review)%-problem%.txt$") or p:match("/(followups)%-problem%.txt$")
      local a = kind and hs.fs.attributes(p)
      local seen = a and (p .. "@" .. a.modification)
      if seen and not M.seenProblems[seen] then
        M.seenProblems[seen] = true
        local f = io.open(p); local why = f and f:read("*a") or ""; if f then f:close() end
        hs.notify.new(nil, { title = kind == "review" and "Call review couldn't run" or "Follow-ups couldn't run",
          informativeText = why, soundName = hs.notify.defaultNotificationSound, withdrawAfter = 0 }):send()
      end
    end
  end
end):start()

-- Audio is kept 30 days. Only Earshot's own audio files, and only in folders Earshot made (each holds a meeting.json),
-- so nothing else in the meetings folder is ever touched. The live copy a crash can leave behind goes after a day.
local AUDIO = { "me.wav", "them.wav", "me_clean.wav", "call.m4a" }
function M.cleanup(now)
  now = now or os.time()
  local ok, iter, dir = pcall(hs.fs.dir, MEET)
  if not ok or not iter then return 0 end
  local gone = 0
  for name in iter, dir do
    local folder = MEET .. "/" .. name
    -- symlinkAttributes doesn't follow links: a link (to a folder or a file) is never Earshot's own, so it's left be.
    local fa = hs.fs.symlinkAttributes(folder)
    if fa and fa.mode == "directory" and name:match("^%d%d%d%d%-%d%d%-%d%d %d%d%d%d ")
        and hs.fs.attributes(folder .. "/meeting.json") and not (active and active.folder == folder) then
      for _, f in ipairs(AUDIO) do
        local a = hs.fs.symlinkAttributes(folder .. "/" .. f)
        if a and a.mode == "file" and now - a.modification > 30 * 86400 and os.remove(folder .. "/" .. f) then gone = gone + 1 end
      end
      local raw = hs.fs.symlinkAttributes(folder .. "/them-live.raw")
      if raw and raw.mode == "file" and now - raw.modification > 86400 and os.remove(folder .. "/them-live.raw") then gone = gone + 1 end
      -- Follow-ups that couldn't reach Reminders last time are tried again (only those, and each is looked for in Reminders first).
      local fu = hs.fs.attributes(folder .. "/followups.json") and hs.json.read(folder .. "/followups.json")
      for _, x in ipairs(fu and fu.items or {}) do
        if x.in_reminders == false then
          hs.task.new(PYTHON, nil, { HERE .. "/meeting_followups.py", folder }):start()
          break
        end
      end
    end
  end
  return gone
end
hs.fs.mkdir(MEET)
-- Your calls are readable only by your account. The folder itself is enough: nobody else can open anything inside.
if MEET ~= os.getenv("HOME") then hs.task.new("/bin/chmod", nil, { "700", MEET }):start() end
M.cleanup()
M.cleanTimer = hs.timer.doEvery(6 * 3600, function() M.cleanup() end)

-- At startup: recordings a reload or crash left without a transcript. Offered, never run by themselves, because
-- finishing one can send its transcript to Claude for the review.
function M.offerUnfinished()
  local found = {}
  local ok, iter, dir = pcall(hs.fs.dir, MEET)
  if ok and iter then for name in iter, dir do if unfinished(name) then table.insert(found, MEET .. "/" .. name) end end end
  if #found == 0 then return 0 end
  local n = hs.notify.new(function(note)
    if note:activationType() == hs.notify.activationTypes.actionButtonClicked then
      open(MEET)
    else
      for _, folder in ipairs(found) do makeTranscript(folder) end
      hs.alert.show("Writing the transcript" .. (#found > 1 and "s" or "") .. ". A notification will say when each is ready.", 4)
    end
  end, { title = #found == 1 and "Finish the transcript for your unfinished recording"
           or ("Finish the transcripts for your " .. #found .. " unfinished recordings"),
         informativeText = "Earshot stopped before the transcript was made. Click to finish "
           .. (#found == 1 and "it" or "them") .. " now.",
         hasActionButton = true, actionButtonTitle = "Show folder",
         soundName = hs.notify.defaultNotificationSound, withdrawAfter = 0 })
  n:send()
  table.insert(M.notes, n)
  return #found
end
M.offerUnfinished()
return M
