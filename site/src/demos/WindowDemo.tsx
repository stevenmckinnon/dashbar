import { Braces, ChartColumn, CircleStop, Copy, Cpu, Folder, Globe, LayoutGrid, Package, PanelLeft, Pause, Pin, RotateCw, Search, Server, Settings, Sparkles, SquareTerminal } from 'lucide-react'
import type { ReactNode } from 'react'
import { Count, Stage, type Act } from '../stageshow/kit'
import {
  ActionPill, BrandMark, Chevron, Glyph, GroupHeading, Hairline, LevelLine, Readout, Row, RunwayBlock, Trace, TraceBand, TrafficLights,
  tightUnit, type RunwaySpec, type Tool,
} from './Instrument'
import './window-demo.css'

// The Dashbar window in its Instrument design: the sidebar (pages, then the running workspaces), the toolbar and the
// page. It opens on Overview, one wide table of workspaces by state, with the plan limits and today's figures under it.
// A click on storefront-web opens its page: the CPU trace draws in, the figures roll, its subagents and then the
// processes behind the numbers arrive. That last frame is also the poster.
//
// Every word is copied from the app's own demo data (`--snapshot --demo --app`, DASHBAR_APP_PAGE=overview and
// storefront-web, at 1160 × 760). Sizes are the app's points: the window is 1160 wide, as the stage.

type S = {
  /** 0 Overview, 1 storefront-web */
  page: number
  /** Seconds past 4:11 on the working agent's clock */
  tick: number
  /** The workspace page's trace and figures */
  drawn: boolean
  /** How many subagent lines, then process rows, have arrived */
  subs: number
  procs: number
}

const initial: S = { page: 0, tick: 0, drawn: false, subs: 0, procs: 0 }
const POSTER: S = { page: 1, tick: 1, drawn: true, subs: 4, procs: 6 }
const REST = { wide: { x: 1000, y: 690 }, compact: { x: 380, y: 420 } }

async function script(a: Act<S>) {
  await a.wait(1000)
  await a.set({ tick: 1 })
  await a.wait(500)
  await a.move('ws-row')
  await a.wait(200)
  await a.click()
  await a.set({ page: 1 })
  await a.wait(350)
  await a.set({ drawn: true })
  await a.wait(1000)
  await a.stagger([1, 2, 3, 4], (n) => a.set({ subs: n }), 140)
  await a.wait(250)
  await a.stagger([1, 2, 3, 4, 5, 6], (n) => a.set({ procs: n }), 90)
  await a.move('rest')
}

export function WindowDemo({ dark = false }: { dark?: boolean }) {
  return (
    <Stage
      width={1160}   // the page's widest content width, so the demo fills it and lines up with both edges
      height={760}
      compact={{ below: 560, width: 480, height: 760 }}
      initial={initial}
      poster={POSTER}
      script={script}
      play="once"
      cursor={{ at: REST, style: 'real' }}
      theme={dark ? 'dark' : 'light'}
      greys="cool"
      className="wd"
    >
      {(s, _rect, layout) => {
        const compact = layout === 'compact'
        const clock = `4:${String(11 + s.tick).padStart(2, '0')}`
        return (
          <>
            <div className="wd-window in in-surface" data-layout={layout}>
              {!compact && <Sidebar page={s.page} clock={clock} />}
              <div className="wd-main">
                <Toolbar page={s.page} compact={compact} />
                <div className="wd-body">
                  <div className="wd-pane" data-on={s.page === 0 || undefined}><Overview clock={clock} compact={compact} /></div>
                  <div className="wd-pane" data-on={s.page === 1 || undefined}><Workspace s={s} clock={clock} compact={compact} /></div>
                </div>
              </div>
            </div>
            <span data-target="rest" style={{ position: 'absolute', left: REST[layout].x, top: REST[layout].y }} />
          </>
        )
      }}
    </Stage>
  )
}

/* ---------- Sidebar ---------- */

const PAGES: { name: string; icon: ReactNode; count?: string }[] = [
  { name: 'Overview', icon: <LayoutGrid strokeWidth={1.6} />, count: '4' },
  { name: 'Usage', icon: <Sparkles strokeWidth={1.6} />, count: '162M' },
  { name: 'Servers', icon: <Server strokeWidth={1.6} />, count: '4' },
  { name: 'System', icon: <Cpu strokeWidth={1.6} />, count: 'CPU 34%' },
  { name: 'Clean-up', icon: <Package strokeWidth={1.6} />, count: '7.0 GB' },
  { name: 'History', icon: <ChartColumn strokeWidth={1.6} /> },
]

