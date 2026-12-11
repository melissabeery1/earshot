-- The teleprompter (9 Dec 2026). Paste a script, press Start, read it out loud: the text follows your voice.
-- Control-Option-T, or the face menu > Teleprompter.
--
-- It hangs from the top of the screen around the camera, a black panel like part of the Mac, so your eyes stay
-- near the lens; the words you're on glow amber and a small light under the camera breathes with your voice.
-- While you read, the microphone goes to the speech server dictation already keeps running, a few seconds at a
-- time; what it hears is matched against the script, and the line you're on stays in the glow. Pause and it waits; skip a sentence or
-- go back to redo one and it finds you. Or choose Scroll steadily for a plain teleprompter at a set speed.
--
-- Everything stays on this Mac. The sound is kept in one temporary file while you read and deleted when you stop;
-- nothing you read is saved anywhere but the script box itself.
-- Loaded by dictation.lua.

local P = {}
local HERE = (debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$"))
local PORT = 8178                          -- the dictation speech server (dictation.lua)
local FFMPEG = "/opt/homebrew/bin/ffmpeg"
local RATE = 32000                         -- bytes a second: 16 kHz, 16-bit, one channel
local LIVE = (os.getenv("TMPDIR") or "/tmp/") .. "earshot-prompter.raw"
local LISTEN_SECONDS = 4                   -- how much of the latest sound each check hears

------------------------------------------------------------------ words
local NUMBERS = { ["0"] = "zero", ["1"] = "one", ["2"] = "two", ["3"] = "three", ["4"] = "four", ["5"] = "five",
  ["6"] = "six", ["7"] = "seven", ["8"] = "eight", ["9"] = "nine", ["10"] = "ten", ["11"] = "eleven",
  ["12"] = "twelve", ["20"] = "twenty", ["30"] = "thirty", ["40"] = "forty", ["50"] = "fifty", ["100"] = "hundred" }

-- One word as the matcher sees it: lower case, letters and digits only ("Don't," -> "dont"), small numbers spelled.
function P.norm(w)
  w = w:lower():gsub("’", ""):gsub("'", ""):gsub("[^%w]", "")
  return NUMBERS[w] or w
end

-- The script as shown (tokens: each word with its punctuation, and whether a new line or paragraph starts there)
-- and as matched (words: normalised, each pointing back to its token; "AI-powered" is two words, one token).
-- What a blog or social page puts under a post, left behind when it's copied with the post (11 Dec 2026: a
-- Substack post ended in "4 Likes ∙ 1 Restack Comments Write a comment...", so the end was 18 words past the
-- last thing read aloud and the teleprompter never wrapped). Lines like these at the very end are left out.
-- Only a footer is cut: a run of these lines at the very end, and only if it has at least one line that a page
-- puts there and a script never would ("4 Likes", "1 Restack", "Write a comment..."). A script that ends on a
-- word like "Share", "Subscribe" or "Comments" on its own keeps it (11 Dec 2026 review).
local FOOTER = { "^%d+ likes?$", "^%d+ restacks?$", "^restacks?$", "^%d+ comments?$", "^%d+ shares?$",
  "^write a comment%.*$", "^leave a comment%.*$", "^add a comment%.*$", "^write your reply$", "^write your reply rules$",
  "^set standards for community behaviou?r$", "^discussion about this post$" }
local MAYBE = { "^likes?$", "^∙$", "^·$", "^•$", "^|$", "^comments?$", "^share$", "^subscribe$", "^reply$",
  "^top$", "^latest$", "^discussions?$" }
local function any(l, pats) for _, p in ipairs(pats) do if l:match(p) then return true end end end
function P.trimEnd(text)
  local lines = {}
  for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
  local cut, footer = #lines, false
  while cut > 0 do
    local l = lines[cut]:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if l == "" or any(l, MAYBE) then
    elseif any(l, FOOTER) then footer = true
    else break end
    cut = cut - 1
  end
  if not footer then                                                 -- no footer: only blank lines go
    cut = #lines
    while cut > 0 and lines[cut]:match("^%s*$") do cut = cut - 1 end
  end
  return table.concat(lines, "\n", 1, cut)
end

