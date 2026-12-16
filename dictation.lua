-- Hold Fn, talk, let go: the words are typed where the cursor is.
-- Everything runs on your Mac: ffmpeg records, whisper.cpp's whisper-server turns speech
-- into text with the model kept loaded, and this file tidies the text and pastes it. No AI service, $0.
-- Loaded by ~/.hammerspoon/init.lua. Reload after editing: Hammerspoon menu > Reload Config.

local HERE   = (debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$"))   -- the folder this file is in
local MODEL  = HERE .. "/models/ggml-large-v3-turbo-q5_0.bin"
local VAD    = HERE .. "/models/ggml-silero-v5.1.2.bin"
local WARM   = HERE .. "/models/warm.wav"       -- "Testing one two three", made with the Mac's say command
local SERVER = "/opt/homebrew/bin/whisper-server"
local RECORDER = HERE .. "/dictrec/dictrec"    -- replaces ffmpeg, which lost your first half-second
local PORT   = 8178
local MIN_HOLD = 0.35        -- a shorter Fn press is a tap, not dictation
local TMP    = os.getenv("TMPDIR")          -- each clip is dictation-<n>.wav here, deleted once its words are back

local M = {}

-- Opens a file or folder. The path goes to `open` as an argument, never through a shell, so any name is safe.
local function open(path, textEdit)
  hs.task.new("/usr/bin/open", nil, textEdit and { "-e", path } or { path }):start()
end
M.open = open

-- First run: your word list, snippets and spelling fixes start as copies of the examples.
for _, name in ipairs({ "words", "snippets", "fixes" }) do
  if not hs.fs.attributes(HERE .. "/" .. name .. ".txt") then
    local src, dst = io.open(HERE .. "/" .. name .. ".example.txt", "r"), io.open(HERE .. "/" .. name .. ".txt", "w")
    if src and dst then dst:write(src:read("*a")) end
    if src then src:close() end
    if dst then dst:close() end
  end
end

-- Your names and words, so Whisper spells them right (edit words.txt, then reload).
local function words()
  local f = io.open(HERE .. "/words.txt", "r")
  if not f then return "" end
  local s = f:read("*a"); f:close()
  return (s:gsub("%s+$", ""))
end

------------------------------------------------------------------ the speech server
-- Exactly one server. A Hammerspoon reload used to leave the old one running beside the new, and a request
-- landing on the old one (its model swapped out of memory) took many seconds. So every load
-- first stops any server on this port, and a server only restarts itself if it is still the current one.
-- two servers were running again (one from 30 Oct, one from 10 Nov). Now every start clears the
-- port first, whatever the reason for starting.
-- Silence filter (--vad): silence used to come back as made-up sentences ("And I'll see you next time.").
-- Keep-alive: the graphics chip let go of the model after 3 idle minutes, so the first dictation after a break
-- took 3.5 seconds instead of 1. The model is now held, and a tiny test clip keeps it warm every 2.5 minutes.
local server
-- A plain stop isn't enough: the 30 Oct server ignored it and lived for two weeks. So ask, wait, then force.
local function killStrays()
  local pat = "'whisper-serve[r].*--port " .. PORT .. "'"   -- the [r] keeps it from matching its own shell
  hs.execute("pkill -f " .. pat .. "; sleep 0.5; pkill -9 -f " .. pat)
  hs.timer.usleep(200000)
end
local serverSince = 0                                               -- when the current server was started
M.serverNotes = {}                                                  -- its last few lines of notes, never written to disk
local function startServer()
  if server and server:isRunning() then return end
  killStrays()
  local mine
  -- 11 Dec 2026: the server got stuck every 70 to 110 minutes, 12 times in a day. It writes about 2 KB of notes
  -- for every clip, and nothing read them, so the 64 KB pipe filled and the server stopped mid-write. Now its
  -- notes are read as they come. Only the last few lines are kept, in memory, for a look when something goes wrong.
  mine = hs.task.new(SERVER, function() if server == mine then hs.timer.doAfter(3, startServer) end end,
    function(_, out, err)
      for line in ((out or "") .. (err or "")):gmatch("[^\n]+") do
        M.serverNotes[#M.serverNotes + 1] = line
        if #M.serverNotes > 40 then table.remove(M.serverNotes, 1) end
      end
      return true
    end,
    { "-m", MODEL, "--host", "127.0.0.1", "--port", tostring(PORT), "-l", "en",
      "--vad", "-vm", VAD, "-vp", "200" })
  mine:setEnvironment({ GGML_METAL_RESIDENCY_KEEP_ALIVE_S = "86400", HOME = os.getenv("HOME"), PATH = "/opt/homebrew/bin:/usr/bin:/bin" })
  server = mine
  server:start()
  serverSince = hs.timer.secondsSinceEpoch()
end
killStrays()                                                      -- leftovers from an earlier load
-- A server can freeze without quitting: it keeps its port but never answers, so every clip would sit on
-- "Writing…" for good. A server that stops answering is forced off and started fresh.
local serverEpoch = 0                                                -- goes up on every restart
local function restartServer(why)
  print("dictation: speech server stopped answering (" .. why .. "), restarting it")
  serverEpoch = serverEpoch + 1
  server = nil
  startServer()
end
M.restartServer = restartServer                                     -- the teleprompter uses it too
M.serverEpoch = function() return serverEpoch end                   -- so the teleprompter can tell its answers are from before a restart

------------------------------------------------------------------ the little pill on screen
local pill
local function show(text)
  if pill then pill:delete() end
  local f = hs.screen.mainScreen():frame()
  local w, h = 190, 40
  pill = hs.canvas.new({ x = f.x + (f.w - w) / 2, y = f.y + f.h - h - 28, w = w, h = h })
  pill:appendElements(
    { type = "rectangle", action = "fill", fillColor = { hex = "#3A1830", alpha = 0.92 }, roundedRectRadii = { xRadius = 20, yRadius = 20 } },
    { type = "text", text = hs.styledtext.new(text, { font = { name = ".AppleSystemUIFont", size = 15 },
      color = { hex = "#FBE1E7" }, paragraphStyle = { alignment = "center" } }), frame = { x = 0, y = 10, w = w, h = h } })
  pill:level(hs.canvas.windowLevels.overlay)
  pill:show()
end
local function hide() if pill then pill:delete(); pill = nil end end

------------------------------------------------------------------ tidying the words
local function tidy(t)
  t = t:gsub("%[BLANK_AUDIO%]", ""):gsub("%(.-%)", "")              -- Whisper's notes about silence or noises
  t = t:gsub("%s*\n%s*", " ")                                       -- Whisper's own line breaks; only a spoken "new line" makes one
  -- Ums and uhs, with the comma that usually follows them.
  for _, f in ipairs({ "[Uu]m+", "[Uu]h+", "[Uu]hm+", "[Ee]rm+", "[Hh]mm+" }) do
    t = t:gsub("%f[%a]" .. f .. "%f[%A],?%s*", "")
  end
  -- Saying punctuation. Whisper writes its own marks around the word,
  -- so those go with it. "Period" only counts at the very end or with a mark after it, so "a period of time" stays.
  local function mark(word, m)
    t = t:gsub("[,%.]?%s*%f[%a]" .. word .. "%f[%A][,%.]?", m == "\n" and m or m == "\n\n" and m or m .. " ")
  end
  mark("[Nn]ew paragraph", "\n\n"); mark("[Nn]ew line", "\n")
  mark("[Qq]uestion mark", "?"); mark("[Ee]xclamation [pm][oa][ir][nk]t?", "!"); mark("[Cc]omma", ",")
  t = t:gsub("[,%.]?%s*%f[%a][Pp]eriod[,%.]%s*", ". "):gsub("[,%.]?%s*%f[%a][Pp]eriod%.?%s*$", ".")
  t = t:gsub("[,%.]?%s*%f[%a][Ff]ull stop%f[%A][,%.]?", ". ")
  t = t:gsub("[ \t]+([,%.%?!])", "%1"):gsub("[ \t][ \t]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  t = t:gsub("\n[ \t]+", "\n"):gsub("[ \t]+\n", "\n")
  t = t:gsub(",%s*([%.%?!])", "%1")                                  -- "today, ." left behind
  t = t:gsub("([%.%?!])[%.,]+", "%1")
  t = t:gsub("^%l", string.upper)                                    -- capital after a removed "um"
  t = t:gsub("([%.%?!]%s+)(%l)", function(a, c) return a .. c:upper() end)
  t = t:gsub("(\n%s*)(%l)", function(a, c) return a .. c:upper() end)
  return t
end

-- Step log: one line per step in dictation.log, so "it didn't work" shows where it stopped.
-- Only the steps and timings, never the words. Trimmed to the last 400 lines at each load.
local TRACE = HERE .. "/dictation.log"
do
  local f = io.open(TRACE, "r")
  if f then
    local lines = {}
    for l in f:lines() do lines[#lines + 1] = l end
    f:close()
    if #lines > 400 then
      local w = io.open(TRACE, "w")
      for i = #lines - 399, #lines do w:write(lines[i], "\n") end
      w:close()
    end
  end
end
local function trace(msg)
  local f = io.open(TRACE, "a")
  if f then f:write(os.date("%Y-%m-%d %H:%M:%S  ") .. msg .. "\n"); f:close() end
end
M.trace = trace

------------------------------------------------------------------ history: on this Mac only, yours to pause or clear
local HISTORY = HERE .. "/history.txt"
local function historyPaused() return hs.settings.get("earshot.historyPaused") == true end
local function remember(text)
  if historyPaused() then return end
  local log = io.open(HISTORY, "a")                                  -- in case a paste lands nowhere
  if log then log:write(os.date("%Y-%m-%d %H:%M  ") .. text:gsub("\n", " ") .. "\n"); log:close() end
end
-- Only your account can read what you've dictated.
for _, f in ipairs({ HISTORY, HERE .. "/stats.csv" }) do
  if not hs.fs.attributes(f) then local h = io.open(f, "a"); if h then h:close() end end
  hs.task.new("/bin/chmod", nil, { "600", f }):start()
end

------------------------------------------------------------------ pasting, without losing your clipboard
-- The words go in through the clipboard and Cmd-V. Everything on the clipboard before (text, images, files) is put
-- back afterwards, unless you copied something new in the meantime: then yours is left alone. Pastes queue, so two
-- quick dictations never swap clipboards with each other. With nothing on the clipboard before, it's emptied again,
-- so your words don't sit there.
local queue, pasting = {}, false
local drain
function drain()
  local text = table.remove(queue, 1)
  if not text then pasting = false; return end
  pasting = true
  local saved = hs.pasteboard.readAllData()
  hs.pasteboard.setContents(text)
  local mine = hs.pasteboard.changeCount()
  hs.eventtap.keyStroke({ "cmd" }, "v", 0)
  hs.timer.doAfter(0.8, function()
    if hs.pasteboard.changeCount() == mine then                      -- still ours: yours comes back
      if saved and next(saved) then hs.pasteboard.writeAllData(saved) else hs.pasteboard.clearContents() end
    end
    drain()
  end)
end
local function rawPaste(text)
  table.insert(queue, text)
  if not pasting then drain() end
end
M.rawPaste = rawPaste                                                -- for the checks

-- Where you were when you started talking: the app and its window. The words go only there.
local function focusNow()
  local app, win = hs.application.frontmostApplication(), hs.window.focusedWindow()
  return { pid = app and app:pid(), name = app and app:name() or "?", win = win and win:id() }
end
-- 9 Dec 2026: secure typing is switched on for the whole Mac by whichever app has a password field, and Chrome
-- sometimes leaves it on after you've moved away. Then every dictation was refused everywhere. Now it only counts
-- when the app you're in is the one that turned it on (or that can't be told). Asked only when it's on, so free.
local function secureTyping()                                         -- a password field, or Secure Keyboard Entry
  if not (hs.eventtap.isSecureInputEnabled and hs.eventtap.isSecureInputEnabled()) then return false end
  local out = hs.execute("/usr/sbin/ioreg -d1 -k IOConsoleUsers -w0")
  local pid = tonumber(type(out) == "string" and out:match('kCGSSessionSecureInputPID"=(%d+)') or "")
  local front = hs.application.frontmostApplication()
  if pid and front and front:pid() ~= pid then
    local owner = hs.application.applicationForPID and hs.application.applicationForPID(pid)
    trace("secure typing is on in " .. (owner and owner:name() or ("app " .. pid)) .. ", not here: pasting")
    return false
  end
  return true
end
-- Words that couldn't go where you were: kept in memory only, for 10 minutes, until you paste them with
-- Control-Option-V. Never switched back to the old app for you.
local held, heldTimer
local function hold(text, why)
  held = text
  if heldTimer then heldTimer:stop() end
  heldTimer = hs.timer.doAfter(600, function() held = nil end)
  hs.alert.show(why .. " Your words are ready: press Control-Option-V to paste them where you are now.", 6)
end
M.held = function() return held end                                   -- for the checks

-- 11 Dec 2026 review: words from a recording that's typed by itself later (after the speech server got stuck) go in
-- only if you're still in the same app, the same window and the same text box, nothing is using secure typing
-- anywhere, it's within 3 minutes, and you're not typing right then. Otherwise they go on the clipboard, into a
-- file in rescued/, and Control-Option-V, with a notification, and nothing is typed anywhere.
local EDITABLE = { AXTextField = true, AXTextArea = true, AXComboBox = true, AXSearchField = true }
local function textBoxNow()                                          -- the focused text box, or nil if it can't be told
  local ok, el = pcall(function()
    local app = hs.application.frontmostApplication()
    local e = app and hs.axuielement.applicationElement and hs.axuielement.applicationElement(app):attributeValue("AXFocusedUIElement")
    e = e or hs.axuielement.systemWideElement():attributeValue("AXFocusedUIElement")
    if not e then return nil end
    if EDITABLE[e:attributeValue("AXRole") or ""] or e:isAttributeSettable("AXValue") == true then return e end
  end)
  return ok and el or nil
end
M.textBoxNow = textBoxNow                                             -- the checks swap it
local RESCUED = HERE .. "/rescued/"
local function rescue(text, why)                                     -- words that came back but can't be typed safely
  hs.fs.mkdir(RESCUED)
  local name = RESCUED .. os.date("%Y-%m-%d-%H%M%S") .. ".txt"
  local f = io.open(name, "w")
  if f then f:write(text, "\n"); f:close() end
  hs.pasteboard.setContents(text)
  held = text
  if heldTimer then heldTimer:stop() end
  heldTimer = hs.timer.doAfter(600, function() held = nil end)
  trace("recovered words not typed (" .. why .. "): on the clipboard and in rescued/")
  local msg = "Your recovered dictation is on the clipboard (" .. why .. "). Paste it where you want it."
  hs.alert.show(msg, 8)
  if hs.notify then hs.notify.new({ title = "Earshot", informativeText = msg, withdrawAfter = 0 }):send() end
end
M.rescue = rescue
local function safeForRecovered(target)                              -- nil if it's safe, else why not
  local r = target.recovery
  if hs.eventtap.isSecureInputEnabled and hs.eventtap.isSecureInputEnabled() then return "secure typing is on" end
  if hs.timer.secondsSinceEpoch() - (r.at or 0) > 180 then return "it took more than 3 minutes" end
  local now = focusNow()
  if not (target.pid and target.win and now.pid == target.pid and now.win == target.win) then return "you've moved to " .. now.name end
  local box = M.textBoxNow()
  if not (box and r.box and box == r.box) then return "the text box you were in isn't the one in front" end
  if hs.host and hs.host.idleTime and hs.host.idleTime() < 1.5 then return "you were typing" end
end
M.safeForRecovered = safeForRecovered

-- 12 Dec 2026: 55 words were held back with "You moved to Google Chrome" when you were still in Chrome. Chrome
-- briefly put something else in front (a suggestion list or a pop-up), so its front window changed for a moment
-- while your typing still went to your text box. Now, inside the same app, it asks which window your text box is
-- in, and if that's still yours the words go in. If it can't tell, it looks again for up to a second before
-- holding them. Another app always holds them at once, as before.
local function keysWindow()                                         -- the window your typing goes to, or nil
  local ok, id = pcall(function()
    local app = hs.application.frontmostApplication()
    local e = app and hs.axuielement.applicationElement(app):attributeValue("AXFocusedUIElement")
    local w = e and e:attributeValue("AXWindow")
    local hw = w and w.asHSWindow and w:asHSWindow()
    return hw and hw:id()
  end)
  return ok and id or nil
end
M.keysWindow = keysWindow
local function sameWindow(target, now)
  if not (target.win and now.win) or now.win == target.win then return true end
  return keysWindow() == target.win
end
local waiting                                                       -- words waiting a moment for your window
local function waitForWindow(text, target, again)
  if waiting and waiting.target.pid == target.pid and waiting.target.win == target.win then
    waiting.text = waiting.text .. text                             -- a second dictation joins the first, in order
    return
  end
  if waiting then return hold(text, "Your last words are still waiting for their window, so these weren't pasted.") end
  waiting = { text = text, target = target, again = again, looks = 0 }
  local function look()
    local w = waiting
    local now = focusNow()
    if now.pid == w.target.pid and sameWindow(w.target, now) then
      waiting = nil
      if secureTyping() then return hold(w.text, "A password field or secure typing is on, so nothing was pasted.") end
      trace("your window came back after a moment: typing the words")
      rawPaste(w.text)
      if not w.again then remember(w.text) end
    elseif now.pid ~= w.target.pid or w.looks >= 4 then
      waiting = nil
      trace("focus moved from " .. w.target.name .. " to another " .. (now.pid == w.target.pid and "window of " or "app, ") .. now.name .. ": holding the words")
      hold(w.text, "You moved to " .. (now.pid == w.target.pid and "another " .. now.name .. " window" or now.name) .. ", so the words weren't pasted there.")
    else
      w.looks = w.looks + 1
      hs.timer.doAfter(0.25, look)
    end
  end
  hs.timer.doAfter(0.25, look)
end

local function paste(text, target, again)
  if target and target.recovery then
    local r = target.recovery
    if r.delivered then trace("recovered words already handled: not typed twice"); return end
    r.delivered = true
    local why = safeForRecovered(target)
    if why then return rescue(text, why) end
    trace("typing the recovered words back where you were")
    rawPaste(text); remember(text)
    return
  end
  if secureTyping() then
    return hold(text, "A password field or secure typing is on, so nothing was pasted.")
  end
  if target then
    local now = focusNow()
    if now.pid ~= target.pid then
      trace("focus moved from " .. target.name .. " to " .. now.name .. ": holding the words")
      return hold(text, "You moved to " .. now.name .. ", so the words weren't pasted there.")
    end
    if not sameWindow(target, now) then return waitForWindow(text, target, again) end
  end
  rawPaste(text)
  if not again then remember(text) end
end
M.paste = paste                                                       -- for the checks
function M.pasteHeld()                                               -- Control-Option-V
  if not held then hs.alert.show("No words waiting to paste"); return end
  if secureTyping() then hs.alert.show("A password field or secure typing is on, so nothing was pasted."); return end
  local text = held
  held = nil
  if heldTimer then heldTimer:stop() end
  rawPaste(text); remember(text)
end
M.pasteHeldKey = hs.hotkey.bind({ "ctrl", "alt" }, "v", M.pasteHeld)

------------------------------------------------------------------ snippets: say a short phrase, get saved text
-- snippets.txt, one per line: "my website = https://example.com". The whole dictation has to be the
-- phrase (case and end punctuation don't matter), so a phrase inside a sentence is left alone.
local function snippet(text)
  local said = text:lower():gsub("[%p%s]+$", ""):gsub("^%s+", "")
  local f = io.open(HERE .. "/snippets.txt", "r")
  if not f then return nil end
  for line in f:lines() do
    local phrase, out = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
    if phrase and phrase ~= "" and not phrase:match("^#") and phrase:lower() == said then
      f:close()
      return (out:gsub("\\n", "\n"))
    end
  end
  f:close()
end

------------------------------------------------------------------ stats: words and speed
local lastHeld = 0
local function logStats(words, secs)
  local f = io.open(HERE .. "/stats.csv", "a")
  if f then f:write(string.format("%s,%.1f,%d\n", os.date("%Y-%m-%d"), secs, words)); f:close() end
end
function M.weekStats()
  local since, words, secs = os.date("%Y-%m-%d", os.time() - 6 * 86400), 0, 0
  local f = io.open(HERE .. "/stats.csv", "r")
  if f then
    for line in f:lines() do
      local d, s, w = line:match("^([%d%-]+),([%d%.]+),(%d+)$")
      if d and d >= since then words = words + tonumber(w); secs = secs + tonumber(s) end
    end
    f:close()
  end
  local wpm = secs > 0 and math.floor(words / secs * 60 + 0.5) or 0
  return words, wpm
end

------------------------------------------------------------------ sending the recording to the server
local working = false                                                -- a clip is on its way to the server
local targets = {}                                                   -- clip path -> where you were when you started
-- A clip that couldn't be turned into words is kept (one at a time, for an hour) so you can try it again from the
-- menu instead of saying it all over. It's deleted once its words are back, or after the hour.
local RETRY = TMP .. "earshot-retry.wav"
local retryTimer
local recovery                                                       -- the kept recording, while it's typed by itself
-- rescued/: words and recordings that couldn't be typed by themselves. Only on this Mac, cleared after 7 days.
local function saveRecording(at)
  hs.fs.mkdir(HERE .. "/rescued")
  local copy = HERE .. "/rescued/" .. os.date("%Y-%m-%d-%H%M%S", math.floor(at or os.time())) .. ".wav"
  local i, o = io.open(RETRY, "rb"), io.open(copy, "wb")
  if i and o then o:write(i:read("*a")) end
  if i then i:close() end
  if o then o:close() end
end
do
  local ok, iter, dir = pcall(hs.fs.dir, HERE .. "/rescued")
  if ok and iter then
    for name in iter, dir do
      local a = name:match("^%d") and hs.fs.attributes(HERE .. "/rescued/" .. name)
      if a and os.time() - a.modification > 7 * 86400 then os.remove(HERE .. "/rescued/" .. name) end
    end
  end
end
local function keepForRetry(WAV, target)
  if WAV ~= RETRY then                                               -- a new recording: it takes the kept one's place
    if recovery and hs.fs.attributes(RETRY) then saveRecording(recovery.at) end   -- one still waiting isn't lost
    os.remove(RETRY)
    if not os.rename(WAV, RETRY) then os.remove(WAV); return end
    recovery = { tries = 0, target = target, at = hs.timer.secondsSinceEpoch() }
  end                                                                -- (a retry that failed keeps its recording: 11 Dec review)
  if retryTimer then retryTimer:stop() end
  retryTimer = hs.timer.doAfter(3600, function() os.remove(RETRY) end)
end
M.recovery = function() return recovery end                         -- for the checks
do                                                                   -- left over from before a restart
  local a = hs.fs.attributes(RETRY)
  if a and os.time() - a.modification > 3600 then os.remove(RETRY) end
  local ok, iter, dir = pcall(hs.fs.dir, TMP)
  if ok and iter then
    for name in iter, dir do if name:match("^dictation%-.*%.wav$") then os.remove(TMP .. name) end end
  end
end
-- Whisper can get stuck in a loop and write the same sentence over and over (11 Dec 2026: an 18.7-second clip
-- came back as 174 words, one sentence four times). Normal speech is 2 to 4 words a second. A clip that comes back
-- much faster than that, or with a run of six or more words repeated back to back, is asked again once with the
-- whole clip in view and no word list, which is what usually breaks the loop. Anything still repeated is kept once.
local function norm(w) return (w:lower():gsub("[^%w']", "")) end

local function repeats(t)                                           -- the text with back-to-back repeats kept once, and how many went
  local w = {}
  for x in t:gmatch("%S+") do w[#w + 1] = x end
  local cut, i = 0, 1
  while i <= #w do
    local found = false
    for n = math.floor((#w - i + 1) / 2), 6, -1 do
      local same = true
      for k = 0, n - 1 do
        if norm(w[i + k]) ~= norm(w[i + n + k]) then same = false; break end
      end
      if same then
        while i + 2 * n - 1 <= #w do                                 -- every copy after the first
          local again = true
          for k = 0, n - 1 do
            if norm(w[i + k]) ~= norm(w[i + n + k]) then again = false; break end
          end
          if not again then break end
          for _ = 1, n do table.remove(w, i + n) end
          cut = cut + n
        end
        found = true
        break
      end
    end
    if not found then i = i + 1 end
  end
  local out = table.concat(w, " ")
  if cut == 0 then return out, 0 end
  -- The loop usually re-says something from earlier in the clip, so after a loop any sentence that repeats ten
  -- words in a row from before it is the loop, not her, and goes too.
  local kept, seen = {}, " "
  for sentence in out:gmatch("[^%.%?!]+[%.%?!]*%s*") do
    local ws = {}
    for x in sentence:gmatch("%S+") do ws[#ws + 1] = norm(x) end
    local again = false
    for k = 1, #ws - 9 do
      if seen:find(" " .. table.concat(ws, " ", k, k + 9) .. " ", 1, true) then again = true; break end
    end
    if again then cut = cut + #ws else kept[#kept + 1] = sentence end
    seen = seen .. table.concat(ws, " ") .. " "
  end
  return (table.concat(kept):gsub("%s+$", "")), cut
end

-- 12 Dec 2026: a dictation came back as "A Sexual, ச, Dr. Someone, Bur,인가 ...": Whisper gave up on the clip and
-- guessed. It's set to English, so letters from other alphabets (Korean, Tamil, Cyrillic and so on), or text that
-- isn't proper UTF-8, mean the answer is nonsense. Accented Latin letters and curly quotes are fine.
local function garbled(t)
  local ok, bad = pcall(function()
    for _, c in utf8.codes(t) do
      if c >= 0x370 and not (c >= 0x2000 and c <= 0x206F) and not (c >= 0x20A0 and c <= 0x20CF) and c ~= 0x2122 then return true end
    end
    return false
  end)
  return not ok or bad
end
M.garbled = garbled

local function looping(t, secs)
  local _, n = t:gsub("%S+", "")
  local _, cut = repeats(t)
  return cut > 0 or (secs > 3 and n / secs > 6)
end

-- 11 Dec 2026: the server froze (it ignored a plain stop and sat idle with its port open). A 44-second clip got
-- no answer, and the old fix only "started" a server that still looked like it was running, so nothing changed
-- and the words had to be dug out by hand. Now a clip that gets no answer forces the server off and on, and the
-- kept recording is tried again by itself once the fresh server is up, typed where you were. Twice at most.
-- 11 Dec 2026 review: twice at most, then the recording is copied into rescued/ (kept past the hour) and the menu
-- can still try it. If you're dictating when a try is due it waits for you, up to 2 minutes, instead of being lost.
local transcribe
local function giveUp(r, why)
  if recovery ~= r then return end
  recovery = nil
  saveRecording(r.at)
  trace("gave up typing the kept recording by itself (" .. why .. "): copied to rescued/")
  hs.alert.show("Dictation is stuck. Your recording is saved in rescued/: choose Try my last dictation again in the menu.", 8)
end
local function retryLater(why)
  local r = recovery
  if not r then return end
  if r.tries >= 2 then return giveUp(r, "two tries") end
  r.tries = r.tries + 1
  if not r.box and r.target then                                     -- the text box you're in, if you're still where you were
    local now = focusNow()
    if now.pid == r.target.pid and now.win == r.target.win then r.box = M.textBoxNow() end
  end
  hs.alert.show(why .. " Your recording is kept and will be typed in a few seconds.", 5)
  if r.timer then r.timer:stop() end                                 -- never two tries waiting at once
  local waited = 0
  local function try()
    if recovery ~= r or not hs.fs.attributes(RETRY) then return end  -- already typed, tried from the menu, or replaced
    if working or (M.busy and M.busy()) then                          -- you're dictating: wait for you
      waited = waited + 5
      if waited > 120 then return giveUp(r, "you were busy") end
      r.timer = hs.timer.doAfter(5, try)
      return
    end
    trace("trying the kept recording again")
    local t = {}
    for k, v in pairs(r.target or {}) do t[k] = v end
    t.recovery = r
    targets[RETRY] = t; working = true
    transcribe(RETRY)
  end
  r.timer = hs.timer.doAfter(12, try)
end

function transcribe(WAV, again)
  local target = targets[WAV]
  targets[WAV] = nil
  local f = io.open(WAV, "rb")
  if not f then working = false; hide(); return end
  local audio = f:read("*a"); f:close()
  local b = "----dictation" .. tostring(math.random(1e9))
  local function field(n, v) return "--" .. b .. "\r\nContent-Disposition: form-data; name=\"" .. n .. "\"\r\n\r\n" .. v .. "\r\n" end
  -- 12 Dec 2026: Whisper reads a 30-second window. Since 18 Nov the window was cut down to the clip's length to save
  -- time, but clips of about 8 seconds then came back cut off, slow or as nonsense in four alphabets: 5 of 6 in a
  -- test on your own voice, against none with the full window. The full window now takes about 1.3 seconds a
  -- clip on this Mac, so every clip gets it.
  local secs = math.max(0, #audio - 44) / 32000                     -- 16 kHz, 16-bit, one channel
  local body = field("response_format", "text") .. field("prompt", again and "" or words()) .. field("audio_ctx", "1500")
    .. "--" .. b .. "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
    .. audio .. "\r\n--" .. b .. "--\r\n"
  show("Writing…")
  local done, asked = false, hs.timer.secondsSinceEpoch()
  local guard = hs.timer.doAfter(math.max(20, (lastHeld or 0) * 2), function()   -- no answer: the server is stuck
    if done then return end
    done = true; working = false; hide(); keepForRetry(WAV, target)
    trace("no answer: restarting the speech server")
    restartServer("a clip got no answer")
    retryLater("Dictation got stuck and is restarting.")
  end)
  hs.http.asyncPost("http://127.0.0.1:" .. PORT .. "/inference", body,
    { ["Content-Type"] = "multipart/form-data; boundary=" .. b },
    function(status, text)
      if done then return end
      done = true; guard:stop()
      working = false
      hide()
      trace("server answered: status " .. tostring(status) .. ", " .. #(text or "") .. " characters")
      if status ~= 200 then                                          -- no words: the clip is kept to try again
        keepForRetry(WAV, target)
        if hs.timer.secondsSinceEpoch() - asked > 15 then            -- it waited and gave up: the server is frozen
          trace("no answer: restarting the speech server")
          restartServer("a clip waited " .. math.floor(hs.timer.secondsSinceEpoch() - asked) .. " s for an answer")
          retryLater("Dictation got stuck and is restarting.")
        else                                                         -- turned away at once: still starting up
          startServer()
          retryLater("Dictation is starting up.")
        end
        return
      end
      if not again and looping(text or "", secs) then
        local _, n = (text or ""):gsub("%S+", "")
        trace(("the words came back looping (%d words for %.1f s): asking again with the whole clip"):format(n, secs))
        targets[WAV] = target; working = true
        return transcribe(WAV, true)
      end
      if garbled(text or "") then
        if not again then
          trace("the words came back as nonsense: asking again without the word list")
          targets[WAV] = target; working = true
          return transcribe(WAV, true)
        end
        os.remove(WAV)
        trace("the words came back as nonsense twice: nothing typed")
        hs.alert.show("That one came back as nonsense, so nothing was typed. Please say it again.", 5)
        return
      end
      local fixed, cut = repeats(text or "")
      if cut > 0 then trace("kept a repeated stretch once (" .. cut .. " words dropped)"); text = fixed end
      os.remove(WAV)                                                 -- the words are back, so the voice clip goes
      if WAV == RETRY then                                           -- the kept recording is done with
        if retryTimer then retryTimer:stop() end
        if recovery and recovery.timer then recovery.timer:stop() end
        recovery = nil
      end
      text = tidy(text or "")
      trace(text == "" and "nothing to type (silence, or only filler)" or ("typing " .. select(2, text:gsub("%S+", "")) .. " words into " .. ((hs.application.frontmostApplication() or {}).name and hs.application.frontmostApplication():name() or "?")))
      if text == "" then return end
      local saved = snippet(text)
      if saved then paste(saved, target); return end
      local _, n = text:gsub("%S+", "")
      logStats(n, lastHeld)
      if M.polish then M.polish(text, function(out) paste(out .. " ", target) end)
      else paste(text .. " ", target) end
    end)
end

M.transcribe, M.targets, M.repeats = transcribe, targets, repeats      -- for the checks

------------------------------------------------------------------ holding Fn, or double-tapping it for hands-free
-- Hold Fn: records until you let go. Double-tap Fn: keeps recording with your hands free until you tap Fn
-- once more (Escape throws it away). Hands-free stops by itself after five minutes.
local rec, started, cancelled, showTimer                              -- rec is true while the mic is recording
local latched, stopOnRelease, lastTap, latchTimer = false, false, 0, nil
local DOUBLE_TAP = 0.5
local clipNo = 0

-- The recorder stays running and waits for "start", "stop" or "cancel". After "stop" it keeps listening
-- 0.3 seconds more, so the last word isn't clipped, then says "done" and the clip goes to the server.
local recorder
local function startRecorder()
  if recorder and recorder:isRunning() then return end
  local mine
  mine = hs.task.new(RECORDER, function() if recorder == mine then recorder = nil end end,
    function(_, out)
      for line in (out or ""):gmatch("[^\n]+") do
        local clip = line:match("^done (.+)$")
        if clip then working = true; trace("clip ready, sending to the speech server"); transcribe(clip)
        elseif line:match("^error") then hide(); hs.alert.show("Dictation couldn't use the microphone") end
      end
      return true
    end, {})
  recorder = mine
  recorder:start()
end
local function tell(cmd)
  startRecorder()
  recorder:setInput(cmd .. "\n")
end

local function begin()
  cancelled = false
  started = hs.timer.secondsSinceEpoch()
  rec = true
  clipNo = clipNo + 1
  trace("Fn down: listening (recorder " .. ((recorder and recorder:isRunning()) and "running" or "NOT running") .. ")")
  local clip = TMP .. "dictation-" .. os.time() .. "-" .. clipNo .. ".wav"   -- never the name of a clip from before a restart
  targets[clip] = focusNow()
  tell("start " .. clip)
  showTimer = hs.timer.doAfter(MIN_HOLD, function() show("● Listening"); if M.listening then M.listening(true) end end)   -- a quick tap never flashes the pill
end

local function finish(cancel)
  if not rec then return end
  if showTimer then showTimer:stop() end
  if latchTimer then latchTimer:stop(); latchTimer = nil end
  if M.listening then M.listening(false) end
  local held = hs.timer.secondsSinceEpoch() - started
  cancelled = cancel or (not latched and held < MIN_HOLD)
  latched, stopOnRelease = false, false
  lastHeld = held
  trace(string.format("Fn up after %.1f s: %s", held, cancelled and (cancel and "cancelled (another key, or Escape)" or "too short, ignored") or "stop and send"))
  if cancelled then hide(); tell("cancel") else tell("stop") end
  rec = nil
end

local function latch()                                               -- second tap: keep listening, hands free
  if showTimer then showTimer:stop() end
  latched = true
  show("● Listening · tap Fn to stop")
  if M.listening then M.listening(true) end
  latchTimer = hs.timer.doAfter(300, function() finish(false) end)
end

local lastFn = nil
M.tap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged, hs.eventtap.event.types.keyDown }, function(e)
  if e:getType() ~= hs.eventtap.event.types.keyDown then              -- log each Fn change, even ones that do nothing
    local f = e:getFlags()
    if (f.fn or false) ~= lastFn then
      lastFn = f.fn or false
      local mods = {}
      for _, k in ipairs({ "cmd", "alt", "ctrl", "shift" }) do if f[k] then mods[#mods + 1] = k end end
      trace("key: Fn " .. (lastFn and "pressed" or "released") .. (#mods > 0 and (" with " .. table.concat(mods, "+")) or "")
        .. (rec and " (was listening)" or "") .. (working and " (still writing the last one)" or ""))
    end
  end
  if e:getType() == hs.eventtap.event.types.keyDown then
    if rec and latched and e:getKeyCode() == hs.keycodes.map.escape then finish(true)   -- Escape throws it away
    elseif rec and not latched then finish(true) end                 -- Fn plus another key is a shortcut, not dictation
    return false
  end
  local fn = e:getFlags().fn
  local others = e:getFlags().cmd or e:getFlags().alt or e:getFlags().ctrl or e:getFlags().shift
  local now = hs.timer.secondsSinceEpoch()
  if fn and not others then
    if latched then stopOnRelease = true                             -- the tap that ends hands-free
    elseif not rec then begin() end
  elseif not fn and rec then
    if latched then
      if stopOnRelease then finish(false) end
    elseif now - started < MIN_HOLD then                             -- a tap, not a hold
      if now - lastTap < DOUBLE_TAP then lastTap = 0; latch()
      else lastTap = now; finish(true) end
    else finish(false) end
  elseif others and rec and not latched then finish(true) end
  return false
end)

------------------------------------------------------------------ looking back: Control-Option-H
-- Every dictation, newest first, in a search box. Type to filter, Enter pastes it again where the cursor is.
local function history()
  local items, f = {}, io.open(HERE .. "/history.txt", "r")
  if f then
    for line in f:lines() do
      local when, text = line:match("^(%d+%-%d+%-%d+ %d+:%d+)  (.*)$")
      if text then table.insert(items, 1, { text = text, subText = when }) end
    end
    f:close()
  end
  if #items == 0 then hs.alert.show("Nothing dictated yet"); return end
  local chooser = hs.chooser.new(function(choice) if choice then paste(choice.text, nil, true) end end)
  chooser:choices(items):searchSubText(true):placeholderText("Search everything you've dictated"):rows(12):show()
end
M.history = hs.hotkey.bind({ "ctrl", "alt" }, "h", history)

------------------------------------------------------------------ your face in the menu bar
-- Hammerspoon's hammer is hidden and this takes its place. Not a template image, so it keeps its pinks;
-- it gains a rose ring while you're talking. icons/idle.png is the menu bar icon; swap in your own.
local function icon(file)
  local img = hs.image.imageFromPath(HERE .. "/" .. file)
  return img and img:setSize({ w = 26, h = 26 }) or nil
end
M.faceIdle, M.faceListening = icon("icons/idle.png"), icon("icons/listening.png")

-- Highlight a word that came out wrong, choose this, and Whisper is told the right spelling from then on.
local function addWord()
  local before = hs.pasteboard.readAllData()                         -- everything on it, not just text
  hs.pasteboard.clearContents()
  hs.eventtap.keyStroke({ "cmd" }, "c", 0)
  hs.timer.doAfter(0.3, function()
    local w = (hs.pasteboard.getContents() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if before and next(before) then hs.pasteboard.writeAllData(before) else hs.pasteboard.clearContents() end
    if w == "" or #w > 40 or w:find("\n") then hs.alert.show("Highlight a word or name first"); return end
    local f = io.open(HERE .. "/words.txt", "a")
    if f then f:write(", " .. w); f:close() end
    hs.alert.show("Added to your word list: " .. w)
  end)
end
M.addWord = addWord

-- What's new: the newest date's lines from whats-new.md; any line opens the whole running list.
local function whatsNew()
  local function openList() open(HERE .. "/whats-new.md", true) end
  local items, date = {}, nil
  local f = io.open(HERE .. "/whats-new.md")
  if f then
    for line in f:lines() do
      local heading = line:match("^## (%d.*)")
      if heading then
        if date then break end
        date = heading
        table.insert(items, { title = "Added " .. date, disabled = true })
      elseif date and line:match("^%- ") then
        table.insert(items, { title = line:sub(3), fn = openList })
      end
    end
    f:close()
  end
  table.insert(items, { title = "-" })
  table.insert(items, { title = "Everything installed so far", fn = openList })
  return items
end
M.whatsNew = whatsNew

hs.menuIcon(false)
M.menu = hs.menubar.new()
if M.menu then
  M.menu:setIcon(M.faceIdle, false)
  M.menu:setTooltip("Dictation: hold Fn and talk")
  M.menu:setMenu(function()
    local words, wpm = M.weekStats()
    local items = {
    { title = "Hold Fn and talk · double-tap Fn for hands-free", disabled = true },
    { title = string.format("This week: %s words%s", words, wpm > 0 and (" · about " .. wpm .. " a minute") or ""), disabled = true },
    { title = "-" },
    { title = "Search what I've dictated  (Control-Option-H)", fn = history },
    { title = (M.prompter and M.prompter.win) and "Turn off the teleprompter  (Control-Option-T)" or "Teleprompter  (Control-Option-T)",
      disabled = not M.prompter,
      fn = function() if M.prompter then M.prompter.open() end end },
    { title = "-" },
    table.unpack(meetings and meetings.menuItems() or {}),
  }
  -- 15 Dec 2026, her order: the call tools come right after Search; history and word lists sit below them.
  local wordTools = {
    { title = "-" },
    { title = historyPaused() and "Resume dictation history" or "Pause dictation history", fn = function()
      hs.settings.set("earshot.historyPaused", not historyPaused())
      hs.alert.show(historyPaused() and "Dictation history paused: nothing new is saved." or "Dictation history is back on.")
    end },
    { title = "Clear dictation history…", fn = function()
      if hs.dialog.blockAlert("Clear everything you've dictated?", "This deletes history.txt's contents on this Mac. "
          .. "It can't be undone.", "Clear it", "Cancel") ~= "Clear it" then return end
      local f = io.open(HISTORY, "w"); if f then f:close() end
      hs.alert.show("Dictation history cleared.")
    end },
    { title = "Add the highlighted word to my word list", fn = addWord },
    { title = "Edit my word list", fn = function() open(HERE .. "/words.txt", true) end },
    { title = "Edit my snippets", fn = function() open(HERE .. "/snippets.txt", true) end },
    { title = "Edit my transcript spelling fixes", fn = function() open(HERE .. "/fixes.txt", true) end },
  }
  for _, item in ipairs(wordTools) do table.insert(items, item) end
  if hs.fs.attributes(RETRY) then                                    -- a clip that didn't turn into words
    table.insert(items, 5, { title = "Try my last dictation again", fn = function()
      if working then hs.alert.show("Still writing the last one"); return end
      targets[RETRY] = focusNow(); working = true; transcribe(RETRY)
    end })
  end
  -- Meetings (meetings.lua) adds its own lines; the restart and settings lines stay last.
  local tail = {
    { title = "-" },
    { title = "What's new", menu = whatsNew() },
    { title = "Restart dictation", fn = hs.reload },
    { title = "Hammerspoon settings", fn = hs.openPreferences },
  }
  for _, item in ipairs(tail) do table.insert(items, item) end
  return items
  end)
end
M.listening = function(on) if M.menu then M.menu:setIcon(on and M.faceListening or M.faceIdle, false) end end
M.busy = function() return rec ~= nil or (M.prompter ~= nil and M.prompter.busy()) end
-- (the meeting recorder skips its prompt while you dictate or read to the teleprompter)

-- Keep the model warm: every 2.5 minutes a 1.5-second test clip, skipped while you're dictating.
M.warm = hs.timer.doEvery(150, function()
  if rec or working then return end
  hs.task.new("/usr/bin/curl", function(code)
    -- 9 Dec 2026: a server can also get stuck while starting and never open its port. curl then says it couldn't
    -- connect (7) rather than timing out (28), and nothing restarted it. Given 90 seconds to start, that counts too.
    if rec or working then return end
    if code == 28 then restartServer("the warm-up clip got no answer")
    elseif code == 7 and hs.timer.secondsSinceEpoch() - serverSince > 90 then restartServer("it never started listening") end
  end, { "-s", "-m", "20", "-o", "/dev/null", "-F", "file=@" .. WARM,
    "-F", "response_format=text", "-F", "audio_ctx=512", "http://127.0.0.1:" .. PORT .. "/inference" }):start()
end)

-- Self-repair. macOS quietly switches off an event tap whenever Hammerspoon is slow for a moment, and nothing
-- switches it back on, so Fn just stops working until a restart. Every 5 seconds this turns the Fn listener
-- back on if it's off, and restarts the speech server or the recorder if either has stopped.
M.watchdog = hs.timer.doEvery(5, function()
  if not M.tap:isEnabled() then M.tap:start(); print("dictation: Fn listener was off, turned it back on") end
  if not rec and not working then
    if not (server and server:isRunning()) then startServer(); print("dictation: restarted the speech server") end
    if not (recorder and recorder:isRunning()) then startRecorder() end
  end
end)

startServer()
startRecorder()
M.tap:start()
hs.alert.show("Dictation ready: hold Fn and talk")
-- The teleprompter (prompter.lua, 9 Dec 2026): read a script aloud and it follows your voice. Control-Option-T.
if hs.fs.attributes(HERE .. "/prompter.lua") then
  local ok, p = pcall(dofile, HERE .. "/prompter.lua")
  if ok then M.prompter = p else print("dictation: the teleprompter didn't load: " .. tostring(p)) end
end

return M