const SIDE_WORKSPACES: { name: string; tool: Tool; port?: string }[] = [
  { name: 'storefront-web', tool: 'claude' },
  { name: 'billing-api', tool: 'claude', port: ':4000' },
  { name: 'docs-site', tool: 'claude', port: ':5173' },
  { name: 'notes-ios', tool: 'claude' },
  { name: 'ml-notebooks', tool: 'server', port: ':8888' },
]

function Sidebar({ page, clock }: { page: number; clock: string }) {
  return (
    <aside className="in-side">
      <div className="in-side-top"><TrafficLights /></div>
      <div className="in-side-filter"><Search strokeWidth={1.8} /><span>Filter</span><kbd>⌘K</kbd></div>
      <div className="in-side-list">
        {PAGES.map((p, i) => (
          <div key={p.name} className="in-side-row" data-on={(page === 0 && i === 0) || undefined}>
            <span className="in-side-icon">{p.icon}</span>
            <span className="in-side-name">{p.name}</span>
            {p.count && <span className="in-side-count">{p.count}</span>}
          </div>
        ))}
        <div className="in-side-head">Workspaces<span>5</span></div>
        {SIDE_WORKSPACES.map((w, i) => (
          <div key={w.name} className="in-side-row" data-on={(page === 1 && i === 0) || undefined}>
            <span className="in-side-icon"><Glyph tool={w.tool} /></span>
            <span className="in-side-name">{w.name}</span>
            {i === 0
              ? <><span className="in-side-count">{clock}</span><i className="in-side-dot" /></>
              : w.port && <span className="in-side-count" data-mono>{w.port}</span>}
          </div>
        ))}
      </div>
      <div className="in-side-foot">
        <BrandMark />
        <b>Dashbar</b>
        <span className="in-side-count">0.14.0</span>
        <span className="in-iconbtn" data-lucide><Settings strokeWidth={1.6} /></span>
      </div>
    </aside>
  )
}

/* ---------- Toolbar ---------- */

function Toolbar({ page, compact }: { page: number; compact: boolean }) {
  return (
    <div className="in-toolbar">
      {/* With the sidebar hidden, the traffic lights sit over the toolbar and the button starts past them */}
      {compact && <span className="wd-toolbar-lights"><TrafficLights /></span>}
      <span className="in-iconbtn" data-lucide><PanelLeft strokeWidth={1.5} /></span>
      <div className="wd-titles">
        <div className="in-toolbar-title" data-on={page === 0 || undefined}><b>Overview</b></div>
        <div className="in-toolbar-title" data-on={page === 1 || undefined}>
          <b>storefront-web</b>
          <small>/Users/demo/Development/storefront-web · checkout-flow</small>
        </div>
      </div>
      <span className="in-counts"><span data-tone="working">1 working</span></span>
      <span className="in-iconbar">
        <span className="in-iconbtn" data-lucide><Pause fill="currentColor" strokeWidth={0} style={{ width: 18, height: 18 }} /></span>
        <span className="in-iconbtn" data-lucide><RotateCw strokeWidth={1.9} /></span>
        <span className="in-iconbtn" data-lucide><Pin strokeWidth={1.7} /></span>
      </span>
    </div>
  )
}

/* ---------- Overview ---------- */

/** A figure with its unit after a thin space, as the window's columns draw them; a percent sign sits tight ("34%"). */
function Fig({ v, u }: { v: string; u?: string }) {
  return <span className="wd-fig">{v}{u && <small>{tightUnit(u) ? '' : ' '}{u}</small>}</span>
}
const DASH = <span className="wd-dash">—</span>

type OverviewRow = {
  n: number; tool: Tool; name: string; inline?: string; agent: string; agentNote?: string; for: string
  context?: number; server?: number; cpu: string; mem: string; energy: string
}

