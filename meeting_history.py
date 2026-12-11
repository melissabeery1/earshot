"""All my calls: one private page with every reviewed call and how your listening is trending.

    .venv/bin/python meeting_history.py              rebuild calls.html in the meetings folder (settings.json)
    .venv/bin/python meeting_history.py --patterns   also ask Claude what keeps coming up across calls

Runs after every call review. The page lives only on this Mac (a file in the Meetings folder, never published).
Each call's numbers come from its coach.json (worked out from the audio) and review.json (Claude's review).
The patterns across calls come from Claude through the Claude Code command line on your subscription, only
when the set of reviews has changed; they're kept in patterns.json.
"""
import hashlib
import html
import json
import os
import re
import subprocess
import sys
from urllib.parse import quote
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from earshot_privacy import may_reuse, on, cloud_choice, settings   # noqa: E402
SETTINGS = settings()
MEET = os.path.expanduser(SETTINGS.get("meetings_folder") or "~/Earshot Meetings")
from meeting_review import grade, left_out, t, e, clock_s, CLAUDE, selfcheck, pitches, claude_env, CLAUDE_LEAN, lean_dir, font_css, UNTRUSTED, wrap   # noqa: E402

PATTERN_SCHEMA = {"type": "object", "properties": {
    "headline": {"type": "string", "description": "one plain sentence to the user on how their listening is trending, under 18 words"},
    "keeps_coming_up": {"type": "array", "minItems": 2, "maxItems": 3, "items": {"type": "object", "properties": {
        "title": {"type": "string", "description": "under 8 words"},
        "detail": {"type": "string", "description": "one or two sentences naming the calls it showed up in"}},
        "required": ["title", "detail"]}},
    "getting_better": {"type": "array", "minItems": 1, "maxItems": 2, "items": {"type": "object", "properties": {
        "title": {"type": "string"}, "detail": {"type": "string"}}, "required": ["title", "detail"]}},
    "focus_next": {"type": "string", "description": "the one habit to practise on the next call, under 14 words"}},
    "required": ["headline", "keeps_coming_up", "getting_better", "focus_next"]}


def calls(everything=False):
    """Every reviewed call, oldest first. Calls left out of your average (a webinar you only watched: left_out)
    come back only with everything=True, for the list on the page and each call's own learnings.md."""
    out = []
    for name in sorted(os.listdir(MEET)):
        folder = os.path.join(MEET, name)
        rj, cj = os.path.join(folder, "review.json"), os.path.join(folder, "coach.json")
        if not (re.match(r"^\d{4}-\d\d-\d\d \d{4}", name) and os.path.exists(rj)):
            continue
        out_ = left_out(folder)
        if out_ and not everything:
            continue
        r = json.load(open(rj))
        c = json.load(open(cj)) if os.path.exists(cj) else {}
        scores = [int(x["score"]) for x in r["listening_scale"]]
        letter, avg = grade(scores)
        when = datetime.strptime(name[:15], "%Y-%m-%d %H%M")
        talk, listen = c.get("talk_secs", 0), c.get("listen_secs", 0)
        ref = r.get("reflections", {})
        me = selfcheck(folder)
        mine = [me.get(k) for k in ("sensing", "processing", "responding") if me.get(k)]
        out.append({"name": name, "when": when, "r": r, "c": c, "letter": letter, "avg": avg,
                    "title": r.get("call_title") or when.strftime("Call, %-d %b"),
                    "share": talk / max(1, talk + listen) if talk else None, "talk": talk, "listen": listen,
                    "fu10": c.get("follow_ups", 0) / max(1, c.get("length_min", 1)) * 10,
                    "longest": c.get("longest_secs", 0) / 60,
                    "rq": ref.get("count", 0) / max(1, ref.get("questions", 1)),
                    "minutes": c.get("length_min", 0), "type": r.get("call_type"),
                    "self": sum(mine) / len(mine) if mine else None, "answers": pitches(folder), "goal": (r.get("goal_check") or {}), "out": out_})
    return out


def shared(items):
    """The calls whose reviews may be part of a request about other calls: only those you let go to Claude from the
    start, with coaching on (earshot_privacy.may_reuse). A call kept on the Mac, sent once from the menu, or with
    its choice missing never is."""
    return [i for i in items if may_reuse(os.path.join(MEET, i["name"]))]


def kept_patterns(cached, items):
    """Cached patterns, only while every call they came from still counts: none deleted or since left out of
    your average. A cache too old to list its calls is shown as before."""
    if not isinstance(cached, dict) or "patterns" not in cached:
        return None
    if "calls" in cached and not set(cached["calls"]) <= {i["name"] for i in items}:
        return None
    return cached["patterns"]