function P.parse(text)
  local tokens, words = {}, {}
  text = P.trimEnd((text or ""):gsub("\r\n?", "\n"))
  local pos, brk = 1, 0
  while true do
    local s, e = text:find("%S+", pos)
    if not s then break end
    if text:sub(s, e):match("^[%(%[<]?https?://") or text:sub(s, e):match("^[%(%[<]?www%.") then
      pos = e + 1; goto continue                                    -- a web address isn't read aloud: left out
    end
    local gap = text:sub(pos, s - 1)
    local _, nl = gap:gsub("\n", "")
    brk = (#tokens == 0) and 0 or (nl >= 2 and 2 or nl)
    tokens[#tokens + 1] = { t = text:sub(s, e), br = brk }
    for part in text:sub(s, e):gmatch("[^%-–—/]+") do
      local n = P.norm(part)
      if n ~= "" then words[#words + 1] = { n = n, tok = #tokens } end
    end
    pos = e + 1
    ::continue::
  end
  return tokens, words
end

function P.heard(text)
  text = (text or ""):gsub("%[[^%]]*%]", " "):gsub("%([^%)]*%)", " ")   -- Whisper's notes: [BLANK_AUDIO], (music)
  local out = {}
  for w in text:gmatch("%S+") do
    for part in w:gmatch("[^%-–—/]+") do
      local n = P.norm(part)
      if n ~= "" then out[#out + 1] = n end
    end
  end
  return out
end

local function lev(a, b)
  if math.abs(#a - #b) > 2 then return 3 end
  local prev = {}
  for j = 0, #b do prev[j] = j end
  for i = 1, #a do
    local cur = { [0] = i }
    for j = 1, #b do
      cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a:sub(i, i) == b:sub(j, j) and 0 or 1))
    end
    prev = cur
  end
  return prev[#b]
end

-- Close enough to be the same word as heard: exact, or a small slip on a longer word ("colour"/"color").
function P.same(a, b)
  if a == b then return true end
  if #a < 4 or #b < 4 then return false end
  return lev(a, b) <= (math.min(#a, #b) >= 7 and 2 or 1)
end

-- Where are you? script: the words from P.parse; pos: the next word to read; heard: P.heard of the latest few
-- seconds. Returns the new next word, or nil if what was heard doesn't place you anywhere with confidence.
-- Each place a little behind to well ahead of pos is tried as where you stopped, walking back through what was
-- heard; the place with the most words matching in order wins, nearer places breaking ties. Going back takes more
-- proof than going on, so a common word can't throw you back a paragraph.
function P.follow(script, pos, heard)
  local n = #heard
  if n == 0 or #script == 0 then return nil end
  local tail = {}
  for i = math.max(1, n - 11), n do tail[#tail + 1] = heard[i] end
  n = #tail
  local best, bestScore
  for e = math.max(1, pos - 25), math.min(#script, pos + 60) do
    if P.same(tail[n], script[e].n) or (n > 1 and P.same(tail[n - 1], script[e].n)) then
      local i, j, matched, misses = n, e, 0, 0
      while i >= 1 and j >= 1 and j > e - 24 and misses <= 3 do
        if P.same(tail[i], script[j].n) then matched = matched + 1; i = i - 1; j = j - 1
        elseif j > 1 and P.same(tail[i], script[j - 1].n) then misses = misses + 1; j = j - 1     -- a word you skipped
        elseif i > 1 and P.same(tail[i - 1], script[j].n) then misses = misses + 1; i = i - 1     -- a word you added
        else misses = misses + 1; i = i - 1; j = j - 1 end
      end
      local next_ = e + 1
      local back = next_ < pos - 2
      local need = back and 4 or ((n <= 3 and next_ <= pos + 8) and math.min(2, n) or 3)
      if matched >= need then
        local score = matched - misses * 0.5 - math.abs(next_ - pos) * (back and 0.06 or 0.02)
        if not bestScore or score > bestScore then best, bestScore = next_, score end
      end
    end
  end
  return best
end

------------------------------------------------------------------ the microphone
-- Which input is the MacBook's own microphone. Asked once in the background when Earshot loads (asking while you
-- wait froze Hammerspoon, and dictation with it, for as long as ffmpeg took). Until it answers: the default input.
P.mic = "default"
P.findMic = hs.task and hs.task.new(FFMPEG, function(_, out, err)
  local audio = ((out or "") .. (err or "")):match("audio devices:(.*)$") or ""
  for idx, name in audio:gmatch("%[(%d+)%] ([^\n]+)") do
    if name:find("MacBook") or name:find("Built%-in") then P.mic = idx; return end
  end
end, { "-hide_banner", "-f", "avfoundation", "-list_devices", "true", "-i", "" })
if P.findMic then P.findMic:start() end

local function wavHeader(n)
  local function le(v, k) local s = "" for _ = 1, k do s = s .. string.char(v % 256); v = v // 256 end return s end
  return "RIFF" .. le(36 + n, 4) .. "WAVEfmt " .. le(16, 4) .. le(1, 2) .. le(1, 2) .. le(16000, 4) .. le(32000, 4)
    .. le(2, 2) .. le(16, 2) .. "data" .. le(n, 4)
end

-- How loud the last tenth of a second was, 0 to 1, for the light that breathes with your voice.
local function loudness(f, size)
  local n = math.min(size, 3200)
  n = n - n % 2
  if n < 200 then return 0 end
  f:seek("set", size - n)
  local pcm = f:read(n) or ""
  local sum, count = 0, 0
  for i = 1, #pcm - 1, 8 do                                         -- every fourth sample is plenty
    local v = string.unpack("<i2", pcm, i)
    sum = sum + v * v; count = count + 1
  end
  if count == 0 then return 0 end
  return math.min(1, math.sqrt(sum / count) / 6000)
end

------------------------------------------------------------------ the look
-- Two shapes in one window. The script: a dark card under the menu bar to paste into. Reading: a black panel that
-- hangs from the top edge of the screen, around the camera, like part of the Mac; the words you're on glow amber,
-- what you've read fades away above, and a small light under the camera breathes with your voice.
local win, st
local CSS = [[
  @font-face{font-family:Italiana;src:url('fonts/Italiana-Regular.ttf')}
  :root{--size:34px;--notch:37px;--ink:#FBF7F0;--mut:#8D857C;--acc:#F2B35B;--rose:#E0785A}
  *{box-sizing:border-box} html,body{margin:0;height:100%;background:transparent;overflow:hidden;
    font-family:-apple-system,"SF Pro Text",sans-serif;-webkit-font-smoothing:antialiased;color:var(--ink)}
  button{font:600 13px -apple-system,sans-serif;border-radius:999px;border:1px solid rgba(255,255,255,.14);
    background:rgba(255,255,255,.06);color:var(--ink);padding:9px 18px;cursor:pointer;transition:background .2s,border-color .2s}
  button:hover{background:rgba(255,255,255,.12);border-color:rgba(255,255,255,.24)}

  /* the script card */
  /* it hangs from the top of the screen around the camera, in the same black as the menu bar strip, so it reads
     as part of the screen rather than a window floating over it. It slides down when it opens. */
  #edit{position:absolute;left:22px;right:22px;top:0;bottom:30px;border-radius:0 0 34px 34px;display:flex;
    flex-direction:column;gap:16px;padding:calc(var(--notch) + 22px) 30px 24px;
    background:radial-gradient(90% 60% at 50% 0,rgba(242,179,91,.08),transparent 70%),#000;
    box-shadow:0 18px 50px rgba(0,0,0,.4);transform:translateY(-102%);transition:transform .5s cubic-bezier(.2,.8,.2,1)}
  #edit.in{transform:none}
  #edit:before,#edit:after{content:'';position:absolute;top:0;width:22px;height:22px}
  #edit:before{left:-22px;background:radial-gradient(circle at 0 100%,transparent 21.5px,#000 22px)}
  #edit:after{right:-22px;background:radial-gradient(circle at 100% 100%,transparent 21.5px,#000 22px)}
  #edit header{display:flex;align-items:baseline;gap:16px}
  #edit h1{margin:0;font:400 34px/1 Italiana,serif;letter-spacing:.04em}
  #edit header .sub{color:var(--mut);font-size:13px;flex:1}
  #edit .x{width:30px;height:30px;padding:0;font-size:15px;line-height:1;color:var(--mut)}
  #edit textarea{flex:1;width:100%;resize:none;background:rgba(255,255,255,.035);color:var(--ink);
    border:1px solid rgba(255,255,255,.08);border-radius:16px;padding:20px 22px;outline:none;
    font:400 21px/1.6 ui-serif,"New York",Georgia,serif;transition:border-color .2s}
  #edit textarea:focus{border-color:rgba(242,179,91,.55)}
  #edit textarea::placeholder{color:#5F5953}
  .row{display:flex;align-items:center;gap:14px;flex-wrap:wrap;font-size:13px;color:var(--mut)}
  .row .grow{flex:1}
  .seg{display:inline-flex;border:1px solid rgba(255,255,255,.12);border-radius:999px;padding:3px}
  .seg button{border:0;background:transparent;color:var(--mut);padding:7px 15px}
  .seg button.on{background:rgba(255,255,255,.1);color:var(--ink)}
  button.go{background:linear-gradient(135deg,var(--acc),var(--rose));border:0;color:#1B120B;padding:11px 28px;
    box-shadow:0 6px 24px rgba(242,179,91,.25)}
  button.go:hover{filter:brightness(1.06)}

  /* reading: the panel under the camera */
  #pill{position:absolute;left:22px;right:22px;top:0;bottom:0;background:#000;border-radius:0 0 34px 34px;display:none;
    transform:translateY(-102%);transition:transform .5s cubic-bezier(.2,.8,.2,1);box-shadow:0 18px 50px rgba(0,0,0,.35)}
  #pill.in{transform:none}
  #pill:before,#pill:after{content:'';position:absolute;top:0;width:22px;height:22px}
  #pill:before{left:-22px;background:radial-gradient(circle at 0 100%,transparent 21.5px,#000 22px)}
  #pill:after{right:-22px;background:radial-gradient(circle at 100% 100%,transparent 21.5px,#000 22px)}
  #strip{position:absolute;left:0;right:0;top:0;height:var(--notch);display:flex;align-items:center;padding:0 26px;
    font-size:11px;letter-spacing:.06em;color:#6E675F}
  #strip .grow{flex:1}
  #state{white-space:nowrap} #state b{color:#B9B1A6;font-weight:600}
  #tools{display:flex;gap:6px;opacity:0;transition:opacity .25s}
  #pill:hover #tools{opacity:1}
  #done{margin-left:10px;padding:3px 12px;font-size:11px;color:#E8E0D4;background:rgba(255,255,255,.12);border-color:rgba(255,255,255,.18)}
  #done:hover{background:rgba(242,179,91,.3)}
  #tools button{padding:3px 10px;font-size:11px;background:rgba(255,255,255,.07);border-color:rgba(255,255,255,.1)}
  #light{position:absolute;left:50%;top:calc(var(--notch) + 7px);width:7px;height:7px;margin-left:-3.5px;border-radius:50%;
    background:var(--acc);box-shadow:0 0 10px var(--acc);transition:transform .1s linear,background .3s}
  #light.off{background:#4A453F;box-shadow:none}
  #stage{position:absolute;left:0;right:0;top:calc(var(--notch) + 18px);bottom:16px;overflow:hidden;
    -webkit-mask-image:linear-gradient(transparent,#000 22%,#000 78%,transparent)}
  #glow{position:absolute;width:340px;height:calc(var(--size) * 2.1);border-radius:50%;pointer-events:none;
    background:radial-gradient(closest-side,rgba(242,179,91,.95),rgba(224,120,90,.6) 52%,transparent);
    filter:blur(20px);opacity:.8;transition:left .55s cubic-bezier(.2,.7,.2,1),top .55s cubic-bezier(.2,.7,.2,1),opacity .4s}
  #text{position:relative;padding:0 6%;font:500 var(--size)/1.45 ui-serif,"New York",Georgia,serif;letter-spacing:.005em;
    text-align:center;will-change:transform;transition:transform .55s cubic-bezier(.2,.7,.2,1)}
  #text.steady,#glow.steady{transition:none}
  #text span{cursor:pointer;color:rgba(251,247,240,.62);transition:color .45s}
  #text span.read{color:rgba(251,247,240,.24)}
  #text span.now{color:#fff;text-shadow:0 0 22px rgba(242,179,91,.45)}
  #text .gap{display:block;height:.5em}
  #count{position:absolute;inset:var(--notch) 0 0 0;display:none;align-items:center;justify-content:center;
    font:300 calc(var(--size) * 2.6)/1 ui-serif,"New York",serif;color:var(--acc);text-shadow:0 0 30px rgba(242,179,91,.6)}
  #end{position:absolute;inset:var(--notch) 0 0 0;display:none;align-items:center;justify-content:center;
    font:400 calc(var(--size) * 1.05)/1 Italiana,serif;letter-spacing:.06em;color:var(--acc)}
  /* the wrap: a martini swings in for a toast, then the panel slides back up and goes away */
  #end .martini{height:calc(var(--size) * 2.9);margin-right:calc(var(--size) * .35);margin-top:calc(var(--size) * -.3);overflow:visible;
    transform-origin:50% 88%;opacity:0;filter:drop-shadow(0 0 14px rgba(242,179,91,.35))}
  #end .glass,#end .pick{fill:none;stroke:url(#gold);stroke-width:2.6;stroke-linecap:round;stroke-linejoin:round}
  #end .pick{stroke-width:1.8}
  #end .drink{fill:rgba(242,179,91,.22)}
  #end .olive{fill:#8C9A45} #end .pimento{fill:#E0785A}
  #end .spark{fill:#F6C98A;opacity:0;transform-box:fill-box;transform-origin:center}
  #end span{opacity:0}
  #end.show .martini{animation:toast 1.2s cubic-bezier(.3,1.5,.5,1) forwards}
  #end.show span{animation:rise .9s .3s ease-out forwards}
  #end.show .spark{animation:twinkle 1.4s .7s ease-in-out infinite}
  #end.show .s2{animation-delay:1.1s}
  @keyframes toast{0%{opacity:0;transform:translateY(14px) rotate(-22deg) scale(.8)}
    55%{opacity:1;transform:translateY(-3px) rotate(9deg) scale(1.02)}100%{opacity:1;transform:rotate(-3deg)}}
  @keyframes rise{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:none}}
  @keyframes twinkle{0%,100%{opacity:0;transform:scale(.4)}50%{opacity:1;transform:scale(1.1)}}
]]