const IDLE: OverviewRow[] = [
  { n: 2, tool: 'claude', name: 'billing-api', inline: 'Fix flaky invoice export test', agent: 'Claude · Opus', for: '38m', context: 12, server: 4000, cpu: '0.3', mem: '512', energy: '0.20' },
  { n: 3, tool: 'claude', name: 'docs-site', inline: 'Write docs for the plugin API', agent: 'Claude · Sonnet', for: '1h 35m', context: 6, server: 5173, cpu: '2', mem: '610', energy: '0.60' },
  { n: 4, tool: 'claude', name: 'notes-ios', inline: 'Migrate settings screen to SwiftUI', agent: 'Claude · Opus', for: '2h 50m', context: 20, cpu: '0.1', mem: '296', energy: '0.05' },
  { n: 5, tool: 'server', name: 'ml-notebooks', inline: 'python jupyter-lab', agent: 'no agent', for: '—', cpu: '0.2', mem: '262', energy: '0.04' },
]

/** The columns after the Workspace column (`WindowColumns`): Agent 84, For 64, Context 64, Subagents 72, Server 64,
 *  CPU 52, Memory 72, Energy 60, each 8 after the one before. */
function Columns({ agent, forTime, context, subagents, server, cpu, memory, energy }: Record<'agent' | 'forTime' | 'context' | 'subagents' | 'server' | 'cpu' | 'memory' | 'energy', ReactNode>) {
  return (
    <>
      <span className="wd-c wd-c-agent">{agent}</span>
      <span className="wd-c wd-c-for">{forTime}</span>
      <span className="wd-c wd-c-ctx">{context}</span>
      <span className="wd-c wd-c-sub">{subagents}</span>
      <span className="wd-c wd-c-srv">{server}</span>
      <span className="wd-c wd-c-cpu">{cpu}</span>
      <span className="wd-c wd-c-mem">{memory}</span>
      <span className="wd-c wd-c-nrg">{energy}</span>
    </>
  )
}

function Overview({ clock, compact }: { clock: string; compact: boolean }) {
  return (
    <>
      <div className="wd-readout">
        <Readout
          line1="One agent working." line2="Nothing needs you."
          figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }}
          cells={[
            { label: 'Subagents', value: '3', unit: 'running' },
            { label: 'Idle agents', value: '3' },
            { label: 'Servers', value: '4' },
            { label: 'Claude 5-hour', value: '55', unit: '%' },
          ]}
        />
      </div>
      <div className="wd-page">
        <div className="in-colhead wd-orow-cols">
          <span className="wd-c-n">#</span>
          <span className="wd-c-ws">5 workspaces · 4 sessions</span>
          <Columns agent="Agent" forTime="For" context="Context" subagents="Subagents" server="Server" cpu="CPU" memory="Memory" energy="Energy" />
        </div>
        <div className="in-group">
          <GroupHeading title="Working" count={1} tone="working" />
          <div className="wd-orow" data-target="ws-row">
            <span className="in-row-n">01</span>
            <span className="in-row-glyph"><Glyph tool="claude" /></span>
            <div className="wd-c-ws">
              <div className="in-row-line"><span className="in-row-title">storefront-web</span><Chevron /></div>
              <div className="in-row-caption"><span>Add Stripe checkout and webhooks</span><span className="in-plus">+3 subagents</span></div>
            </div>
            <Columns
              agent={<><b>Claude · Sonnet</b><small>Terminal</small></>}
              forTime={<span className="wd-fig">{clock}</span>}
              context={<><Fig v="34" u="%" /><LevelLine fraction={0.34} width={40} /></>}
              subagents={<><span className="wd-fig"><em>3</em><small> running</small></span><small>+1 done</small></>}
              server={<span className="in-port">:3000</span>}
              cpu={<Fig v="12" u="%" />} memory={<Fig v="1.1" u="GB" />} energy={<Fig v="3.1" u="W" />}
            />
          </div>
        </div>
        <div className="in-group">
          <GroupHeading title="Idle" count={3} rule />
          {IDLE.map((r) => (
            <div key={r.name} className="wd-orow" data-compact>
              <span className="in-row-n">{String(r.n).padStart(2, '0')}</span>
              <span className="in-row-glyph"><Glyph tool={r.tool} /></span>
              <div className="wd-c-ws">
                <div className="in-row-line"><span className="in-row-title">{r.name}</span><span className="in-row-inline">{r.inline}</span><Chevron /></div>
              </div>
              <Columns
                agent={<b data-none={r.tool === 'server' || undefined}>{r.agent}</b>}
                forTime={r.for === '—' ? DASH : <span className="wd-fig" data-quiet>{r.for}</span>}
                context={r.context !== undefined ? <Fig v={String(r.context)} u="%" /> : DASH}
                subagents={DASH}
                server={r.server ? <span className="in-port">:{r.server}</span> : DASH}
                cpu={<Fig v={r.cpu} u="%" />} memory={<Fig v={r.mem} u="MB" />} energy={<Fig v={r.energy} u="W" />}
              />
            </div>
          ))}
        </div>
        <div className="wd-also">Also running: Codex</div>
        <LowerBand compact={compact} />
      </div>
    </>
  )
}