def patterns(items, force=False):
    """What keeps coming up across calls, from Claude, read only from the calls that may be shared. Cached until
    that set of reviews changes. The cache lists the calls it came from, so nothing else ever reuses it wrongly."""
    items = shared(items)
    path = os.path.join(MEET, "patterns.json")
    key = hashlib.sha1(("v2" + "".join(i["name"] + str(os.path.getmtime(os.path.join(MEET, i["name"], "review.json")))
                                      for i in items)).encode()).hexdigest()
    try:
        cached = json.load(open(path))
        if cached.get("key") == key and not force:
            return cached["patterns"]
    except (OSError, ValueError, AttributeError):
        cached = None
    if len(items) < 2 or cloud_choice() != "on" or not on("call_reviews"):
        return kept_patterns(cached, items)              # not allowed to ask: the last ones, shown on this Mac only
    brief = []
    for i in items:
        r = i["r"]
        brief.append({"call": i["title"], "date": i["when"].strftime("%-d %b"), "grade": i["letter"],
                      "listening_scale": {x["part"]: x["score"] for x in r["listening_scale"]},
                      "talk_share": round(i["share"] or 0, 2), "longest_monologue_min": round(i["longest"], 1),
                      "verdict": r["verdict"], "one_thing": r["one_thing"]["habit"],
                      "wins": [w["title"] for w in r["wins"]], "fixes": [f["title"] + ": " + f["what_happened"] for f in r["fixes"]],
                      "came_across": [c["kind"] + ": " + c["title"] for c in r["came_across"]]})
    prompt = ("These are reviews of the user's recorded calls, oldest first. Find what keeps coming up in how they "
              "listen and present themselves, what is getting better, and the one habit to practise next. Write to them "
              "as \"you\". Name the "
              "calls each point comes from. Plain words, short sentences, no em dashes, no flattery. Describe what "
              "they did on the calls, never their personality or feelings.\n" + UNTRUSTED + "\n\n"
              + wrap("reviews", json.dumps(brief, indent=1)))
    try:
        env = claude_env()
        run = subprocess.run([CLAUDE, "-p", "--no-session-persistence", "--model", "opus", "--output-format", "json",
                              "--tools", "", *CLAUDE_LEAN, "--json-schema", json.dumps(PATTERN_SCHEMA)],
                             input=prompt, capture_output=True, text=True, timeout=600, env=env, cwd=lean_dir())
        out = json.loads(run.stdout)
        p = out.get("structured_output")
    except (ValueError, subprocess.SubprocessError, OSError, RuntimeError):
        p = None
    if not p:
        return kept_patterns(cached, items)              # shown on this Mac only; reuse is checked by its calls list
    with open(path, "w") as f:
        json.dump({"key": key, "calls": [i["name"] for i in items], "patterns": p}, f, indent=1)
    return p


def chart(items, value, lo, hi, fmt, band=None, line=None, label=None, better="up", second=None):
    """A small line chart as inline SVG: one point per call, oldest on the left."""
    W, H, L, R, T, B = 340, 210, 44, 30, 26, 30   # room on the right, so the last date isn't cut off
    pts = [(i, value(c)) for i, c in enumerate(items) if value(c) is not None]
    n = max(1, len(items) - 1)
    x = lambda i: L + 14 + (W - L - R - 28) * (i / n if len(items) > 1 else 0.5)   # inset, so labels clear the axis
    y = lambda v: T + (H - T - B) * (1 - (min(max(v, lo), hi) - lo) / (hi - lo))
    g = []
    if band:
        g.append(f'<rect x="{L}" y="{y(band[1]):.1f}" width="{W - L - R}" height="{y(band[0]) - y(band[1]):.1f}" class="band"/>')
    for k in range(5):
        v = lo + (hi - lo) * k / 4
        g.append(f'<line x1="{L}" x2="{W - R}" y1="{y(v):.1f}" y2="{y(v):.1f}" class="grid"/>'
                 f'<text x="{L - 8}" y="{y(v) + 4:.1f}" class="ax" text-anchor="end">{e(fmt(v))}</text>')
    if line is not None:
        g.append(f'<line x1="{L}" x2="{W - R}" y1="{y(line):.1f}" y2="{y(line):.1f}" class="target"/>')
    if len(pts) > 1:
        g.append('<polyline class="ln" points="' + " ".join(f"{x(i):.1f},{y(v):.1f}" for i, v in pts) + '"/>')
    for i, v in pts:
        tip = f"{items[i]['when'].strftime('%-d %b')}: {fmt(v)}"
        g.append(f'<circle cx="{x(i):.1f}" cy="{y(v):.1f}" r="6" class="pt"><title>{e(tip)}</title></circle>')
        lab = label(items[i]) if label else fmt(v)
        above = y(v) - 12
        if line is not None and abs(above - 4 - y(line)) < 9:      # the label would sit on the target line
            above = y(v) + 22
        g.append(f'<text x="{x(i):.1f}" y="{above:.1f}" class="pl" text-anchor="middle">{e(lab)}</text>')
    if second:
        sp = [(i, second(c)) for i, c in enumerate(items) if second(c) is not None]
        if len(sp) > 1:
            g.append('<polyline class="ln2" points="' + " ".join(f"{x(i):.1f},{y(v):.1f}" for i, v in sp) + '"/>')
        for i, v in sp:
            g.append(f'<circle cx="{x(i):.1f}" cy="{y(v):.1f}" r="5" class="pt2"><title>{e("Your own rating: " + fmt(v))}</title></circle>')
    for i, c in enumerate(items):
        g.append(f'<text x="{x(i):.1f}" y="{H - 10}" class="ax" text-anchor="middle">{e(c["when"].strftime("%-d %b"))}</text>')
    return f'<svg viewBox="0 0 {W} {H}" role="img">{"".join(g)}</svg>'



