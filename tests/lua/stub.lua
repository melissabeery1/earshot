-- A stand-in for Hammerspoon, enough to load dictation.lua and meetings.lua in plain Lua and drive them: no menu
-- bar, no microphone, no real clipboard, nothing on screen. Anything not written out here is a harmless no-op that
-- returns itself, so setup code (menus, timers, hotkeys) runs without doing anything.
local S = { alerts = {}, dialogs = {}, timers = {}, posts = {}, tasks = {}, pasted = {}, keystrokes = {} }

-- JSON, small and strict enough for the tests.
local json = {}
do
  local function skip(s, i) return s:find("[^%s]", i) or #s + 1 end
  local decode
  local function str(s, i)
    local out, j = {}, i + 1
    while true do
      local c = s:sub(j, j)
      if c == "" then error("bad json string") end
      if c == '"' then return table.concat(out), j + 1 end
      if c == "\\" then
        local n = s:sub(j + 1, j + 1)
        local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
        if n == "u" then out[#out + 1] = utf8.char(tonumber(s:sub(j + 2, j + 5), 16)); j = j + 6
        else out[#out + 1] = map[n]; j = j + 2 end
      else out[#out + 1] = c; j = j + 1 end
    end
  end
  function decode(s, i)
    i = skip(s, i)
    local c = s:sub(i, i)
    if c == "{" then
      local t = {}; i = skip(s, i + 1)
      if s:sub(i, i) == "}" then return t, i + 1 end
      while true do
        local k; k, i = str(s, skip(s, i)); i = skip(s, i)
        if s:sub(i, i) ~= ":" then error("bad json object") end
        t[k], i = decode(s, i + 1); i = skip(s, i)
        local d = s:sub(i, i); i = i + 1
        if d == "}" then return t, i end
        if d ~= "," then error("bad json object") end
      end
    elseif c == "[" then
      local t = {}; i = skip(s, i + 1)
      if s:sub(i, i) == "]" then return t, i + 1 end
      while true do
        t[#t + 1], i = decode(s, i); i = skip(s, i)
        local d = s:sub(i, i); i = i + 1
        if d == "]" then return t, i end
        if d ~= "," then error("bad json array") end
      end
    elseif c == '"' then return str(s, i)
    elseif s:sub(i, i + 3) == "true" then return true, i + 4
    elseif s:sub(i, i + 4) == "false" then return false, i + 5
    elseif s:sub(i, i + 3) == "null" then return nil, i + 4
    else
      local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
      if not num or num == "" then error("bad json value") end
      return tonumber(num), i + #num
    end
  end
  function json.decode(s)
    local v, i = decode(s, 1)
    if skip(s, i) <= #s then error("trailing json") end
    return v
  end
  local function enc(v)
    local t = type(v)
    if t == "table" then
      if #v > 0 or next(v) == nil then
        local out = {}
        for _, x in ipairs(v) do out[#out + 1] = enc(x) end
        return "[" .. table.concat(out, ",") .. "]"
      end
      local out = {}
      for k, x in pairs(v) do out[#out + 1] = enc(tostring(k)) .. ":" .. enc(x) end
      return "{" .. table.concat(out, ",") .. "}"
    elseif t == "string" then
      return '"' .. v:gsub('[%c"\\]', function(c)
        return ({ ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n" })[c] or string.format("\\u%04x", c:byte())
      end) .. '"'
    elseif t == "boolean" or t == "number" then return tostring(v)
    else return "null" end
  end
  json.encode = enc
end
S.json = json

local function sh(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function stat(path, follow)
  local p = io.popen("/usr/bin/stat " .. (follow and "-L " or "") .. "-f '%HT|%m' " .. sh(path) .. " 2>/dev/null")
  local out = p:read("*l"); p:close()
  if not out then return nil end
  local kind, mod = out:match("^(.-)|(%d+)$")
  local mode = ({ ["Regular File"] = "file", ["Directory"] = "directory", ["Symbolic Link"] = "link" })[kind] or kind
  return { mode = mode, modification = tonumber(mod) }
end

-- The no-op that answers to anything.
local function stub(name)
  local t = {}
  return setmetatable(t, {
    __index = function(_, k) local v = stub(name .. "." .. k); rawset(t, k, v); return v end,
    __call = function(self) return self end,
    __concat = function(a, b) return tostring(type(a) == "table" and "" or a) .. tostring(type(b) == "table" and "" or b) end,
  })
end

hs = stub("hs")
hs.json = {
  read = function(path)
    local f = io.open(path); if not f then return nil end
    local s = f:read("*a"); f:close()
    local ok, v = pcall(json.decode, s)
    return ok and v or nil
  end,
  decode = json.decode,
  encode = function(v)                       -- like Hammerspoon's: a table only, or it's an error
    if type(v) ~= "table" then error("incorrect type '" .. type(v) .. "' for argument 1 (expected table)", 2) end
    return json.encode(v)
  end,
  write = function(v, path) local f = io.open(path, "w"); f:write(json.encode(v)); f:close(); return true end,
}
hs.fs = {
  attributes = function(path, field) local a = stat(path, true); if a and field then return a[field] end; return a end,
  symlinkAttributes = function(path) return stat(path, false) end,
  mkdir = function(path) return os.execute("mkdir " .. sh(path) .. " 2>/dev/null") end,
  dir = function(path)
    local p = io.popen("ls -a " .. sh(path) .. " 2>/dev/null")
    local names = {}
    for l in p:lines() do names[#names + 1] = l end
    p:close()
    local i = 0
    return function() i = i + 1; return names[i] end, nil
  end,
}
hs.alert = { show = function(msg) S.alerts[#S.alerts + 1] = msg end }
hs.dialog = { blockAlert = function(title, text, a, b)
  S.dialogs[#S.dialogs + 1] = { title = title, text = text, buttons = { a, b } }
  return table.remove(S.answers or {}, 1) or b
end }
hs.timer = setmetatable({
  doAfter = function(secs, fn)
    local t = { secs = secs, fn = fn, stopped = false }
    function t:stop() self.stopped = true end
    S.timers[#S.timers + 1] = t
    return t
  end,
  secondsSinceEpoch = function() return S.now or os.time() end,
  usleep = function() end,
}, { __index = function(t, k) local v = stub("hs.timer." .. k); rawset(t, k, v); return v end })
function S.runTimers()                       -- fire every waiting timer once, in order
  local due = S.timers; S.timers = {}
  for _, t in ipairs(due) do if not t.stopped then t.fn() end end
end
hs.task = { new = function(path, done, a, b)
  local args = type(a) == "table" and a or b
  local t = { path = path, args = args or {}, done = done, stream = type(a) == "function" and a or nil }
  function t:start() S.tasks[#S.tasks + 1] = self; return self end
  function t:isRunning() return true end
  function t:terminate() self.terminated = true; return self end
  function t:setInput() return self end
  function t:setEnvironment() return self end
  return t
end }
hs.http = { asyncPost = function(url, body, headers, fn) S.posts[#S.posts + 1] = { url = url, body = body, fn = fn } end }
hs.settings = { store = {} }
hs.settings.get = function(k) return hs.settings.store[k] end
hs.settings.set = function(k, v) hs.settings.store[k] = v end

-- The clipboard, with a change count like the real one.
local board = { items = {}, count = 0 }
S.board = board
hs.pasteboard = {
  readAllData = function() local c = {}; for k, v in pairs(board.items) do c[k] = v end; return c end,
  writeAllData = function(t) board.items = {}; for k, v in pairs(t) do board.items[k] = v end; board.count = board.count + 1; return true end,
  setContents = function(s) board.items = { ["public.utf8-plain-text"] = s }; board.count = board.count + 1; return true end,
  getContents = function() return board.items["public.utf8-plain-text"] end,
  clearContents = function() board.items = {}; board.count = board.count + 1 end,
  changeCount = function() return board.count end,
}
-- The app in front, and secure typing.
S.front = { pid = 100, name = "Notes", win = 1 }
hs.application = setmetatable({ frontmostApplication = function()
  return { pid = function() return S.front.pid end, name = function() return S.front.name end }
end }, { __index = function(t, k) local v = stub("hs.application." .. k); rawset(t, k, v); return v end })
-- Which app turned secure typing on (S.securePid); nil means it can't be told, so it counts as the app you're in.
S.executed = {}
hs.execute = function(cmd)
  S.executed[#S.executed + 1] = cmd
  if cmd:find("ioreg") then return S.securePid and ('"kCGSSessionSecureInputPID"=' .. S.securePid) or "", true end
  return "", true
end
hs.application.applicationForPID = function(pid) return { name = function() return "app " .. pid end } end
hs.window = { focusedWindow = function() return { id = function() return S.front.win end } end }
hs.eventtap = setmetatable({
  isSecureInputEnabled = function() return S.secure == true end,
  keyStroke = function(mods, key)
    S.keystrokes[#S.keystrokes + 1] = key
    if key == "v" then S.pasted[#S.pasted + 1] = { app = S.front.name, text = board.items["public.utf8-plain-text"] } end
  end,
}, { __index = function(t, k) local v = stub("hs.eventtap." .. k); rawset(t, k, v); return v end })

-- The focused text box (S.box: an id, or nil when none can be told), whether you're typing (S.idle seconds), and
-- notifications. The same id gives back the same element, so == works as it does for real elements.
S.box, S.idle, S.notes = 1, 60, {}
local boxes = {}
local function element(id)
  if not boxes[id] then
    boxes[id] = { attributeValue = function(_, k)                  -- S.keysWin: the window the box is in, if it can be told
                    if k == "AXRole" then return "AXTextArea" end
                    if k == "AXWindow" and S.keysWin then
                      return { asHSWindow = function() return { id = function() return S.keysWin end } end }
                    end
                  end,
                  isAttributeSettable = function() return true end }
  end
  return boxes[id]
end
local function focused() return { attributeValue = function(_, k) if k == "AXFocusedUIElement" and S.box then return element(S.box) end end } end
hs.axuielement = { systemWideElement = focused, applicationElement = focused }
hs.host = { idleTime = function() return S.idle end }
hs.notify = { new = function(a, b)                                  -- new(attributes) or new(fn, attributes)
  local t = type(a) == "table" and a or b or {}
  local n = { send = function(self) S.notes[#S.notes + 1] = t.informativeText; return self end }
  return setmetatable(n, { __index = function() return function(self) return self end end })
end }

S.stub = stub
return S