/* Overview's plan limits (every window, two columns) and Today */

const CLAUDE_5H: RunwaySpec = {
  points: [[0, 0.01], [0.12, 0.16], [0.28, 0.22], [0.39, 0.43], [0.5, 0.54], [0.562, 0.55]],
  now: 0.562, forecast: 0.98,
}
const CLAUDE_WEEKLY: RunwaySpec = {
  points: [[0, 0], [0.04, 0], [0.089, 0.08], [0.187, 0.08], [0.23, 0.14], [0.273, 0.17], [0.328, 0.17], [0.371, 0.26], [0.403, 0.32], [0.485, 0.32], [0.501, 0.38]],
  now: 0.501, forecast: 0.76, dayTicks: [0.129, 0.271, 0.414, 0.557, 0.701, 0.844, 0.987],
}
const CODEX_5H: RunwaySpec = {
  points: [[0, 0.02], [0.1, 0.08], [0.2, 0.14], [0.28, 0.19], [0.322, 0.21]],
  now: 0.322, forecast: 0.66,
}
const CODEX_WEEKLY: RunwaySpec = {
  points: [[0, 0], [0.099, 0], [0.117, 0.14], [0.242, 0.14], [0.266, 0.31], [0.415, 0.34]],
  now: 0.415, forecast: 0.82, dayTicks: [0, 1, 2, 3, 4, 5, 6].map((k) => 0.042 + k / 7),
}

const TODAY: [string, ReactNode][] = [
  ['Tokens', <><Fig v="162" u="M" /><small>{'  '}6 sessions</small></>],
  ['At API prices', <span className="wd-fig">≈ $59</span>],
  ["Subagents' share", <Fig v="25" u="%" />],
  ['Servers ›', <><span className="wd-fig">4</span><small>{'  '}980 MB</small></>],
  ['Rebuildable ›', <><Fig v="7.0" u="GB" /><small>{'  '}Xcode 2.3 GB</small></>],
]

function LowerBand({ compact }: { compact: boolean }) {
  // Two columns of runways (636 − 24) / 2 = 306 wide beside Today's 232; one column of 432 in the compact stage
  const w = compact ? 432 : 306
  // The app's verdict drops its middle words when the row can't hold them whole (`RunwayVerdict`'s ViewThatFits):
  // a 306-wide column keeps only "On course", the compact stage's 432 has room for "· about 98% used at reset".
  const rest = (words: string) => (compact ? words : '')
  return (
    <div className="wd-lower">
      <div className="wd-limits">
        <div className="wd-band-h"><b>Plan limits</b><span>Usage ›</span></div>
        <div className="wd-runways">
          <RunwayBlock tool="claude" name="Claude" window="5-hour" used={55} spec={CLAUDE_5H} width={w}
            verdict={{ lead: 'On course', rest: rest(' · about 98% used at reset'), reset: 'resets in 2h 11m' }} />
          <RunwayBlock tool="claude" name="Claude" window="Weekly" used={38} spec={CLAUDE_WEEKLY} width={w}
            verdict={{ lead: 'On course', rest: rest(' · about 76% used at reset'), reset: 'resets Mon 02:48' }} />
          <RunwayBlock tool="codex" name="Codex" window="5-hour" used={21} spec={CODEX_5H} width={w}
            verdict={{ lead: 'On course', rest: rest(' · about 66% used at reset'), reset: 'resets in 3h 23m' }} />
          <RunwayBlock tool="codex" name="Codex" window="Weekly" used={34} spec={CODEX_WEEKLY} width={w}
            verdict={{ lead: 'On course', rest: rest(' · about 82% used at reset'), reset: 'resets Mon 17:12' }} />
        </div>
      </div>
      <div className="wd-today">
        <div className="wd-band-h"><b>Today</b><span>History ›</span></div>
        {TODAY.map(([label, value]) => <div key={label} className="wd-today-line"><span>{label}</span><span>{value}</span></div>)}
      </div>
    </div>
  )
}