# ------------------------------------------------------------------ the science tab
# What each measure is, where it comes from, how this tool measures it, and how strong the evidence is.
MEASURES = [
    {"id": "sci-aels", "name": "Overall grade: the Active-Empathic Listening Scale", "kind": "Validated rating scale", "used": "Grade, review",
     "what": "Three parts of listening: sensing (picking up what someone said and meant), processing (remembering "
             "and connecting it) and responding (showing them you understood).",
     "found": "Bodie built and validated the scale across several studies, as a self-report and as a rating by the "
              "other person or an observer. It is one of the most used measures of listening in communication research.",
     "how": "Claude reads the transcript like a trained observer and scores each part 1 to 7, quoting the moment behind "
            "each score. The grade is the average as a letter: 6 A, 5 B, 4 C, 3 D.",
     "bar": "No pass mark in the research; higher is better. The letter bands are this tool's.",
     "links": [("Bodie 2011, Communication Quarterly", "https://doi.org/10.1080/01463373.2011.583495"),
               ("Drollinger, Comer & Warrington 2006, the original sales version", "https://doi.org/10.1002/mar.20105")]},
    {"id": "sci-follow", "name": "Follow-up questions", "kind": "Peer-reviewed study", "used": "Scorecard, review",
     "what": "Questions that build on what the other person just said, rather than changing the subject.",
     "found": "Across live chats and speed dates, people who asked more questions, especially follow-ups, were liked "
              "more by the person they were talking to. Outside observers didn't show the same effect, and a later "
              "re-analysis questioned the speed-dating part.",
     "how": "The scorecard counts your questions to the other person and marks a follow-up when it shares key words "
            "with their last 80 or so words. Claude also suggests the follow-ups you could have asked.",
     "bar": "Two per 10 minutes (this tool's bar; the study says more is better).",
     "links": [("Huang, Yeomans, Brooks, Minson & Gino 2017, JPSP", "https://doi.org/10.1037/pspi0000097"),
               ("Open copy at Harvard", "https://dash.harvard.edu/handle/1/35647952"),
               ("Plain-English summary, APS", "https://psychologicalscience.org/news/minds-business/asking-questions-increases-likability.html")]},
    {"id": "sci-reflect", "name": "Reflections for every question", "kind": "Clinical coding manual", "used": "Review",
     "what": "A reflection gives back what the other person said or meant, in your words, before you add your own.",
     "found": "MITI is the coding system used to train and check counsellors in motivational interviewing. It counts "
              "reflections against questions: talk that reflects people back keeps them talking and feeling heard.",
     "how": "Claude counts reflections and questions the way a MITI coder would and quotes your best one. (Matching "
            "words on this Mac couldn't recognise a reflection said in new words, so that part was dropped.)",
     "bar": "1 reflection per question is beginning proficiency, 2 is competent (thresholds from MITI versions used in trials).",
     "links": [("MITI 4.2 coding manual (CASAA, University of New Mexico)", "https://casaa.unm.edu/assets/docs/miti4_2.pdf"),
               ("Thresholds used in a primary-care trial, BMC", "https://bmcfampract.biomedcentral.com/articles/10.1186/s12875-018-0742-5/tables/4")]},
    {"id": "sci-talk", "name": "Talk share", "kind": "Industry data", "used": "Scorecard, header bar, trends",
     "what": "How much of the talking was you, against how much you listened.",
     "found": "Gong analysed hundreds of thousands of recorded sales calls. Its early research put winning calls at "
              "about 43% seller talk; its 2025 refresh found winning calls nearer 57%, and lost calls higher still.",
     "how": "Measured from the sound itself: your microphone and the call audio are separate tracks on one clock, so "
            "this Mac knows exactly who is talking at every moment.",
     "bar": "Between 43% and 57%. Industry data from sales calls, not peer reviewed; a friendly catch-up is different.",
     "links": [("Gong: the talk-to-listen ratio", "https://www.gong.io/blog/talk-to-listen-conversion-ratio")]},
    {"id": "sci-mono", "name": "Longest monologue", "kind": "Industry data", "used": "Scorecard, trends",
     "what": "Your longest stretch of talking without the other person taking the floor (their yeahs don't count).",
     "found": "In Gong's call data, long seller monologues go with lost deals; it advises keeping them under two and a half minutes.",
     "how": "From the sound of each track: your talk joined across their short yeahs, ending when they actually speak.",
     "bar": "Under 2.5 minutes. Industry data, not peer reviewed.",
     "links": [("Gong help: call stats and monologues", "https://help.gong.io/docs/understand-your-team-s-call-stats")]},
    {"id": "sci-pause", "name": "Pause before you answer", "kind": "Peer-reviewed study", "used": "Scorecard (context, no pass or fail)",
     "what": "The gap between them finishing and you starting.",
     "found": "Across ten languages, people take turns with a gap of about 0.2 seconds on average, with only small "
              "differences between cultures.",
     "how": "From the sound of each track: each time the floor passes from them to you.",
     "bar": "No pass or fail. Around 0.2 seconds is the human norm; starting before they finish shows up as overlap.",
     "links": [("Stivers et al. 2009, PNAS", "https://doi.org/10.1073/pnas.0903616106"),
               ("Summary, Scientific American", "https://www.scientificamerican.com/article/universal-social-rules-underlie-languages/")]},
    {"id": "sci-overlap", "name": "Talking over vs talking together", "kind": "Linguistics research", "used": "Scorecard (context)",
     "what": "Not every overlap is an interruption. Talking along with someone to show enthusiasm is cooperative; it "
             "only takes the floor when they stop.",
     "found": "Tannen named this cooperative overlap in her study of friends talking over dinner. Whether an overlap "
              "feels rude depends on the relationship and on each person's style.",
     "how": "From the sound: when you start while they're talking, it counts as taking the floor only if they go quiet "
            "in the next two seconds.",
     "bar": "No pass or fail. The scorecard lists the times you took the floor.",
     "links": [("Tannen 1984, Conversational Style (Oxford University Press)", "https://global.oup.com/academic/product/conversational-style-9780195221817"),
               ("Li 2001, cooperative and intrusive interruptions", "https://www.interruptions.net/literature/Li-JLSP01.pdf")]},
]

