import { Pause, RotateCw, Search, Settings, SquareArrowOutUpRight, ArrowUpRight } from 'lucide-react'
import { Bar, Stage, type Act } from '../stageshow/kit'
import { Chevron, Glyph, GroupHeading, Hairline, KeyHints, PANEL_TABS, Readout, Row, RunwayBlock, TabBar, type RunwaySpec } from './Instrument'
import './dashbar-demo.css'

// The card design's parts, still used by FeatureDemos.tsx and WindowDemo.tsx until they are rebuilt on Instrument.
export { CardHead, CLAUDE_LIMITS, CODEX_LIMITS, FillerRow, HourBars, Mark, NowSession, NowTitle, QuickActions, Servers, SplitLine, ToolCard, UsageTop, WorkspaceRow } from './legacy-cards'

// Dashbar's panel in its Instrument design, hung from the menu bar. It opens on Overview (one agent working, the
// idle workspaces, the plan limits as runways), looks at Servers (two are barely used), then at Usage, where each
// limit's runway draws in and its verdict arrives, and the story ends. That last frame is also the poster.
//
// Every word is copied from the app's own demo data (`--snapshot --demo --hosted` with DASHBAR_DEMO_STATUSLINE=1, so
// no plan name or Experimental tag: the site recommends the status line). The sizes are the app's points; the panel
// is 420 wide, as in the app.

type S = {
  /** 0 Overview, 1 Usage, 2 Servers (the tab bar's order) */
  tab: number
  /** Seconds past 4:10 on Overview's running clock */
  tick: number
  /** How many server rows have arrived */
  rows: number
  /** Usage: the runways draw in, then their verdicts arrive */
  drawn: boolean
  verdicts: boolean
}

const initial: S = { tab: 0, tick: 0, rows: 0, drawn: false, verdicts: false }
const POSTER: S = { tab: 1, tick: 0, rows: 4, drawn: true, verdicts: true }

const REST = { wide: { x: 458, y: 610 }, compact: { x: 420, y: 610 } }
const TARGETS = PANEL_TABS.map((_, i) => `tab-${i}`)
/** The panel's height on each tab, as the app fits it: Overview 660, Usage 658, Servers 447. */
const HEIGHT = [660, 658, 447]

async function script(a: Act<S>) {
  // Time to read Overview while its clock runs
  await a.wait(1000)
  await a.set({ tick: 1 })
  await a.wait(1000)
  await a.set({ tick: 2 })

  // Servers: four arrive; the readout says two are barely used
  await a.move('tab-2')
  await a.wait(150)
  await a.click()
  await a.set({ tab: 2 })
  await a.wait(120)
  await a.stagger([1, 2, 3, 4], (n) => a.set({ rows: n }), 110)
  await a.wait(2400)

  // Usage: each limit's runway draws in, then the verdicts in words
  await a.move('tab-1')
  await a.wait(150)
  await a.click()
  await a.set({ tab: 1 })
  await a.wait(450)
  await a.set({ drawn: true })
  await a.wait(1200)
  await a.set({ verdicts: true })
  await a.move('rest')
}

export function DashbarDemo({ dark = false }: { dark?: boolean }) {
  return (
    <Stage
      width={480}
      height={716}
      compact={{ below: 420, width: 436, height: 716 }}
      initial={initial}
      poster={POSTER}
      script={script}
      play="once"
      cursor={{ at: REST, style: 'real' }}
      theme={dark ? 'dark' : 'light'}
      greys="cool"
      className="dd dp"
    >
      {(s, _rect, layout) => (
        <>
          <MenuBar />
          <div className="dp-panel in in-surface" data-layout={layout} style={{ height: HEIGHT[s.tab] }}>
            <Header />
            <TabBar tabs={PANEL_TABS} on={s.tab} targets={TARGETS} />
            <div className="dp-body">
              <div className="dp-pane" data-on={s.tab === 0 || undefined}><Overview tick={s.tick} /></div>
              <div className="dp-pane" data-on={s.tab === 1 || undefined}><Usage s={s} /></div>
              <div className="dp-pane" data-on={s.tab === 2 || undefined}><ServersTab rows={s.rows} /></div>
            </div>
            <Footer usage={s.tab === 1} />
          </div>
          <span data-target="rest" style={{ position: 'absolute', left: REST[layout].x, top: REST[layout].y }} />
        </>
      )}
    </Stage>
  )
}

/* ---------- The menu bar and the panel's chrome ---------- */

function MenuBar() {
  return (
    <div className="dp-menubar">
      <div className="dp-menus">
        {[34, 24, 28, 32].map((w, i) => <Bar key={i} w={w} h={6} style={{ background: 'var(--dp-bar-ink)' }} />)}
      </div>
      <div className="dp-status">
        {[14, 14, 18].map((w, i) => <Bar key={i} w={w} h={6} style={{ background: 'var(--dp-bar-ink)' }} />)}
        <span className="dp-item" data-open>
          <svg width="16" height="16" viewBox="0 0 48 48" aria-hidden="true"><path d="M8 26a16 16 0 0 1 32 0" fill="none" stroke="currentColor" strokeWidth="7" strokeLinecap="round" /><rect x="4" y="33" width="40" height="10" rx="5" fill="currentColor" /></svg>
          <span>1</span>
        </span>
      </div>
    </div>
  )
}