/* ---------- storefront-web's page ---------- */

const N = 40   // samples: two minutes at the 3 s refresh, as Demo.swift fills them
const CPU_TRACE = Array.from({ length: N }, (_, i) => 0.12 * (i === N - 1 ? 1 : 0.75 + 0.35 * Math.sin(i / 3) + (i % 9 === 4 ? 0.9 : 0)))
const MEMORY = Array.from({ length: N }, (_, i) => 1.11 * (0.9 + (0.1 * i) / N))
const ENERGY = Array.from({ length: N }, (_, i) => 3.1 * (i === N - 1 ? 1 : 0.8 + 0.3 * Math.sin(i / 3 + 0.5)))

/** `Sparkbars.lineDomain`: the samples' range, widened to at least ±10% of their average. */
function lineDomain(v: number[]): [number, number] {
  const mean = v.reduce((a, b) => a + b, 0) / v.length
  return [Math.min(Math.min(...v), mean * 0.9), Math.max(Math.max(...v), mean * 1.1)]
}

const SUBAGENTS = [
  { title: 'Write webhook signature tests', detail: 'general-purpose · Opus 5.5', tokens: '1.8M', time: '3m' },
  { title: 'Find every place prices are rounded', detail: 'Explore · Sonnet 5.5', tokens: '620K', time: '2m' },
  { title: 'Review the checkout diff', detail: 'code-reviewer · Opus 5.5 · background', tokens: '410K', time: '1m' },
  { title: "Look up Stripe's retry rules", detail: 'general-purpose · Sonnet 5.5', tokens: '280K', done: true },
]

const PROCESSES = [
  { name: 'node', count: 3, cpu: 7, mem: '498 MB' },
  { name: 'claude', cpu: 3, mem: '344 MB' },
  { name: 'esbuild', cpu: 1, mem: '86 MB' },
  { name: 'next-server', cpu: 0.4, mem: '182 MB' },
  { name: 'git', cpu: 0.2, mem: '17 MB' },
  { name: 'zsh', count: 2, cpu: 0, mem: '9 MB' },
]