# Not measures: the ideas behind some What worked and Where to grow cards on a review. Each card there links here.
COACHING = [
    {"id": "sci-time", "name": "Calls with a time limit", "kind": "Several studies", "used": "Every review",
     "what": "Most calls are booked for a set time, so you can't follow up on everything they say.",
     "found": "In 392 recorded doctor visits, a median 16 minutes covered six topics: about five minutes on the main one and "
              "a minute on each of the rest (Tai-Seale 2007). The studies behind \"ask more follow-ups\" used 15-minute chats "
              "between strangers with no agenda, and the effect was small (Huang 2017). Patients left to finish took only "
              "about six seconds longer (Marvel 1999).",
     "how": "Earshot saves the time each call was booked for from your calendar. The review grades the moves that cost "
            "seconds the same at any length: letting them finish, asking what else, naming a feeling. On a call with a time "
            "limit it doesn't count a lightly touched second topic against you, gives only the follow-ups that mattered "
            "most, and credits steering the time.",
     "links": [("Tai-Seale, McGuire & Zhang 2007, Health Services Research", "https://doi.org/10.1111/j.1475-6773.2006.00689.x"),
               ("Marvel, Epstein, Flowers & Beckman 1999, JAMA", "https://doi.org/10.1001/jama.281.3.283"),
               ("Mastroianni et al. 2021, PNAS: conversations rarely end when people want", "https://doi.org/10.1073/pnas.2011809118")]},
    {"id": "sci-agenda", "name": "Asking what else", "kind": "Randomised study", "used": "What worked, Where to grow",
     "what": "Asking early what else is on their mind, so the time goes to what matters to them.",
     "found": "20 doctors and 224 patients: asking \"Is there something else you'd like to address?\" cleared 78% of concerns "
              "that would otherwise have gone unsaid, and visits were no longer. \"Anything else?\" did no better than not asking.",
     "how": "Asking what else near the start is a win at any length. Finding out at the end that something big never came up is flagged.",
     "links": [("Heritage, Robinson, Elliott, Beckett & Wilkes 2007, JGIM", "https://doi.org/10.1007/s11606-007-0279-0")]},
    {"id": "sci-steer", "name": "Steering the time", "kind": "Peer-reviewed study", "used": "What worked, Where to grow",
     "what": "Naming the time left, parking a topic out loud (\"let's come back to that\"), or summing up before moving on.",
     "found": "In 59 recorded team meetings across 19 organisations, steering remarks were followed by planning who does "
              "what, and by less drifting and complaining. Studies of how people change topic find that a short summing-up "
              "makes moving on feel fair (Drew & Holt 1998).",
     "how": "Steering counts as a win. No study yet shows it makes the other person like you more, so it's credited as good practice.",
     "links": [("Lehmann-Willenbrock, Allen & Kauffeld 2013, JACR", "https://doi.org/10.1080/00909882.2013.844847"),
               ("Drew & Holt 1998, Language in Society", "https://doi.org/10.1017/S0047404500020200")]},
    {"id": "sci-warmth", "name": "Warmth and competence", "kind": "Research review", "used": "How you came across",
     "what": "The two things people judge in anyone they meet: are you on my side, and can you do what you say?",
     "found": "Fiske and colleagues pulled together decades of studies: these two judgments explain most of how we see "
              "other people, and warmth is judged first and weighs most.",
     "how": "Strengths like being generous, patient or on their side count as warmth. Proof of skill counts as competence. "
            "Pricing your work at zero or playing it down is flagged as hurting the second.",
     "links": [("Fiske, Cuddy & Glick 2007, Trends in Cognitive Sciences", "https://doi.org/10.1016/j.tics.2006.11.005")]},
    {"id": "sci-concrete", "name": "Concrete words", "kind": "Peer-reviewed study", "used": "How you came across",
     "what": "Saying things people can picture: the exact thing, the real example, what it does for them.",
     "found": "In real customer service conversations, and in experiments, concrete words from staff made "
              "customers more satisfied and more likely to buy. Concrete statements are also judged more likely to be true "
              "(Hansen & Wänke 2010).",
     "how": "A line that made your work real in one picture is a strength. A list of tools instead of what it does is flagged.",
     "links": [("Packard & Berger 2021, Journal of Consumer Research", "https://doi.org/10.1093/jcr/ucaa038"),
               ("Hansen & Wänke 2010, PSPB", "https://doi.org/10.1177/0146167210386238")]},
    {"id": "sci-powerless", "name": "Hedges and apologies", "kind": "Peer-reviewed study", "used": "How you came across",
     "what": "Hedges (maybe, I think, sort of), hesitations, restarts and apologies around what you know.",
     "found": "People heard the same courtroom testimony in two styles. With hedges, hesitations and apologetic phrasing "
              "it was judged less credible and less convincing than when it was said plainly.",
     "how": "Calling your work goofy, apologizing through a demo, or burying a point in restarts is flagged, with plainer words to use.",
     "links": [("Erickson, Lind, Johnson & O'Barr 1978, JESP", "https://doi.org/10.1016/0022-1031(78)90015-X")]},
    {"id": "sci-disclose", "name": "Opening up", "kind": "Meta-analysis", "used": "How you came across",
     "what": "Sharing something real about yourself, like a near-miss or a lesson learned.",
     "found": "A review of 94 studies found people who disclose are liked more, and people like those they've opened up to.",
     "how": "An honest story about yourself that made you more real to them counts as a strength.",
     "links": [("Collins & Miller 1994, Psychological Bulletin", "https://doi.org/10.1037/0033-2909.116.3.457")]},
    {"id": "sci-news", "name": "Responding to good news", "kind": "Peer-reviewed study", "used": "What worked, Where to grow",
     "what": "How you meet someone's good news: engaged and asking for more, or flat, or turning it to yourself.",
     "found": "Across four studies, people whose partners met their good news with active, enthusiastic interest felt "
              "closer and more satisfied. Passive or self-focused replies didn't help, and dismissive ones hurt.",
     "how": "When someone shares a win and the reply moves on or turns to you, the review flags it and gives words to stay on their news.",
     "links": [("Gable, Reis, Impett & Asher 2004, JPSP", "https://doi.org/10.1037/0022-3514.87.2.228")]},
    {"id": "sci-advice", "name": "Understanding before advice", "kind": "Clinical method", "used": "What worked, Where to grow",
     "what": "The urge to fix, reassure or advise before you've understood what the person is dealing with.",
     "found": "Motivational interviewing calls this the righting reflex. Its training, studied in hundreds of trials, "
              "teaches people to reflect and ask first, because advice too early tends to meet resistance.",
     "how": "When advice or comfort comes before a reflection or a question, the review flags it and writes the reflection you could have said.",
     "links": [("Miller & Rollnick, Motivational Interviewing, 4th edition (Guilford)", "https://www.guilford.com/books/Motivational-Interviewing/Miller-Rollnick/9781462552795")]},
    {"id": "sci-wait", "name": "Waiting for the answer", "kind": "Classroom research", "used": "What worked, Where to grow",
     "what": "Leaving room after you ask a question, instead of answering it yourself or moving on.",
     "found": "Rowe found that when teachers waited three seconds or more after a question, students gave longer, "
              "fuller and more confident answers. The research is from classrooms, not business calls.",
     "how": "When you ask and then fill the silence yourself, the review flags it. The scorecard's pause timing shows how fast the floor changes hands.",
     "links": [("Rowe 1986, Journal of Teacher Education", "https://doi.org/10.1177/002248718603700110")]},
]

