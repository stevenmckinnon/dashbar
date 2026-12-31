import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { ArrowDownToLine, Check, Copy, Play, RotateCw, Send, Star } from "lucide-react";
import { FAQ } from "./faq";
import { RELEASE_NOTES, LATEST_VERSION, inline } from "./releases";
import { DashbarDemo } from "./demos/DashbarDemo";
import { AgentsDemo, LimitsDemo, UsageDemo, ServersDemo, SystemDemo, CleanupDemo } from "./demos/FeatureDemos";
import { WindowDemo } from "./demos/WindowDemo";
import { SmallWidget, MediumWidget } from "./demos/Widgets";
import { LimitLine } from "./demos/Instrument";
import { SITE, REPO, BREW, HERO, TOUR, FEATURES_INTRO, FEATURES, WINDOW, WIDGETS, PACE, PRIVACY, INSTALL, SEND_TO_MAC } from "./content";
import { Mark, Footer } from "./Chrome";

// The DMG itself, so the button downloads straight away. The version comes from the update feed at build time;
// if the feed can't be read it falls back to the releases page.
const DOWNLOAD = LATEST_VERSION
  ? `${REPO}/releases/download/v${LATEST_VERSION}/Dashbar-${LATEST_VERSION}.dmg`
  : `${REPO}/releases/latest`;

/* ---------- Hero: the panel, as a short demo ---------- */