local JS = [[
const post = m => window.webkit.messageHandlers.prompter.postMessage(m);
const $ = id => document.getElementById(id);
let spans = [], mode = 'voice', chosen = 'voice', size = 34, speed = 40, paused = false, reading = false;
let conf = 0, wps = 2.4, speaking = false, upd = 0, lag = 1, y = 0, shown = -1, last = 0, endAt = 0, counting = false;
let drift = 0, lastVoice = 0;   // words past the last confirmed place, while the mic hears you talking
let gen = 0;   // moves on with every jump, pause, finish or new run, so an answer to an older one can't move the text
function wordsIn(t){ return (t.match(/\S+/g) || []).length }
function sum(){
  const n = wordsIn($('script').value), s = Math.round(n / 2.4);
  $('sum').textContent = n ? n + ' words · about ' + (s >= 60 ? Math.floor(s/60) + ' min ' + (s%60) + ' s' : s + ' s') + ' out loud' : '';
}
function setMode(m){ mode = chosen = m; document.querySelectorAll('.seg button').forEach(b => b.classList.toggle('on', b.dataset.m === m)) }
function setSize(s){ size = Math.max(22, Math.min(72, s)); document.documentElement.style.setProperty('--size', size + 'px') }
function wantHeight(){ return Math.round(parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--notch')) + 18 + size * 1.45 * 3.3 + 16) }
function start(){
  const text = $('script').value;
  if(!wordsIn(text)){ $('script').focus(); return }
  post({start: true, script: text, mode: chosen, size: size, speed: speed, height: wantHeight()});
}
function edit(){
  reading = false; endAt = 0; gen++; $('pill').classList.remove('in');      // endAt = 0 also cancels a pending close
  setTimeout(() => { $('pill').style.display = 'none'; $('end').style.display = 'none'; post({stop: true}) }, 420);
}
function show(list, m, notch){
  document.documentElement.style.setProperty('--notch', notch + 'px');
  gen++; mode = m; reading = true; paused = false; conf = 0; y = 0; shown = -1; speaking = false; endAt = 0; drift = 0;
  $('end').style.display = 'none'; $('end').classList.remove('show'); $('stage').style.opacity = 1;
  const t = $('text'); t.innerHTML = ''; spans = [];
  t.className = $('glow').className = mode === 'steady' ? 'steady' : '';
  t.style.transform = 'translateY(0)';
  list.forEach((k, i) => {
    if(k.br === 2) t.appendChild(Object.assign(document.createElement('span'), {className: 'gap'}));
    else if(k.br === 1) t.appendChild(document.createElement('br'));
    const s = document.createElement('span'); s.textContent = k.t; s.onclick = () => jump(i);
    t.appendChild(s); t.appendChild(document.createTextNode(' ')); spans.push(s);
  });
  $('edit').style.display = 'none'; $('edit').classList.remove('in'); $('pill').style.display = 'block'; $('end').style.display = 'none';
  requestAnimationFrame(() => requestAnimationFrame(() => $('pill').classList.add('in')));
  status(); light(0);
  let n = 3; counting = true; $('count').style.display = 'flex'; $('count').textContent = n; $('stage').style.opacity = 0;
  const c = setInterval(() => {
    n--;
    if(n > 0) $('count').textContent = n;
    else { clearInterval(c); counting = false; $('count').style.display = 'none'; $('stage').style.opacity = 1; last = performance.now(); post({go: true, gen}) }
  }, 850);
}
function back(){ $('pill').style.display = 'none'; $('edit').style.display = 'flex'; requestAnimationFrame(() => requestAnimationFrame(() => $('edit').classList.add('in'))); $('script').focus() }
function status(text){
  const how = mode === 'voice' ? '<b>Following your voice</b>' : '<b>Scrolling</b> · ' + speed + ' · [ ] slower, faster';
  $('state').innerHTML = paused ? '<b>Paused</b> · Space to carry on' : (text || how);
  $('light').classList.toggle('off', paused || mode !== 'voice');
}
function light(v){ if(v > 0.1) lastVoice = performance.now(); $('light').style.transform = 'scale(' + (1 + Math.min(1, v) * 1.4).toFixed(2) + ')' }
function follow(t, w, sp, lg, g){ if(g !== gen) return; conf = t; wps = w; speaking = sp; lag = lg; upd = performance.now(); drift = sp ? Math.min(wps * lg, 6) : 0 }
function steadyNow(why){ mode = 'steady'; $('text').className = $('glow').className = 'steady'; status(why) }
function lineTop(i){ const s = spans[Math.max(0, Math.min(spans.length - 1, i))]; return s ? s.offsetTop : 0 }
function jump(i){
  i = Math.max(0, Math.min(spans.length - 1, i));
  conf = i; upd = performance.now(); speaking = false; drift = 0; endAt = 0; unwrap();
  if(mode === 'steady') y = lineTop(i);
  gen++; post({jump: i, gen});
}
// The end: the mic goes off at once, a martini comes out, then the panel slides back up and the teleprompter closes.
// Clicking a word or pressing an arrow before then cancels it and carries on reading from there.
function finish(){
  if(endAt) return; const at = endAt = performance.now(); gen++; post({finished: true, gen});
  setTimeout(() => { if(endAt !== at) return; $('stage').style.opacity = 0; $('end').style.display = 'flex'; $('end').classList.add('show') }, 1200);
  setTimeout(() => { if(endAt !== at) return; $('pill').classList.remove('in') }, 5200);
  setTimeout(() => { if(endAt !== at) return; post({close: true}) }, 5800);
}
function unwrap(){ $('end').style.display = 'none'; $('end').classList.remove('show'); $('stage').style.opacity = 1; $('pill').classList.add('in') }
setInterval(() => {
  if(!reading || !spans.length) return;
  const now = performance.now(), dt = (now - last) / 1000; last = now;
  let at;
  if(mode === 'voice'){
    // Between answers from the speech server, keep gliding at your pace while you're audibly talking (up to about
    // two lines), so a slow answer doesn't freeze the text; it settles back when the next answer says where you are.
    const voiced = now - lastVoice < 700 || (speaking && now - upd < 2500);
    if(voiced && !paused) drift = Math.min(drift + wps * dt, 14);
    at = Math.min(spans.length - 1, Math.floor(conf + drift));
    y = lineTop(at);
    // The end: hearing the very last word, or (9 Dec 2026, it never wrapped when the last words were missed or
    // changed) being on the last line or within 8 words of the end and then quiet for 2.5 seconds.
    // 11 Dec 2026: counting where the text has glided to as well, since the speech server can go slow at the end.
    const near = at >= spans.length - 9 || lineTop(conf) === lineTop(spans.length - 1);
    if(conf >= spans.length - 1 || (near && !paused && lastVoice && now - lastVoice > 2500 && now - upd > 2500)) finish();
  } else {
    if(!paused && !counting) y += speed * dt;
    at = 0; for(let i = 0; i < spans.length; i++){ if(spans[i].offsetTop <= y + 2) at = i; else break }
    conf = at;
    if(y > lineTop(spans.length - 1)){ y = lineTop(spans.length - 1); finish() }
  }
  const lineH = size * 1.45, mid = $('stage').clientHeight * 0.42 - lineH / 2;
  $('text').style.transform = 'translateY(' + (mid - y) + 'px)';
  const s = spans[at];
  if(s){
    const g = $('glow'), tx = $('text').offsetLeft;
    g.style.left = (s.offsetLeft + s.offsetWidth / 2 - 170) + 'px';
    g.style.top = (mid + lineH / 2 - g.offsetHeight / 2) + 'px';
    g.style.opacity = paused || counting || endAt ? 0 : .8;
  }
  if(at !== shown){
    spans.forEach((x, i) => { x.classList.toggle('read', i < conf); x.classList.toggle('now', i >= conf && x.offsetTop === lineTop(at)) });
    shown = at;
  }
}, 100);
function key(e){
  if(!reading){
    if(e.key === 'Enter' && e.metaKey){ e.preventDefault(); start() }
    else if(e.key === 'Escape') post({close: true});
    return;
  }
  if(e.key === 'Escape') edit();
  else if(e.key === ' '){ e.preventDefault(); paused = !paused; gen++; post({pause: paused, gen}); status() }
  else if(e.key === 'ArrowDown' || e.key === 'ArrowUp'){
    e.preventDefault();
    const t0 = lineTop(conf); let i = conf;
    if(e.key === 'ArrowDown'){ while(i < spans.length - 1 && spans[i].offsetTop <= t0) i++ }
    else { while(i > 0 && spans[i].offsetTop >= t0) i--; const t1 = lineTop(i); while(i > 0 && spans[i - 1].offsetTop === t1) i-- }
    jump(i);
  }
  else if(e.key === '=' || e.key === '+') resize(size + 3);
  else if(e.key === '-') resize(size - 3);
  else if(e.key === 'w') post({wider: true});
  else if(e.key === ']'){ speed = Math.min(200, speed + 5); status(); post({prefs: {speed}}) }
  else if(e.key === '['){ speed = Math.max(5, speed - 5); status(); post({prefs: {speed}}) }
}
function resize(s){ setSize(s); post({prefs: {size}, height: wantHeight()}) }
document.addEventListener('keydown', key);
]]

local function page(script, mode, size, speed, notch)
  local esc = (script or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
  return "<!doctype html><meta charset='utf-8'><style>" .. CSS .. [[</style>
<div id="edit">
  <header><h1>Teleprompter</h1><span class="sub">Read it out loud and it follows you. Everything stays on this Mac.</span>
    <button class="x" onclick="post({close:true})" title="Done (Esc)">✕</button></header>
  <textarea id="script" placeholder="Paste or type your script." oninput="sum()">]] .. esc .. [[</textarea>
  <div class="row">
    <button onclick="post({paste:true})">Paste what I copied</button>
    <span id="sum"></span><span class="grow"></span>
    <span class="seg"><button data-m="voice" onclick="setMode('voice')">Follow my voice</button><button data-m="steady" onclick="setMode('steady')">Scroll steadily</button></span>
    <button class="go" onclick="start()">Start &nbsp;⌘↩</button>
  </div>
</div>
<div id="pill">
  <div id="strip"><span id="state"></span><span class="grow"></span>
    <span id="tools"><button onclick="key({key:' ',preventDefault(){}})">Pause</button><button onclick="resize(size-3)">A−</button><button onclick="resize(size+3)">A+</button><button onclick="post({wider:true})">Wider</button><button onclick="edit()">Script</button></span>
    <button id="done" onclick="post({close:true})" title="Turn it off (Control-Option-T)">✕ Done</button></div>
  <div id="light" class="off"></div>
  <div id="stage"><div id="glow"></div><div id="text"></div></div>
  <div id="count"></div>
  <div id="end"><svg class="martini" viewBox="0 0 72 84" aria-hidden="true">
    <defs><linearGradient id="gold" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#F6C98A"/><stop offset="1" stop-color="#E0785A"/></linearGradient></defs>
    <path class="drink" d="M15 19 H57 L36 41 Z"/>
    <path class="glass" d="M8 11 H64 L36 41 V72 M22 74 H50"/>
    <path class="pick" d="M53 2 L35 33"/>
    <circle class="olive" cx="40" cy="25" r="5.2"/><circle class="pimento" cx="41.6" cy="23.6" r="1.7"/>
    <path class="spark" d="M64 22 l1.4 3.6 3.6 1.4 -3.6 1.4 -1.4 3.6 -1.4 -3.6 -3.6 -1.4 3.6 -1.4 Z"/>
    <path class="spark s2" d="M5 28 l1 2.6 2.6 1 -2.6 1 -1 2.6 -1 -2.6 -2.6 -1 2.6 -1 Z"/>
  </svg><span>That's a wrap</span></div>
</div>
<script>]] .. JS .. string.format("document.documentElement.style.setProperty('--notch', '%dpx'); setMode(%q); setSize(%d); speed = %d; sum(); "
    .. "requestAnimationFrame(() => requestAnimationFrame(() => $('edit').classList.add('in'))); document.getElementById('script').focus();",
    notch or 37, mode, size, speed) .. "</script>"
end

local function js(code) if win then win:evaluateJavaScript(code) end end

------------------------------------------------------------------ where the window goes
local function cameraScreen()
  for _, s in ipairs(hs.screen.allScreens()) do
    if (s:name() or ""):find("Built%-in") then return s end
  end
  return hs.screen.mainScreen()
end

local WIDTHS = { 0.42, 0.52, 0.64 }
local function cardFrame()                                          -- hangs from the top, around the camera
  local s = cameraScreen()
  local f, full = s:frame(), s:fullFrame()
  local w = math.min(1020, math.floor(full.w * 0.62)) + 44                -- 44: room for the curved shoulders
  local h = (f.y - full.y) + math.min(600, math.floor(f.h * 0.62)) + 30   -- 30: room for the shadow
  return { x = full.x + (full.w - w) / 2, y = full.y, w = w, h = h }
end
local function pillFrame(h)
  local s = cameraScreen()
  local full = s:fullFrame()
  local frac = WIDTHS[hs.settings.get("earshot.prompterWidth") or 2] or WIDTHS[2]
  local w = math.max(620, math.floor(full.w * frac)) + 44                 -- 44: room for the curved shoulders
  return { x = full.x + (full.w - w) / 2, y = full.y, w = w, h = h or 260 }
end
local function notchHeight()
  local s = cameraScreen()
  return math.max(24, s:frame().y - s:fullFrame().y)                        -- the menu bar: the camera strip on a notched Mac
end

------------------------------------------------------------------ following your voice
P.trace = {}
-- 11 Dec 2026 review: an answer is only used if nothing has happened since it was asked. A jump, a pause, carrying
-- on, the end, Script, closing, or the speech server restarting all forget the answer that's on its way, so a late
-- one can't drag the text back to where you were before. The page does the same with its own counter (gen).
local function forget(why)
  if not st then return end
  st.req = (st.req or 0) + 1
  if st.inflight then P.trace[#P.trace + 1] = string.format("%.1f forgot the answer on its way (%s)", hs.timer.secondsSinceEpoch() - (st.began or 0), why) end
  st.inflight = false
end
P.forget = forget
local function epoch() return dictation and dictation.serverEpoch and dictation.serverEpoch() or 0 end

local function stopListening()
  if not st then return end
  forget("stopped listening")
  if st.ticker then st.ticker:stop(); st.ticker = nil end
  if st.meter then st.meter:stop(); st.meter = nil end
  if st.mic then st.mic:terminate(); st.mic = nil end
  os.remove(LIVE)
end


local function listen()
  if not st or st.paused or st.finished then return end
  if st.epoch and st.epoch ~= epoch() then forget("the speech server restarted") end
  -- 9 Dec 2026: one answer never came back and a separate 12-second timer failed to free it, so the text froze
  -- for good. The check runs here instead, on the loop that runs every 0.7 s: after 5 s it gives up on that answer
  -- (a late one is ignored) and carries on. Three in a row without an answer and it scrolls steadily instead.
  if st.inflight then
    if hs.timer.secondsSinceEpoch() - st.sentAt < 5 then return end
    st.inflight = false; st.fails = st.fails + 1
    P.trace[#P.trace + 1] = string.format("%.1f no answer after 5 s, carrying on", hs.timer.secondsSinceEpoch() - st.began)
    if st.fails >= 3 then
      stopListening()
      js("steadyNow('<b>The speech server isn\\'t answering</b> · scrolling instead · [ ] slower, faster')")
      -- 11 Dec 2026: a frozen server stayed frozen after the teleprompter gave up, and the next dictation was lost.
      if dictation and dictation.restartServer then dictation.restartServer("the teleprompter got no answer") end
      return
    end
  end
  local f = io.open(LIVE, "rb")
  local size = f and f:seek("end") or 0
  if size < RATE * 0.8 then
    if f then f:close() end
    if hs.timer.secondsSinceEpoch() - st.began > 8 then   -- a busy Mac can take a while to start the mic
      stopListening()
      js("steadyNow('<b>The microphone isn\\'t coming through</b> · scrolling instead · [ ] slower, faster')")
    end
    return
  end
  local n = math.min(size, LISTEN_SECONDS * RATE)
  n = n - n % 2
  f:seek("set", size - n)
  local pcm = f:read(n); f:close()
  local before = {}
  for i = math.max(1, st.pos - 25), math.min(#st.words, st.pos - 1) do before[#before + 1] = st.tokens[st.words[i].tok].t end
  local b = "----prompter" .. tostring(math.random(1e9))
  local function field(k, v) return "--" .. b .. '\r\nContent-Disposition: form-data; name="' .. k .. '"\r\n\r\n' .. v .. "\r\n" end
  local body = field("response_format", "text") .. field("audio_ctx", "512")
    -- No retries at a higher temperature: when Whisper loops on a short clip they took 3 to 5 seconds and the text
    -- sat still (11 Dec 2026). A quick wrong answer is fine here: the next check, 0.7 s later, puts it right.
    .. field("temperature", "0") .. field("temperature_inc", "0")
    .. (#before > 0 and field("prompt", table.concat(before, " ")) or "")
    .. "--" .. b .. '\r\nContent-Disposition: form-data; name="file"; filename="p.wav"\r\nContent-Type: audio/wav\r\n\r\n'
    .. wavHeader(#pcm) .. pcm .. "\r\n--" .. b .. "--\r\n"
  local sent, mine = hs.timer.secondsSinceEpoch(), st
  st.req = (st.req or 0) + 1
  local req, gen, ep = st.req, st.gen or 0, epoch()
  st.inflight, st.sentAt, st.epoch = true, sent, ep
  hs.http.asyncPost("http://127.0.0.1:" .. PORT .. "/inference", body,
    { ["Content-Type"] = "multipart/form-data; boundary=" .. b },
    function(status, text)
      if st ~= mine then return end                                  -- stopped
      if req ~= st.req or ep ~= epoch() then                         -- given up on, or overtaken by what you did: only noted
        P.trace[#P.trace + 1] = string.format("%.1f a late answer came after %.1f s", hs.timer.secondsSinceEpoch() - st.began,
          hs.timer.secondsSinceEpoch() - sent)
        return
      end
      st.inflight = false
      if st.paused or st.finished then return end
      if status ~= 200 then
        st.fails = st.fails + 1
        P.trace[#P.trace + 1] = string.format("%.1f speech server said %s", hs.timer.secondsSinceEpoch() - st.began, tostring(status))
        if st.fails >= 3 then
          stopListening()
          js("steadyNow('<b>The speech server isn\\'t answering</b> · scrolling instead · [ ] slower, faster')")
        end
        return
      end
      st.fails = 0
      local now = hs.timer.secondsSinceEpoch()
      local heard = P.heard(text)
      local at = P.follow(st.words, st.pos, heard)
      P.trace[#P.trace + 1] = string.format("%.1f %.1fs pos %d -> %s | %s", now - st.began, now - sent, st.pos, tostring(at), ((text or ""):gsub("%s+", " ")))
      if #P.trace > 400 then table.remove(P.trace, 1) end
      if at and at ~= st.pos then
        if at > st.pos and st.lastMove then
          local rate = (at - st.pos) / math.max(0.5, now - st.lastMove)
          st.wps = math.max(1.2, math.min(4.5, st.wps * 0.6 + rate * 0.4))
        end
        st.pos, st.lastMove = at, now
      end
      local tok = st.pos > #st.words and #st.tokens - 1 or st.words[st.pos].tok - 1    -- the window counts from 0
      js(string.format("follow(%d, %.2f, %s, %.2f, %d)", tok, st.wps, tostring(#heard > 0 and at ~= nil), now - sent + 0.3, gen))
    end)
end

local function startListening()
  stopListening()
  os.remove(LIVE)
  st.mic = hs.task.new(FFMPEG, nil, { "-hide_banner", "-loglevel", "error", "-f", "avfoundation",
    "-i", ":" .. P.mic, "-ac", "1", "-ar", "16000", "-f", "s16le", "-flush_packets", "1", "-y", LIVE })
  st.mic:start()
  st.began = hs.timer.secondsSinceEpoch()
  P.trace = {}                    -- what each check heard this run, in memory only, for working out a bad run
  st.meter = hs.timer.doEvery(0.1, function()
    if not st or not win then return end
    local f = io.open(LIVE, "rb")
    if not f then return end
    local v = loudness(f, f:seek("end")); f:close()
    js(string.format("light(%.2f)", st.paused and 0 or v))
  end)
end

------------------------------------------------------------------ messages from the window
local function onMessage(m)
  if type(m) ~= "table" then return end
  if m.paste then
    js("document.getElementById('script').value = " .. hs.json.encode({ hs.pasteboard.getContents() or "" }):sub(2, -2) .. "; sum();")
  elseif m.start then
    local tokens, words = P.parse(m.script)
    if #words == 0 then return end
    hs.settings.set("earshot.prompterScript", m.script)
    hs.settings.set("earshot.prompterMode", m.mode)
    stopListening()
    st = { tokens = tokens, words = words, pos = 1, wps = 2.4, fails = 0, mode = m.mode, height = m.height,
           began = hs.timer.secondsSinceEpoch() }
    local list = {}
    for i, t in ipairs(tokens) do list[i] = { t = t.t, br = t.br } end
    if win then win:frame(pillFrame(m.height)); win:level(hs.drawing.windowLevels.popUpMenu) end
    if win then js("show(" .. hs.json.encode(list) .. ", '" .. (m.mode == "steady" and "steady" or "voice") .. "', " .. notchHeight() .. ")") end
    if m.mode ~= "steady" then startListening() end                -- the mic opens during the countdown
  elseif m.go and st and st.mode ~= "steady" then
    st.gen = m.gen
    if st.ticker then st.ticker:stop() end
    st.ticker = hs.timer.doEvery(0.7, listen)
  elseif m.jump and st then
    forget("you moved"); st.gen = m.gen
    st.pos = #st.words + 1
    for i, w in ipairs(st.words) do if w.tok - 1 >= m.jump then st.pos = i; break end end
    if st.finished and st.mode ~= "steady" then                    -- went back after the end: listen again
      startListening(); if st.ticker then st.ticker:stop() end; st.ticker = hs.timer.doEvery(0.7, listen)
    end
    st.lastMove, st.finished = nil, false
  elseif m.pause ~= nil and st then
    forget(m.pause and "paused" or "carried on"); st.gen = m.gen
    st.paused = m.pause
  elseif m.finished and st then
    forget("the end"); st.gen = m.gen
    st.finished = true
    stopListening()                                                -- the mic goes off as soon as you reach the end
  elseif m.stop then
    stopListening(); st = nil
    if win then win:frame(cardFrame()); js("back()") end
  elseif m.close then
    P.close()
  elseif m.wider and win and st then
    local i = (hs.settings.get("earshot.prompterWidth") or 2) % #WIDTHS + 1
    hs.settings.set("earshot.prompterWidth", i)
    win:frame(pillFrame(st.height))
  end
  if m.prefs then
    if m.prefs.size then hs.settings.set("earshot.prompterSize", m.prefs.size) end
    if m.prefs.speed then hs.settings.set("earshot.prompterSpeed", m.prefs.speed) end
  end
  if m.height and st and win and not m.start then st.height = m.height; win:frame(pillFrame(m.height)) end
end

------------------------------------------------------------------ opening and closing
function P.open()
  if win then return P.close() end                                   -- Control-Option-T again turns it off
  local uc = hs.webview.usercontent.new("prompter")
  uc:setCallback(function(msg) onMessage(msg.body) end)
  win = hs.webview.new(cardFrame(), { developerExtrasEnabled = false }, uc)
  win:windowStyle({ "borderless" }):transparent(true):allowTextEntry(true):shadow(false)
  win:level(hs.drawing.windowLevels.popUpMenu)                       -- above the menu bar, like the panel
  win:html(page(hs.settings.get("earshot.prompterScript") or "", hs.settings.get("earshot.prompterMode") or "voice",
    hs.settings.get("earshot.prompterSize") or 34, hs.settings.get("earshot.prompterSpeed") or 40, notchHeight()), "file://" .. HERE .. "/")
  win:show(); win:bringToFront(true)
  P.win = win                                                       -- for checking it from the console
end

function P.close() stopListening(); st = nil; if win then win:delete(); win = nil; P.win = nil end end

-- Where you are: the next word to read and how many there are (for the checks and the console).
function P.where() if st then return st.pos, #st.words end end
P.LIVE = LIVE
-- For testing with no window on screen: send the window's messages straight in, and get the page it would show.
P.message, P.page, P.listenNow = function(m) onMessage(m) end, page, listen

-- While it's listening, the call recorder doesn't ask whether this is a call (dictation.busy() says so).
function P.busy() return st ~= nil and st.mic ~= nil end

P.hotkey = hs.hotkey.bind({ "ctrl", "alt" }, "t", function() P.open() end)
return P