CONSIDERED = [
    ("ALOS-global, an observer scale for doctors' listening (validated on 524 consultations)",
     "https://sites.google.com/site/empathytraininglitreview/measurements/alos-global",
     "Built for medical consultations, so not used here."),
]

PIPELINE = [
    ("Record", "Your mic and the call audio on one clock (meetcap, Apple's ScreenCaptureKit).", "This Mac"),
    ("Transcribe", "Whisper large-v3-turbo through whisper.cpp, with the Silero filter for silence and your word list.", "This Mac"),
    ("Measure", "Talk time, monologues, overlaps and pauses from the sound; questions and follow-ups from the words.", "This Mac"),
    ("Review", "Claude reads the transcript and the scorecard and rates you on the published measures, quoting moments.", "Claude, your subscription"),
    ("Show", "The review page with clips, and this history page. Both stay in your Meetings folder.", "This Mac"),
]


def science_html():
    steps = "".join(f'''
      <div class="card step"><div class="num">{i + 1}</div><h3>{t(n)}</h3><p>{t(d)}</p>
        <p class="where">{e(w)}</p></div>''' for i, (n, d, w) in enumerate(PIPELINE))
    def card(k, m):
        links = "".join(f'<a href="{html.escape(u)}" target="_blank" rel="noopener">{e(n)} &#8599;</a>' for n, u in m["links"])
        bar = f'<p class="lab bar2"><span>The bar</span>{t(m["bar"])}</p>' if m.get("bar") else ""
        return f'''
      <div class="card measure{' wide' if k == 0 else ''}" id="{m["id"]}"><div class="tags"><span class="tag ev">{e(m["kind"])}</span><span class="tag use">{e(m["used"])}</span></div>
        <h3>{t(m["name"])}</h3>
        <div class="cols"><div class="col">
        <p class="lab"><span>What it is</span>{t(m["what"])}</p>
        <p class="lab"><span>What the research found</span>{t(m["found"])}</p></div><div class="col">
        <p class="lab"><span>How this tool measures it</span>{t(m["how"])}</p>
        {bar}</div></div>
        <div class="links">{links}</div></div>'''
    cards = [card(k, m) for k, m in enumerate(MEASURES)]
    coaching = [card(-1, m) for m in COACHING]
    considered = "".join(f'<li><a href="{html.escape(u)}" target="_blank" rel="noopener">{e(n)} &#8599;</a> {e(why)}</li>'
                         for n, u, why in CONSIDERED)
    return f'''
  <div class="head"><h2>{t("How the machine works")}</h2><p class="sub">{t("Five steps after every call. Only the transcript text ever leaves this Mac.")}</p></div>
  <div class="grid pipe">{steps}</div>
  <div class="head"><h2>{t("The measures, and the research behind them")}</h2><p class="sub">{t("Each card says how strong the evidence is. Industry data is useful, but it isn't peer reviewed.")}</p></div>
  <div class="grid measures">{"".join(cards)}</div>
  <div class="head"><h2>{t("More research behind your reviews")}</h2><p class="sub">{t("Every card on a review names its research. Most use the measures above. These are the others, for how you came across and how you respond.")}</p></div>
  <div class="grid measures">{"".join(coaching)}</div>
  <div class="head"><h2>{t("Looked at, not used")}</h2><p class="sub">{t("Checked during the research and left out, with the reason.")}</p></div>
  <ul class="considered">{considered}</ul>'''