/** "Dashbar", the counts in words, then pause, refresh and open window (40 tall). */
function Header() {
  return (
    <div className="in-header">
      <span className="in-brand">Dashbar</span>
      <span className="in-counts"><span data-tone="working">1 working</span></span>
      <span className="in-iconbar">
        <span className="in-iconbtn" data-lucide><Pause fill="currentColor" strokeWidth={0} style={{ width: 18, height: 18 }} /></span>
        <span className="in-iconbtn" data-lucide><RotateCw strokeWidth={1.9} /></span>
        <span className="in-iconbtn" data-lucide><SquareArrowOutUpRight strokeWidth={1.8} /></span>
      </span>
    </div>
  )
}

/** Key hints for the tab, "7 GB rebuildable ›", the filter's magnifier and the gear. */
function Footer({ usage }: { usage: boolean }) {
  return (
    <div className="in-footer">
      <KeyHints hints={usage
        ? [['↑↓', 'select'], ['⏎', 'open'], ['←→', 'range'], ['1–5', 'tabs']]
        : [['↑↓', 'select'], ['⏎', 'open'], ['1–5', 'tabs'], ['⌘K', 'filter']]} />
      <span className="in-link-btn"><b>7 GB</b>&nbsp;rebuildable ›</span>
      <span className="in-iconbtn" data-lucide><Search strokeWidth={1.8} /></span>
      <span className="in-iconbtn" data-lucide><Settings strokeWidth={1.6} /></span>
    </div>
  )
}

/* ---------- Overview ---------- */

const CLAUDE_5H: RunwaySpec = {
  points: [[0, 0.01], [0.12, 0.16], [0.28, 0.22], [0.39, 0.43], [0.5, 0.54], [0.562, 0.55]],
  now: 0.562, forecast: 0.98,
}
const CODEX_WEEKLY_TICKS = [0, 1, 2, 3, 4, 5, 6].map((k) => 0.042 + k / 7)
const CODEX_WEEKLY: RunwaySpec = {
  points: [[0, 0], [0.099, 0], [0.117, 0.14], [0.242, 0.14], [0.266, 0.31], [0.415, 0.34]],
  now: 0.415, forecast: 0.82, dayTicks: CODEX_WEEKLY_TICKS,
}

function Overview({ tick }: { tick: number }) {
  const clock = `4:${String(10 + tick).padStart(2, '0')}`
  return (
    <>
      <Readout
        line1="One agent working." line2="Nothing needs you."
        figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }}
        cells={[
          { label: 'Subagents', value: '3', unit: 'running' },
          { label: 'Idle', value: '3' },
          { label: 'Servers', value: '4' },
          { label: 'Claude 5-hour', value: '55', unit: '%' },
        ]}
      />
      <Hairline />
      <div className="dp-table">
        <div className="in-group">
          <GroupHeading title="Working" count={1} tone="working" column="running for" />
          <Row n={1} tool="claude" title="storefront-web" value={clock}
            caption={{ text: 'Add Stripe checkout and webhooks', plus: '+3', tail: '· Sonnet · 34%' }} />
        </div>
        <div className="in-group">
          <GroupHeading title="Idle" count={4} column="idle for" rule />
          <Row n={2} tool="claude" title="billing-api" inline="Opus" ports={[4000]} value="38m" compact />
          <Row n={3} tool="claude" title="docs-site" inline="Sonnet" ports={[5173]} value="1h 35m" compact />
          <Row n={4} tool="claude" title="notes-ios" inline="Opus" value="2h 50m" compact />
          <Row n={5} tool="server" title="ml-notebooks" inline="python jupyter-lab ·" ports={[8888]} value="—" compact />
        </div>
        <div className="dp-also">Also running: Codex</div>
        <div className="dp-limits">
          <GroupHeading title="Plan limits" column={<>Usage ›</>} rule />
          <div className="in-runways dp-limits-list">
            <RunwayBlock tool="claude" name="Claude" window="5-hour" used={55} spec={CLAUDE_5H}
              verdict={{ lead: 'On course', rest: ' · about 98% at reset', reset: 'resets 16:38 · in 2h 11m' }} />
            <RunwayBlock tool="codex" name="Codex" window="Weekly" used={34} spec={CODEX_WEEKLY}
              verdict={{ lead: 'On course', rest: ' · about 82% at reset', reset: 'resets Mon 16:50' }} />
          </div>
        </div>
      </div>
    </>
  )
}

/* ---------- Usage: one block per tool ---------- */