function useDark() {
  const [dark, setDark] = useState(() => typeof matchMedia !== "undefined" && matchMedia("(prefers-color-scheme: dark)").matches);
  useEffect(() => {
    const mq = matchMedia("(prefers-color-scheme: dark)");
    const on = () => setDark(mq.matches);
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);
  return dark;
}

/** True while the media query matches, and follows it as the window changes. */
function useMedia(query) {
  const [on, setOn] = useState(() => typeof matchMedia !== "undefined" && matchMedia(query).matches);
  useEffect(() => {
    const mq = matchMedia(query);
    const change = () => setOn(mq.matches);
    change();
    mq.addEventListener("change", change);
    return () => mq.removeEventListener("change", change);
  }, [query]);
  return on;
}

/** Copies the Homebrew command, and says so for a moment. */
function useCopy(text) {
  const [copied, setCopied] = useState(false);
  const copy = async () => {
    try { await navigator.clipboard.writeText(text); setCopied(true); setTimeout(() => setCopied(false), 1800); } catch { /* clipboard blocked */ }
  };
  return [copied, copy];
}

function BrewCommand({ className = "" }) {
  const [copied, copy] = useCopy(BREW);
  return (
    <div className={`brew-cmd ${className}`}>
      <code><span className="prompt" aria-hidden="true">$ </span>{BREW}</code>
      <button type="button" className="copy" onClick={copy} aria-label={copied ? "Copied" : "Copy the Homebrew command"}>
        {copied ? <Check size={16} strokeWidth={2} aria-hidden="true" /> : <Copy size={16} strokeWidth={1.75} aria-hidden="true" />}
      </button>
      <span className="sr" role="status">{copied ? "Command copied" : ""}</span>
    </div>
  );
}

// Phones and tablets can't run a Mac app, so there the button sends the link on instead. Touch with no hover
// catches iPads too, which call themselves Macs; a Mac never matches, trackpad or not.
const TOUCH_ONLY = "(hover: none) and (pointer: coarse)";

function DownloadButton({ className = "" }) {
  const touchOnly = useMedia(TOUCH_ONLY);
  if (touchOnly) return <SendToMac className={className} />;
  return (
    <a className={`btn ${className}`} href={DOWNLOAD}>
      <ArrowDownToLine size={19} strokeWidth={2} aria-hidden="true" />Download for macOS
    </a>
  );
}

const SEND_URL = `${SITE}#install`;
const MAILTO = `mailto:?subject=${encodeURIComponent(SEND_TO_MAC.subject)}&body=${encodeURIComponent(`${SEND_TO_MAC.body} ${SEND_URL}`)}`;

/** The share sheet (email, AirDrop, Notes, Messages) where there is one, else a new email to yourself. Sends nothing itself. */
function SendToMac({ className = "" }) {
  const send = async () => {
    if (navigator.share) {
      try { await navigator.share({ title: "Dashbar", text: SEND_TO_MAC.body, url: SEND_URL }); return; }
      catch (e) { if (e?.name === "AbortError") return; /* no share sheet after all: fall through to email */ }
    }
    window.location.href = MAILTO;
  };
  return (
    <div className="send-to-mac">
      <button type="button" className={`btn ${className}`} onClick={send}>
        <Send size={18} strokeWidth={2} aria-hidden="true" />{SEND_TO_MAC.button}
      </button>
      <p className="send-note">{SEND_TO_MAC.note}</p>
    </div>
  );
}

function NavBar() {
  const [scrolled, setScrolled] = useState(false);
  useEffect(() => {
    const on = () => setScrolled(window.scrollY > 8);
    on();
    window.addEventListener("scroll", on, { passive: true });
    return () => window.removeEventListener("scroll", on);
  }, []);
  return (
    <div className="navbar" data-scrolled={scrolled || undefined}>
      <nav className="nav wrap" aria-label="Primary">
        <a className="brand" href="#top"><Mark /> Dashbar</a>
        <ul>
          <li><a href="#features">Features</a></li>
          <li><a href="#window">Window</a></li>
          <li className="nav-pace"><a href="#pace">Pace</a></li>
          <li><a href="#privacy">Privacy</a></li>
          <li><a href="#faq">FAQ</a></li>
          <li className="nav-docs"><a href="/docs">Docs</a></li>
          <li className="nav-star">
            <a className="btn small ghost" href={REPO}>
              <Star size={16} strokeWidth={1.75} aria-hidden="true" /><span className="label">Star on GitHub</span>
            </a>
          </li>
          <li><a className="btn small" href="#install">Install</a></li>
        </ul>
      </nav>
    </div>
  );
}

/** Opens the FAQ entry with this id, so following a link to it shows the answer, not just the question. */
function openFaq(id) {
  const item = document.getElementById(id);
  if (item instanceof HTMLDetailsElement) item.open = true;
}

/** "Works with Claude Code, Codex, … and OpenCode", each name a link to the FAQ answer that says what it gets. */
function WorksWith() {
  const { lead, tools, faq } = HERO.worksWith;
  return (
    <p className="note works-with">
      {lead}{" "}
      {tools.map((tool, i) => (
        <span key={tool}>
          <a href={`#${faq}`} onClick={() => openFaq(faq)}>{tool}</a>
          {i < tools.length - 2 ? ", " : i === tools.length - 2 ? " and " : null}
        </span>
      ))}
    </p>
  );
}

function Hero() {
  const dark = useDark();
  const touchOnly = useMedia(TOUCH_ONLY);
  const [run, setRun] = useState(0);
  return (
    <header className="wrap hero">
      <div className="hero-copy">
        <h1 id="top">{HERO.headline}</h1>
        <p className="lede"><Inline text={HERO.lede} /></p>
        <div className="actions">
          <DownloadButton />
          {/* A Terminal command is no use on a phone; the Install section still has it for later. */}
          {touchOnly ? null : <BrewCommand />}
        </div>
        <WorksWith />
        {/* What the Mac needs is for the Mac; on a phone the Install section still says it. */}
        {touchOnly ? null : <p className="note">{LATEST_VERSION ? <>Version {LATEST_VERSION}. </> : null}{HERO.note}</p>}
      </div>
      <div className="demo" data-ss-fill="">
        <div role="img" aria-label="A short animation of Dashbar's panel, opened from the menu bar. Overview says one agent is working and nothing needs you, then lists the working and idle workspaces and the plan limits, each drawn as a runway to its reset. Then the dev servers, two of them barely used, and the Usage tab, where Claude Code’s and Codex’s limits draw in and every limit is on course.">
          <div aria-hidden="true"><DashbarDemo key={run} dark={dark} /></div>
        </div>
        <div className="caption-row">
          <p className="caption">In your menu bar you see the icon and how many agents are working. Click it to open the panel.</p>
          <button className="replay-pill" type="button" onClick={() => setRun((n) => n + 1)}><RotateCw size={14} strokeWidth={2} aria-hidden="true" />Replay<span className="sr-only"> the demo</span></button>
        </div>
      </div>
    </header>
  );
}

/* ---------- The launch film ---------- */

// Never autoplays and loads nothing until asked: the poster is all a visitor downloads unless they press play.
function Tour() {
  const video = useRef(null);
  const [started, setStarted] = useState(false);
  const play = () => {
    const v = video.current;
    if (!v) return;
    v.currentTime = 0;
    v.play();
    setStarted(true);
  };
  return (
    <section className="wrap tour" id="tour" aria-labelledby="tour-h">
      <div className="section-head">
        <h2 id="tour-h">{TOUR.heading}</h2>
        <p>{TOUR.lede}</p>
      </div>
      <div className="tour-film">
        <div className="film">
          <video ref={video} src="/launch.mp4" poster="/launch-poster.jpg" preload="none" playsInline muted
            controls={started} width="1920" height="1080"
            aria-label="Dashbar's 30-second launch film. The menu bar icon turns to a raised hand; the notch opens on a permission prompt and Allow once is pressed. Then the Overview panel with every session by project, the Claude and Codex plan limits drawn as runways to their reset, Claude’s running out early and Codex’s on course, idle dev servers, 7 GB of caches you can rebuild, and the Dashbar window's History page." />
          {!started && (
            <button className="film-play" type="button" onClick={play}>
              <Play size={18} strokeWidth={2.25} aria-hidden="true" />Play<span className="sr-only"> the 30-second film</span>
            </button>
          )}
        </div>
        <div className="caption-row">
          <p className="caption">{TOUR.caption}</p>
          {started && (
            <button className="replay-pill" type="button" onClick={play}><RotateCw size={14} strokeWidth={2} aria-hidden="true" />Replay<span className="sr-only"> the film</span></button>
          )}
        </div>
      </div>
    </section>
  );
}

/* ---------- What it shows ---------- */

// Each feature's words are in content.js; its demo is matched by name.
const DEMOS = {
  "Agents, and when they need you": AgentsDemo,
  "Plan limits, with pace": LimitsDemo,
  "Usage and estimated cost": UsageDemo,
  "Idle servers": ServersDemo,
  System: SystemDemo,
  "Clean-up": CleanupDemo,
};

const ITEMS = FEATURES.map(({ name, text, more }) => {
  if (!DEMOS[name]) throw new Error(`No demo for the feature "${name}"`);
  return { name, text, more, Demo: DEMOS[name] };
});

function Feature({ Demo, name, text, more }) {
  const dark = useDark();
  const [run, setRun] = useState(0);
  return (
    <article className="feature">
      <div className="feature-text">
        <h3>{name}</h3>
        <p><Inline text={text} /></p>
        {more && <p className="feature-more"><a href={more.href}>{more.label}</a></p>}
        <button className="replay-pill" type="button" onClick={() => setRun((n) => n + 1)}>
          <RotateCw size={14} strokeWidth={2} aria-hidden="true" />Replay<span className="sr-only"> the {name.toLowerCase()} demo</span>
        </button>
      </div>
      <div className="feature-art" data-ss-fill="">
        <div className="art" role="img" aria-label={`A short animation of the ${name.toLowerCase()} view.`}>
          <div aria-hidden="true"><Demo key={run} dark={dark} /></div>
        </div>
      </div>
    </article>
  );
}

// On phones the first three features keep their demos and the rest are a short list of words, so six demos don't
// stack into six screens. Each demo that is shown still plays once and has its Replay pill.
const DEMOS_ON_PHONES = 3;

function Brief({ name, text, more }) {
  return (
    <article className="feature-brief">
      <h3>{name}</h3>
      <p><Inline text={text} /></p>
      {more && <p className="feature-more"><a href={more.href}>{more.label}</a></p>}
    </article>
  );
}

function Features() {
  const phone = useMedia("(max-width: 600px)");
  const shown = phone ? ITEMS.slice(0, DEMOS_ON_PHONES) : ITEMS;
  const brief = phone ? ITEMS.slice(DEMOS_ON_PHONES) : [];
  return (
    <section className="wrap features" id="features" aria-labelledby="features-h">
      <div className="section-head">
        <h2 id="features-h">What it shows</h2>
        <p>{FEATURES_INTRO}</p>
      </div>
      <div className="feature-list">
        {shown.map((it) => <Feature key={it.name} {...it} />)}
        {brief.length > 0 && <div className="feature-briefs">{brief.map((it) => <Brief key={it.name} {...it} />)}</div>}
      </div>
    </section>
  );
}

/* ---------- Beyond the menu bar: the Dashbar window, then the desktop widgets ---------- */

function WindowSection() {
  const dark = useDark();
  const [run, setRun] = useState(0);
  return (
    <section className="wrap window" id="window" aria-labelledby="window-h">
      <div className="section-head window-head">
        <h2 id="window-h">{WINDOW.heading}</h2>
        <p>{`${WINDOW.before} `}<kbd>{WINDOW.shortcut}</kbd>{WINDOW.after}</p>
      </div>
      <div className="window-demo">
        <div role="img" aria-label="A short animation of the Dashbar window. It opens on Overview: one agent working, then a table of every workspace by state, with the plan limits and today's figures under it. Clicking storefront-web opens its page: Claude is working, three subagents running and one done, a CPU trace of the last two minutes, uptime 52 minutes, CPU 12%, memory 1.11 GB and energy 3.1 watts. Then its subagents arrive, its session at 34% context, its dev server on port 3000, and the processes behind the numbers.">
          <div aria-hidden="true"><WindowDemo key={run} dark={dark} /></div>
        </div>
        <div className="caption-row">
          <p className="caption">{WINDOW.caption}</p>
          <button className="replay-pill" type="button" onClick={() => setRun((n) => n + 1)}><RotateCw size={14} strokeWidth={2} aria-hidden="true" />Replay<span className="sr-only"> the window demo</span></button>
        </div>
      </div>
      <div className="widgets" id="widgets">
        <div className="widgets-text">
          <h3>{WIDGETS.heading}</h3>
          <p>{WIDGETS.text}</p>
        </div>
        {/* Built in HTML to mirror the app's widget views (demos/Widgets.tsx), with the app's invented demo data. */}
        <div className="widgets-row">
          <div className="widget-shot widget-small"><SmallWidget label={WIDGETS.altSmall} /></div>
          <div className="widget-shot widget-medium"><MediumWidget label={WIDGETS.altMedium} /></div>
        </div>
      </div>
    </section>
  );
}

/* ---------- Pace, worked out the way the app does it ---------- */

const WINDOW_HOURS = 5;
const ELAPSED_HOURS = 2;
// The limit is drawn larger than the app's point size, up to 1.25 times, so its 11-point verdict reads beside the
// page's own text, but never so large that it is narrower than the app's 388-point panel runway while there is room.
const RUNWAY_WIDTH = 388;
const RUNWAY_ZOOM = 1.25;

// Fmt.span cut down to the minute, as Words.minutes (ReadoutRules.swift): "1h 46m", "3h", "40m".
function spanMinutes(seconds) {
  const m = Math.floor(Math.max(0, seconds) / 60 + 0.001);
  if (m < 60) return `${m}m`;
  if (m < 1440) return m % 60 === 0 ? `${Math.floor(m / 60)}h` : `${Math.floor(m / 60)}h ${m % 60}m`;
  const h = Math.floor(m / 60);
  return h % 24 === 0 ? `${Math.floor(h / 24)}d` : `${Math.floor(h / 24)}d ${h % 24}h`;
}
// ReadoutFormat.time and .dayAndTime: the locale's own clock, "16:03" or "4:03 PM"; "Sat 00:13".
const clock = (d) => d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
const dayClock = (d) => `${d.toLocaleDateString([], { weekday: "short" })} ${clock(d)}`;

// RunwayModel.make (Sources/Dashbar/RunwayModel.swift) for one fixed case: a 5-hour limit, 2 hours in, `used` percent
// so far, readings a straight line from 0 at the window's start. The verdict is RateLimit.pace(now:)'s (Usage.swift):
// used up from 100%; otherwise the rate so far projected forward, "runs out" when it reaches 100% before the reset
// (never before RunwayModel.forecastFrom, a quarter of the window: 2 of 5 hours is past it), within
// RunwayModel.atResetWithin (60 s) of the reset "about when it resets", else on course at the projected share.
// The words are RunwayModel's verdictLead, verdictRest and resetWords; the tone is RunwayTone as PanelLimitLine picks
// it (warn running out, bad used up). Not ported: RunwayModel.holdMargin, which keeps "runs out" for a reading or two
// as it drops back under 100%. It needs the previous reading, and a slider has none: the plain rule is used.
function runway(used, now) {
  const window = WINDOW_HOURS * 3600;
  const resetsAt = now + (WINDOW_HOURS - ELAPSED_HOURS) * 3600e3;
  const remaining = (resetsAt - now) / 1000;
  const expected = Math.min(100, Math.max(0, (1 - remaining / window) * 100)); // RateLimit.expectedPercent
  const xNow = expected / 100;
  const points = [[0, 0], [xNow, Math.min(1, used / 100)]];
  const reset = `resets ${clock(new Date(resetsAt))} · in ${spanMinutes(remaining)}`; // RunwayModel.resetWords
  const head = { points, now: xNow, words: spanMinutes(remaining) }; // UsageRules.shortLimitWords

  if (used >= 100) {
    // .usedUp: the red runs from the first point at PlanHistory.limitHit (99.5%), here now.
    const since = points.find(([, u]) => u >= 0.995)?.[0] ?? xNow;
    return { ...head, state: { kind: "usedUp", since }, tone: "bad", words: `back in ${spanMinutes(remaining)}`, verdict: { lead: "Used up", rest: ` · resets in ${spanMinutes(remaining)}` },
      figure: { text: "Out", unit: "until it resets" } };
  }
  const elapsed = window * expected / 100;
  const perSecond = used / elapsed;
  if (perSecond > 0) {
    const runsOut = now + ((100 - used) / perSecond) * 1000;
    if (runsOut < resetsAt && expected >= 25) {
      const atReset = (resetsAt - runsOut) / 1000 < 60; // RunwayModel.runsOutAtReset
      const at = new Date(runsOut);
      const sameDay = at.toDateString() === new Date(now).toDateString();
      return {
        ...head, tone: "warn", words: atReset ? "runs out at the reset" : `runs out ${sameDay ? clock(at) : dayClock(at)}`,
        state: { kind: "runsOutEarly", at: atReset ? 1 : (runsOut - (resetsAt - window * 1000)) / (window * 1000) },
        verdict: atReset
          ? { lead: "Runs out about when it resets", rest: "", reset }
          : { lead: sameDay ? `Runs out at ${clock(at)}` : `Runs out ${dayClock(at)}`, rest: ` · ${spanMinutes((resetsAt - runsOut) / 1000)} before reset`, reset },
        figure: { text: spanMinutes((runsOut - now) / 1000), unit: "to run out" },
      };
    }
  }
  const projected = Math.min(100, used * 100 / Math.max(expected, 0.0001));
  return {
    ...head, state: { kind: "onCourse" }, forecast: projected / 100,
    verdict: { lead: "On course", rest: ` · about ${Math.round(projected)}% used at reset`, reset },
    figure: used > 0 ? { text: "Lasts", unit: "until it resets" } : { text: "All", unit: "to spare" },
  };
}

function Pace() {
  const [used, setUsed] = useState(62);
  const dark = useDark();
  const r = runway(used, Date.now());
  // The runway is drawn at a width in points, never stretched (Instrument.tsx), so it follows its box's width.
  const box = useRef(null);
  const [room, setRoom] = useState(RUNWAY_WIDTH);
  const zoom = Math.min(RUNWAY_ZOOM, Math.max(1, room / RUNWAY_WIDTH));
  const width = Math.floor(room / zoom);
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(([e]) => setRoom(e.contentRect.width));
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  // As RunwayVerdict's ViewThatFits: when the whole verdict doesn't fit beside the reset words, leave out its rest.
  const [short, setShort] = useState(false);
  const verdictKey = `${r.verdict.lead}${r.verdict.rest}${r.verdict.reset ?? ""}${width}`;
  useLayoutEffect(() => setShort(false), [verdictKey]);
  useLayoutEffect(() => {
    const span = box.current?.querySelector(".in-runway-verdict > span:first-child");
    if (!short && span && span.scrollWidth > span.clientWidth + 0.5) setShort(true);
  });
  const verdict = short ? { ...r.verdict, rest: "" } : r.verdict;
  return (
    <section className="wrap pace" id="pace" aria-labelledby="pace-h">
      <div className="pace-text">
        <h2 id="pace-h">{PACE.heading}</h2>
        <p>{`${PACE.lead} Move the slider to try it: you are `}{ELAPSED_HOURS} hours into a {WINDOW_HOURS}-hour window.</p>
        <div className="control">
          <label htmlFor="used"><span>Used so far</span><output htmlFor="used">{used}%</output></label>
          <input id="used" type="range" min="0" max="100" step="1" value={used} onChange={(e) => setUsed(+e.target.value)} aria-valuetext={`${used} percent used`} />
        </div>
      </div>
      <div className="pace-result">
        <div className="figure" aria-live="polite" aria-atomic="true"><span>{r.figure.text}</span><small>{r.figure.unit}</small></div>
        <div ref={box} className="pace-panel in in-surface" data-theme={dark ? "dark" : "light"}>
          <div style={{ zoom }}>
            <LimitLine tool="claude" name="Claude" window="5-hour" used={used} forecast={r.tone === "warn" ? 100 : r.forecast && r.forecast * 100}
              words={r.words} tone={r.tone}
              chart={{ width, verdict, spec: { points: r.points, now: r.now, forecast: r.forecast, state: r.state } }} />
          </div>
        </div>
        <p className="pace-note">{PACE.note}</p>
      </div>
    </section>
  );
}

/* ---------- What's new ---------- */

function Inline({ text }) {
  return inline(text).map(({ key, tag: Tag, text: t }) => (Tag ? <Tag key={key}>{t}</Tag> : t));
}

function WhatsNew() {
  const shown = RELEASE_NOTES.slice(0, 1);
  if (!shown.length) return null;
  return (
    <section className="wrap news" id="whats-new" aria-labelledby="news-h">
      <h2 id="news-h">What’s new</h2>
      <div className="news-list">
        {shown.map(({ version, date, blocks }) => (
          <article key={version}>
            <h3>
              {version}
              <time dateTime={date.toISOString().slice(0, 10)}>
                {date.toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" })}
              </time>
            </h3>
            {blocks.map((b, i) =>
              b.list ? (
                <ul key={i}>{b.items.map((item) => <li key={item}><Inline text={item} /></li>)}</ul>
              ) : (
                <p key={i}><Inline text={b.text} /></p>
              ),
            )}
          </article>
        ))}
        <a className="link" href={`${REPO}/releases`}>All releases</a>
      </div>
    </section>
  );
}

/* ---------- Questions ---------- */

function Faq() {
  // A visit to /#faq-agents (or any entry's id) opens that entry.
  useEffect(() => {
    const open = () => { if (location.hash.startsWith("#faq-")) openFaq(location.hash.slice(1)); };
    open();
    addEventListener("hashchange", open);
    return () => removeEventListener("hashchange", open);
  }, []);
  return (
    <section className="wrap faq" id="faq" aria-labelledby="faq-h">
      <h2 id="faq-h">Questions</h2>
      <div className="faq-list">
        {FAQ.map(({ id, q, a, more }) => (
          <details key={id} id={id}>
            <summary>{q}</summary>
            <p>{a}</p>
            {more && <p className="faq-more"><a href={more.href}>{more.label}</a></p>}
          </details>
        ))}
      </div>
    </section>
  );
}

/* ---------- What it reads, and what it sends ---------- */

function Privacy() {
  return (
    <section className="privacy" id="privacy" aria-labelledby="privacy-h">
      <div className="privacy-inner">
        <h2 id="privacy-h">{PRIVACY.heading}</h2>
        <div className="reads">
          <h3>Reads</h3>
          <ul>
            {PRIVACY.summary.map((item) => <li key={item}><Inline text={item} /></li>)}
          </ul>
          <p className="policy-link"><a href="/privacy#reads">{PRIVACY.fullReads}</a></p>
        </div>
        <div className="sends">
          <h3>Sends</h3>
          <p>{PRIVACY.sendsIntro}</p>
          <ul>
            {PRIVACY.sends.map((item) => <li key={item}><Inline text={item} /></li>)}
          </ul>
          <p className="check">The code is <a href={REPO}>on GitHub</a> if you want to check.</p>
          <p className="site-note">{PRIVACY.siteNote}</p>
          <p className="policy-link"><a href="/privacy">{PRIVACY.policyLink}</a></p>
        </div>
      </div>
    </section>
  );
}

/* ---------- Install ---------- */

function Install() {
  return (
    <section className="wrap install" id="install" aria-labelledby="install-h">
      <div className="install-inner">
        <Mark size={56} />
        <h2 id="install-h">{INSTALL.heading}</h2>
        <p className="install-lede">{INSTALL.lede}</p>
        <div className="ways">
          <div className="how">
            <h3>Download</h3>
            <p>{INSTALL.download}</p>
            <DownloadButton />
          </div>
          <div className="how brew">
            <h3>Homebrew</h3>
            <p><Inline text={INSTALL.brew} /></p>
            <BrewCommand className="block" />
          </div>
        </div>
      </div>
    </section>
  );
}

export default function App() {
  return (
    <>
      <NavBar />
      <Hero />
      <main>
        <Tour />
        <Features />
        <WindowSection />
        <Pace />
        <Privacy />
        <WhatsNew />
        <Faq />
        <Install />
      </main>
      <Footer />
    </>
  );
}