def page(every, pats):
    items = [c for c in every if not c["out"]]        # what counts: the grade, the trend and the charts
    latest = items[-1] if items else None
    first = items[0] if items else None
    if latest and first and latest is not first:
        d = latest["avg"] - first["avg"]
        trend = (f"Up {d:.1f} on the listening scale since your first reviewed call." if d > 0.15 else
                 f"Down {-d:.1f} on the listening scale since your first reviewed call." if d < -0.15 else
                 "Holding steady on the listening scale since your first reviewed call.")
    else:
        trend = "Your first reviewed call. The trend starts with the next one."

    charts = [
        ("Overall listening", "Listening-scale average, out of 7; the letter is the grade. The dashed line is your own rating.",
         chart(items, lambda c: c["avg"], 1, 7, lambda v: f"{v:.1f}", label=lambda c: c["letter"], second=lambda c: c["self"])),
        ("Talk share", "Share of the talking that was you. The shaded band is 43% to 57%.",
         chart(items, lambda c: c["share"] * 100 if c["share"] is not None else None, 0, 100,
               lambda v: f"{v:.0f}%", band=(43, 57))),
        ("Follow-up questions", "Per 10 minutes, building on what they'd just said. The line is 2.",
         chart(items, lambda c: c["fu10"], 0, 4, lambda v: f"{v:.1f}", line=2)),
        ("Longest monologue", "Minutes. The line is 2.5, where people start to drift.",
         chart(items, lambda c: c["longest"], 0, 6, lambda v: f"{v:.1f}", line=2.5)),
    ]
    chart_html = "".join(f'''
      <div class="card chart"><h3>{t(h)}</h3><p class="note2">{t(n)}</p>{svg}</div>''' for h, n, svg in charts)

    pat_html = ""
    if pats:
        keep = "".join(f'<div class="card fix"><div class="tag work">Keeps coming up</div><h3>{t(p["title"])}</h3>'
                       f'<p>{t(p["detail"])}</p></div>' for p in pats["keeps_coming_up"])
        good = "".join(f'<div class="card win"><div class="tag good">Getting better</div><h3>{t(p["title"])}</h3>'
                       f'<p>{t(p["detail"])}</p></div>' for p in pats["getting_better"])
        cols = len(pats["keeps_coming_up"]) + len(pats["getting_better"])
        pat_html = f'''
  <div class="head"><h2>{t("Across your calls")}</h2><p class="sub">{t(pats["headline"])}</p></div>
  <div class="grid flow">{keep}{good}</div>
  <div class="focus"><span>Practise on your next call</span><p>{t(pats["focus_next"])}</p></div>'''

    rows = []
    for c in reversed(every):
        r = c["r"]
        ans = c["answers"]
        pitchline = (f"Open-question answers: {sum(1 for x in ans if x['seconds'] <= 60)} of {len(ans)} under a minute."
                     if ans else "")
        line = f"You rated yourself {c['self']:.1f}; the review gave {c['avg']:.1f}." if c["self"] else ""
        selfr = (f'<p class="selfr">{t(line)}</p>' if line else "") + (f'<p class="selfr">{t(pitchline)}</p>' if pitchline else "")
        bar = (f'<div class="mini"><i style="width:{c["share"] * 100:.0f}%"></i></div>'
               f'<p class="tl">{t(f"Talked {clock_s(c["talk"])} · listened {clock_s(c["listen"])}")}</p>') if c["share"] is not None else ""
        rows.append(f'''
    <div class="row{" out" if c["out"] else ""}">
      <div class="g">{e(c["letter"])}{'<span>Not counted</span>' if c["out"] else ""}</div>
      <div class="meta"><p class="date">{t(c["when"].strftime("%a %-d %b, %-I:%M %p") + f" · {c['minutes']:.0f} min" + ((" · " + c["type"]) if c["type"] else ""))}</p>
        <h3>{t(c["title"])}</h3>{bar}</div>
      <div class="v"><p>{t(r["verdict"])}</p>{selfr}<p class="one"><span>The one thing</span>{t(r["one_thing"]["habit"])}</p></div>
      <div class="act"><a class="open" href="{html.escape(quote(c["name"]))}/review.html">Open review &rarr;</a>
        <a class="gt" href="hammerspoon://earshot-grade?call={html.escape(quote(c["name"]))}&amp;count={1 if c["out"] else 0}">{"Grade it again" if c["out"] else "Don't grade this one"}</a></div>
    </div>''')

    return f'''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>All my calls</title>
<style>{font_css()}</style>
<style>
/* Earshot's printed look, the same as the review page: cream card stock, matchbook red and blue ink. Light only. */
:root {{
  --paper: #F2E8D5; --card: #FBF6EC; --ink: #2B2326; --soft: #6E6264; --line: #DDCFB6;
  --red: #C2281C; --redbg: #F6DDD5; --blue: #557BA6; --bluebg: #E2E9F1; --btn: #F1E6D1; --hover: #FFFBF3;
  --display: "Italiana", "Didot", "Bodoni 72", Georgia, serif;
  --text: "Helvetica Neue", -apple-system, BlinkMacSystemFont, Helvetica, Arial, sans-serif;
  color-scheme: light;
}}
* {{ box-sizing: border-box; }}
body {{ margin: 0; color: var(--ink); font: 17px/1.55 var(--text); background-color: var(--paper);
  background-image: url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='260' height='260'><filter id='n'><feTurbulence type='fractalNoise' baseFrequency='.8' numOctaves='3' stitchTiles='stitch'/><feColorMatrix values='0 0 0 0 .34 0 0 0 0 .26 0 0 0 0 .15 0 0 0 .1 0'/></filter><rect width='100%' height='100%' filter='url(%23n)'/></svg>"),
    radial-gradient(1200px 700px at 12% 8%, rgba(255,250,238,.55), transparent 70%),
    radial-gradient(900px 600px at 88% 40%, rgba(170,140,95,.08), transparent 70%); }}
header {{ padding: 40px 4vw 38px; }}
header .top {{ display: flex; justify-content: space-between; gap: 24px; color: var(--blue); font-size: 15px; }}
header .top p {{ margin: 0 0 14px; }}
header .top a.dl {{ color: var(--blue); text-decoration: underline; text-underline-offset: 3px; }}
.hero {{ display: grid; grid-template-columns: auto 1fr; gap: 34px; align-items: center; }}
/* the latest grade sits inside rings of sound, like the banner */
.big {{ width: 190px; height: 190px; border-radius: 50%; display: flex; flex-direction: column; align-items: center;
  justify-content: center; color: var(--red);
  background: radial-gradient(circle, var(--paper) 0 36%, transparent 36.5%),
    repeating-radial-gradient(circle, var(--red) 0 2px, transparent 2px 11px, var(--blue) 11px 13px, transparent 13px 22px); }}
.big b {{ font: 400 86px/.85 var(--display); font-weight: 400; }}
.big span {{ font-size: 11px; font-weight: 600; letter-spacing: .12em; text-transform: uppercase; color: var(--red); margin-top: 2px; }}
.htext {{ display: flex; flex-direction: column; }}
h1 {{ font: 300 clamp(26px, 3.2vw, 48px)/1.16 var(--text); margin: 0; color: var(--ink); letter-spacing: -.005em; }}
.htext p {{ margin: 12px 0 0; color: var(--soft); font-size: 15.5px; }}
.wrap {{ padding: 8px 4vw 64px; }}
.head {{ display: flex; justify-content: space-between; align-items: baseline; gap: 24px; flex-wrap: wrap;
  margin: 52px 0 18px; border-bottom: 2px solid var(--line); padding-bottom: 10px; }}
h2 {{ font: 400 clamp(30px, 3vw, 46px)/1.05 var(--display); text-transform: uppercase; margin: 0; color: var(--red); }}
.sub {{ margin: 0; color: var(--soft); text-align: right; flex: 1 1 340px; }}
.grid {{ display: grid; gap: 18px; }}
.charts {{ grid-template-columns: repeat(4, 1fr); }}
.grid > * {{ min-width: 0; }}
.card {{ background: var(--card); border: 1px solid var(--line); border-top: 4px solid var(--line); border-radius: 14px;
  padding: 20px 22px; display: flex; flex-direction: column; gap: 10px; }}
.card.win {{ border-top-color: var(--blue); }} .card.fix {{ border-top-color: var(--red); }}
.card.chart {{ border-top-color: var(--red); }}
.card h3 {{ margin: 0; font-size: 19px; line-height: 1.3; font-weight: 600; }}
.card p {{ margin: 0; }}
.note2 {{ color: var(--soft); font-size: 15px; }}
.tag {{ display: inline-block; width: fit-content; font-size: 12.5px; font-weight: 600; letter-spacing: .06em;
  text-transform: uppercase; padding: 3px 10px; border-radius: 99px; }}
.tag.good {{ color: var(--blue); background: var(--bluebg); }} .tag.work {{ color: var(--red); background: var(--redbg); }}
/* practise next: a matchbook label box */
.focus {{ display: grid; grid-template-columns: auto 1fr; gap: 28px; align-items: center; margin-top: 22px;
  border: 3px solid var(--red); border-radius: 22px; padding: 20px 28px;
  font: 400 clamp(26px, 2.6vw, 40px)/1.08 var(--display); text-transform: uppercase; color: var(--red); }}
.focus p {{ margin: 0; }}
.focus span {{ font: 600 13px var(--text); letter-spacing: .1em; text-transform: uppercase; color: var(--red); }}
svg {{ width: 100%; height: auto; display: block; margin-top: auto; }}
svg .grid {{ stroke: var(--line); stroke-width: 1; }}
svg .ax {{ fill: var(--soft); font: 10.5px var(--text); }}
svg .pl {{ fill: var(--red); font: 600 13px var(--text); paint-order: stroke; stroke: var(--card); stroke-width: 4px; stroke-linejoin: round; }}
svg .ln {{ fill: none; stroke: var(--red); stroke-width: 2.5; }}
svg .pt {{ fill: var(--red); stroke: var(--card); stroke-width: 2; }}
svg .band {{ fill: var(--bluebg); }}
svg .ln2 {{ fill: none; stroke: var(--blue); stroke-width: 2; stroke-dasharray: 5 4; }}
svg .pt2 {{ fill: var(--card); stroke: var(--blue); stroke-width: 2; }}
svg .target {{ stroke: var(--blue); stroke-width: 2; stroke-dasharray: 6 5; }}
.tabs {{ position: sticky; top: 0; z-index: 20; display: flex; gap: 6px; padding: 10px 4vw; background: var(--paper);
  border-top: 2px solid var(--red); border-bottom: 1px solid var(--line); }}
.tabs a {{ color: var(--ink); text-decoration: none; font-weight: 500; font-size: 15px; padding: 7px 16px; border-radius: 99px; }}
.tabs a:hover {{ background: var(--btn); }}
.tabnote {{ margin-left: auto; align-self: center; color: var(--soft); font-size: 14px; }}
.tabs a.on {{ background: var(--red); color: var(--card); }}
.pipe {{ grid-template-columns: repeat(5, 1fr); }}
.grid.flow {{ display: flex; flex-wrap: wrap; }}
.grid.flow > .card {{ flex: 1 1 300px; }}
.card.step {{ border-top-color: var(--red); }}
.step .num {{ font: 400 52px/.9 var(--display); color: var(--red); }}
.step .where {{ margin-top: auto !important; font-size: 12.5px; font-weight: 600; letter-spacing: .07em; text-transform: uppercase; color: var(--blue); }}
.measures {{ grid-template-columns: repeat(3, 1fr); }}
.measure .cols, .measure .col {{ display: flex; flex-direction: column; gap: 10px; }}
.measure.wide {{ grid-column: 1 / -1; }}
.measure.wide .cols {{ display: grid; grid-template-columns: 1fr 1fr; gap: 28px; }}
.measure.wide .tags {{ justify-content: space-between; }}
@media (max-width: 1100px) {{ .measures {{ grid-template-columns: repeat(2, 1fr); }} }}
.card.measure {{ border-top-color: var(--red); scroll-margin-top: 90px; }}
.tags {{ display: flex; gap: 8px; flex-wrap: wrap; }}
.tag.ev {{ color: var(--blue); background: var(--bluebg); }}
.tag.use {{ color: var(--soft); background: transparent; border: 1px solid var(--line); }}
.lab {{ display: flex; flex-direction: column; }}
.lab span {{ font-size: 12px; font-weight: 600; letter-spacing: .07em; text-transform: uppercase; color: var(--soft); margin-bottom: 2px; }}
.bar2 {{ background: var(--bluebg); border-left: 4px solid var(--blue); border-radius: 0 10px 10px 0; padding: 10px 12px; }}
.links {{ display: flex; flex-direction: column; gap: 6px; margin-top: auto; padding-top: 6px; border-top: 1px solid var(--line); }}
.links a, .considered a {{ color: var(--red); font-weight: 600; text-decoration: none; }}
.links a:hover, .considered a:hover {{ text-decoration: underline; }}
.considered {{ margin: 0; padding: 0 0 0 20px; }}
.considered li {{ margin-bottom: 6px; }}
@media (max-width: 1000px) {{ .pipe {{ grid-template-columns: 1fr; }} }}
.rows {{ display: flex; flex-direction: column; gap: 12px; }}
.row {{ display: grid; grid-template-columns: 76px minmax(220px, 1fr) 2fr auto; gap: 24px; align-items: center;
  background: var(--card); border: 1px solid var(--line); border-radius: 14px; padding: 18px 22px; color: inherit;
  text-decoration: none; }}
.row {{ position: relative; }}
.row:hover {{ background: var(--hover); border-color: var(--red); }}
/* the whole card opens the review; "Don't grade this one" sits on top and asks Earshot to leave the call out */
.row .open::after {{ content: ""; position: absolute; inset: 0; border-radius: 14px; }}
.row .act {{ display: flex; flex-direction: column; align-items: flex-end; gap: 10px; }}
.row .gt {{ position: relative; z-index: 1; font-size: 13.5px; color: var(--soft); text-decoration: underline;
  text-underline-offset: 3px; white-space: nowrap; }}
.row .gt:hover {{ color: var(--red); }}
.row .g {{ font: 400 54px/1 var(--display); color: var(--red); text-align: center; }}
.row.out .g {{ color: var(--soft); opacity: .55; }}
.row.out .g span {{ display: block; margin-top: 6px; font-family: inherit; font-size: 10px; font-weight: 600; line-height: 1.2; letter-spacing: .08em; text-transform: uppercase; }}
.row h3 {{ margin: 2px 0 8px; font-size: 19px; font-weight: 600; }}
.row p {{ margin: 0; }}
.meta {{ display: flex; flex-direction: column; }}
.date {{ font-size: 14px; color: var(--blue); }}
.mini {{ height: 8px; border-radius: 99px; background: var(--blue); overflow: hidden; }}
.mini i {{ display: block; height: 100%; background: var(--red); }}
.tl {{ font-size: 14px; color: var(--soft); margin-top: 4px !important; }}
.v {{ display: flex; flex-direction: column; gap: 8px; }}
.one {{ display: flex; flex-direction: column; font-weight: 600; }}
.one span {{ font-size: 12px; font-weight: 600; letter-spacing: .07em; text-transform: uppercase; color: var(--red); }}
.selfr {{ color: var(--soft); font-size: 15px; }}
.open {{ font-weight: 600; color: var(--red); white-space: nowrap; text-decoration: none; }}
footer {{ padding: 0 4vw 48px; color: var(--soft); font-size: 14.5px; }}
footer p {{ margin: 0; border-top: 1px solid var(--line); padding-top: 18px; }}
@media (max-width: 1200px) {{ .charts {{ grid-template-columns: repeat(2, 1fr); }} }}
@media (max-width: 900px) {{ .row {{ grid-template-columns: 64px 1fr; }} .row .v, .row .act {{ grid-column: 1 / -1; }} .row .act {{ align-items: flex-start; }} }}
@media (max-width: 760px) {{
  header, .wrap, footer {{ padding-left: 16px; padding-right: 16px; }}
  .hero {{ gap: 16px; }} .big {{ width: 108px; height: 108px; }} .big b {{ font-size: 46px; }} .big span {{ font-size: 8.5px; }}
  h1 {{ font-size: 23px; }}
  header .top {{ display: block; }} .head {{ display: block; margin-top: 36px; }} .tabnote {{ display: none; }}
  .tabs {{ padding: 8px 12px; }} .sub {{ text-align: left; margin-top: 4px; }}
  .focus {{ grid-template-columns: 1fr; gap: 8px; padding: 18px 20px; }}
  .charts, .grid {{ grid-template-columns: 1fr !important; }}
  .measures {{ grid-template-columns: 1fr; }} .measure.wide .cols {{ grid-template-columns: 1fr; }}
}}
</style></head>
<body>
<header>
  <div class="top"><p>All my calls · private, on this Mac</p><p>{len(items)} graded{f" · {len(every) - len(items)} left out" if len(every) > len(items) else ""} · <a class="dl" href="Learnings.md" download>Download my learnings (.md)</a></p></div>
  <div class="hero">
    <div class="big"><b>{e(latest["letter"] if latest else "–")}</b><span>Latest</span></div>
    <div class="htext"><h1>{t(pats["headline"] if pats else "How you listen, call by call")}</h1>
      <p>{t(trend)}</p></div>
  </div>
</header>
<nav class="tabs"><a href="#calls" data-tab="calls">My calls</a><a href="#science" data-tab="science">The science</a>
  <span class="tabnote">{e("Rebuilds after every call review · last " + datetime.now().strftime("%-d %b, %-I:%M %p"))}</span></nav>
<main class="wrap tab" id="tab-science" hidden>{science_html()}
</main>
<main class="wrap tab" id="tab-calls">
  {pat_html}
  <div class="head"><h2>{t("Trends")}</h2><p class="sub">{t("One point per call, oldest on the left. Hover a point for its date.")}</p></div>
  <div class="grid charts">{chart_html}</div>
  <div class="head"><h2>{t("Every call")}</h2><p class="sub">{t("Newest first. Click a call to open its full review, with the clips.")}</p></div>
  <div class="rows">{"".join(rows)}</div>
</main>
<footer><p>{t("This page lives only on this Mac, in your Meetings folder. It rebuilds itself after every call review. Grades come from the Active-Empathic Listening Scale (Bodie 2011); talk time and monologues from the audio.")}</p></footer>
<script>
(function () {{
  function show() {{
    var want = location.hash.indexOf("#sci") === 0 ? "science" : "calls";
    document.querySelectorAll(".tab").forEach(function (m) {{ m.hidden = m.id !== "tab-" + want; }});
    document.querySelectorAll(".tabs a").forEach(function (a) {{ a.classList.toggle("on", a.dataset.tab === want); }});
  }}
  function jump() {{                       // a link from a review lands on that study's card
    var el = location.hash.length > 4 && location.hash !== "#science" && document.getElementById(location.hash.slice(1));
    if (el) el.scrollIntoView({{block: "start"}}); else window.scrollTo(0, 0);
  }}
  window.addEventListener("hashchange", function () {{ show(); jump(); }}); show(); jump();
  // Earshot rebuilds this page when a call is left out or counted again; reload once it has.
  document.querySelectorAll(".row .gt").forEach(function (a) {{
    a.addEventListener("click", function () {{
      a.textContent = "Updating…"; setTimeout(function () {{ location.reload(); }}, 9000);
    }});
  }});
}})();
</script>
</body></html>
'''


def main(force_patterns=False, want_patterns=True):
    every = calls(everything=True)
    items = [c for c in every if not c["out"]]
    pats = patterns(items, force_patterns) if want_patterns else None
    if pats is None and want_patterns is False:
        try:
            pats = kept_patterns(json.load(open(os.path.join(MEET, "patterns.json"))), items)
        except (OSError, ValueError, KeyError):
            pats = None
    path = os.path.join(MEET, "calls.html")
    with open(path, "w") as f:
        f.write(page(every, pats))
    # The same reviews as markdown: each call's learnings.md and Learnings.md in the meetings folder.
    try:
        import meeting_learnings
        meeting_learnings.main()
    except Exception as err:                                         # the page matters more; say why and carry on
        print("learnings not rebuilt:", err, file=sys.stderr)
    print(path)


if __name__ == "__main__":
    main("--patterns" in sys.argv, "--no-patterns" not in sys.argv)