const CLAUDE_WEEKLY_TICKS = [0.129, 0.271, 0.414, 0.557, 0.701, 0.844, 0.987]
const CLAUDE_WEEKLY: RunwaySpec = {
  points: [[0, 0], [0.04, 0], [0.089, 0.08], [0.187, 0.08], [0.23, 0.14], [0.273, 0.17], [0.328, 0.17], [0.371, 0.26], [0.403, 0.32], [0.485, 0.32], [0.501, 0.38]],
  now: 0.501, forecast: 0.76, dayTicks: CLAUDE_WEEKLY_TICKS, today: [0.414, 0.557],
}
const CODEX_5H: RunwaySpec = {
  points: [[0, 0.02], [0.1, 0.08], [0.2, 0.14], [0.28, 0.19], [0.322, 0.21]],
  now: 0.322, forecast: 0.66,
}
const CODEX_WEEKLY_USAGE: RunwaySpec = { ...CODEX_WEEKLY, today: [0.329, 0.471] }

function Usage({ s }: { s: S }) {
  const v = (lead: string, rest: string, reset: string) => ({ lead, rest, reset })
  return (
    <div className="dp-usage" data-verdicts={s.verdicts || undefined}>
      <Readout
        line1="Every limit is on course." line2="Claude did 94% of today's work."
        figure={{ value: '162', unit: 'M', caption: 'tokens today' }}
        cells={[
          { label: 'Estimated cost', value: '≈ $59.09' },
          { label: 'Sessions', value: '6' },
          { label: 'Subagents', value: '25', unit: '%' },
          { label: 'Busiest hour', value: '11:00' },
        ]}
      />
      <div className="dp-range">
        <span>Tokens and cost for</span>
        <span className="dp-range-pick"><b>Today</b><span>7d</span><span>14d</span></span>
      </div>
      <div className="dp-block">
        <BlockHeading tool="claude" name="Claude Code" />
        <div className="in-runways">
          <RunwayBlock tool="claude" window="5-hour" used={55} spec={CLAUDE_5H} drawn={s.drawn}
            verdict={v('On course', ' · about 98% at reset', 'resets 16:38 · in 2h 11m')} />
          <RunwayBlock tool="claude" window="Weekly" used={38} spec={CLAUDE_WEEKLY} drawn={s.drawn}
            verdict={v('On course', ' · about 76% at reset', 'resets Mon 02:26')} />
        </div>
        <TodayRow tokens="153M" cost="$56" />
      </div>
      <div className="dp-block">
        <BlockHeading tool="codex" name="Codex" />
        <div className="in-runways">
          <RunwayBlock tool="codex" window="5-hour" used={21} spec={CODEX_5H} drawn={s.drawn}
            verdict={v('On course', ' · about 66% at reset', 'resets 17:50 · in 3h 23m')} />
          <RunwayBlock tool="codex" window="Weekly" used={34} spec={CODEX_WEEKLY_USAGE} drawn={s.drawn}
            verdict={v('On course', ' · about 82% at reset', 'resets Mon 16:50')} />
        </div>
        <TodayRow tokens="9.5M" cost="$2.60" />
      </div>
    </div>
  )
}

/** A tool's heading (26 tall): glyph, name, and the way to History on the right. */
function BlockHeading({ tool, name }: { tool: 'claude' | 'codex'; name: string }) {
  return (
    <div className="dp-block-h">
      <Glyph tool={tool} />
      <b>{name}</b>
      <span className="in-iconbtn dp-history"><ArrowUpRight strokeWidth={1.4} /></span>
    </div>
  )
}

/** "Today · 153M tokens · about $56 ›": opens into hours. */
function TodayRow({ tokens, cost }: { tokens: string; cost: string }) {
  return (
    <div className="dp-today">
      <span><b>Today</b> · <b>{tokens}</b> tokens · about <b>{cost}</b></span>
      <Chevron />
    </div>
  )
}

/* ---------- Servers ---------- */

const SERVERS = [
  { port: 3000, name: 'storefront-web', tool: 'claude' as const, caption: 'Started by Claude · up 52m · node next dev', mem: '412 MB' },
  { port: 4000, name: 'billing-api', tool: 'server' as const, caption: 'Barely used · up 20h · node server.js', mem: '186 MB' },
  { port: 5173, name: 'docs-site', tool: 'claude' as const, caption: 'Started by Claude · up 3h · node vite', mem: '144 MB' },
  { port: 8888, name: 'ml-notebooks', tool: 'server' as const, caption: 'Barely used · up 1d 3h · python jupyter-lab', mem: '238 MB' },
]

function ServersTab({ rows }: { rows: number }) {
  return (
    <>
      <Readout
        line1="Four servers running." line2="Two are barely used."
        figure={{ value: '980', unit: 'MB', caption: 'memory in all' }}
        cells={[
          { label: 'Started by Claude', value: '2' },
          { label: 'Outside projects', value: '0' },
          { label: 'Ports', value: '4' },
          { label: 'Oldest', value: '1d 3h' },
        ]}
      />
      <Hairline />
      <div className="dp-table">
        <div className="in-group">
          <GroupHeading title="In projects" count={4} column="memory" />
          {SERVERS.map((v, i) => (
            <div key={v.name} className="dp-arrive" data-show={rows > i || undefined}>
              <Row n={i + 1} tool={v.tool} title={v.name} ports={[v.port]} value={v.mem} caption={{ text: v.caption }} />
            </div>
          ))}
        </div>
      </div>
    </>
  )
}