function Workspace({ s, clock, compact }: { s: S; clock: string; compact: boolean }) {
  const w = compact ? 432 : 892
  return (
    <>
      <div className="wd-readout">
        <Readout
          line1="Claude is working." line2="Three subagents running, one done."
          figure={{ value: clock, caption: 'working · since 14:44', tone: 'working' }}
          cells={[
            { label: 'Uptime', value: <>52m<span className="in-cell-note">since 13:56</span></> },
            { label: 'CPU', value: <><Count value={s.drawn ? 12 : 0} format={(n) => String(Math.round(n))} /><span className="in-cell-unit" data-tight>%</span><span className="in-cell-note">peak 24%</span></> },
            { label: 'Memory', value: <><Count value={s.drawn ? 111 : 0} format={(n) => (n / 100).toFixed(1)} /><span className="in-cell-unit">GB</span><span className="in-cell-note">9 processes</span></> },
            { label: 'Energy', value: <><Count value={s.drawn ? 31 : 0} format={(n) => (n / 10).toFixed(1)} /><span className="in-cell-unit">W</span><span className="in-cell-note">moderate · avg 2.5 W</span></> },
          ]}
        >
          <TraceBand values={CPU_TRACE} width={w} start="CPU, 2 min ago" drawn={s.drawn} />
        </Readout>
      </div>
      <div className="wd-page">
        <Hairline />
        <div className="wd-actions">
          <ActionPill icon={<Braces strokeWidth={1.8} />} title="VS Code" />
          <ActionPill icon={<SquareTerminal strokeWidth={1.6} />} title="Ghostty" />
          <ActionPill icon={<Folder strokeWidth={1.6} />} title="Finder" />
          <ActionPill icon={<Globe strokeWidth={1.6} />} title="localhost:3000" link className="wd-wide-only" />
          <ActionPill icon={<Copy strokeWidth={1.6} />} title="Copy path" className="wd-wide-only" />
          <ActionPill icon={<CircleStop strokeWidth={1.6} />} title="Stop server" className="wd-stop" />
        </div>
        <div className="in-colhead wd-srow">
          <span className="wd-s-n">#</span>
          <span className="wd-s-title">Session</span>
          <span className="wd-s-agent">Agent</span>
          <span className="wd-s-ctx">Context</span>
          <span className="wd-s-for">For</span>
        </div>
        <div className="in-group">
          <GroupHeading title="Working" count={1} tone="working" column="3 subagents running · 1 done" />
          <div className="wd-srow wd-session">
            <span className="in-row-n wd-s-num">01</span>
            <span className="in-row-glyph"><Glyph tool="claude" /></span>
            <div className="wd-s-title">
              <div className="in-row-line"><span className="in-row-title">Add Stripe checkout and webhooks</span></div>
              <div className="in-row-caption"><span>Terminal · runs :3000</span></div>
            </div>
            <span className="wd-s-agent"><b>Claude · Sonnet</b><small>main session</small></span>
            <span className="wd-s-ctx"><Fig v="34" u="%" /><LevelLine fraction={0.34} width={24} /></span>
            <span className="wd-s-for wd-fig">{clock}</span>
          </div>
          {SUBAGENTS.map((a, i) => (
            <div key={a.title} className="wd-srow wd-sub wd-arrive" data-show={s.subs > i || undefined} data-done={a.done || undefined}>
              <span className="wd-s-n" />
              <span className="wd-s-title"><i />{a.title}</span>
              <span className="wd-s-detail">{a.detail}<small> · {a.tokens} tokens</small></span>
              <span className="wd-s-for">{a.done ? 'done' : a.time}</span>
            </div>
          ))}
        </div>
        <div className="wd-ws-lower">
          <div className="wd-ws-left">
            <div className="in-group">
              <GroupHeading title="Dev server" count={1} column="memory" />
              <Row tool="claude" title="node next dev" ports={[3000]} chevron={false} value="412 MB"
                caption={{ text: 'Started by Claude · up 52m', tail: '· pid 9101' }} />
            </div>
            <div className="in-group">
              <GroupHeading title="Recent" column="last 2m" rule />
              <div className="wd-recent"><span>Memory</span><Trace values={MEMORY} width={64} height={12} range={lineDomain(MEMORY)} endDot /><b>1.1 GB</b></div>
              <Hairline />
              <div className="wd-recent"><span>Energy</span><Trace values={ENERGY} width={64} height={12} range={lineDomain(ENERGY)} endDot /><b>3.1 W · moderate</b></div>
            </div>
            <div className="in-group">
              <GroupHeading title="Clean-up" count={2} column="2.1 GB" rule />
              {[['node_modules', '1.5 GB'], ['.next', '610 MB']].map(([kind, size]) => (
                <div key={kind} className="in-row" data-compact>
                  <div className="in-row-main">
                    <span className="in-row-n" />
                    <span className="in-row-glyph wd-folder"><Folder strokeWidth={1.5} /></span>
                    <div className="in-row-body"><div className="in-row-top">
                      <div className="in-row-line"><span className="in-row-title">{kind}</span><span className="in-row-inline">· In use</span></div>
                      <span className="in-row-value">{size}</span>
                    </div></div>
                  </div>
                </div>
              ))}
              <div className="wd-cleanup-note">
                <span>Moves to the Trash. Reinstall packages or rebuild to get them back.</span>
                <span className="in-pill" data-style="text">Clean up storefront-web…</span>
              </div>
            </div>
          </div>
          <div className="wd-ws-right">
            <GroupHeading title="Processes" count={9} />
            <div className="wd-proc-head"><span /><span>CPU</span><span>Memory</span></div>
            {PROCESSES.map((p, i) => (
              <div key={p.name} className="wd-proc wd-arrive" data-show={s.procs > i || undefined}>
                <span><b>{p.name}</b>{p.count && <small>×{p.count}</small>}</span>
                <LevelLine fraction={p.cpu / 7} width={48} thin />
                <span>{p.cpu}%</span>
                <span>{p.mem}</span>
              </div>
            ))}
          </div>
        </div>
        <p className="wd-foot-note">Counts its agents, its dev servers, everything they started (MCP servers too) and anything else running inside this folder.</p>
      </div>
    </>
  )
}
