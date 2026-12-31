import { Braces, ChartColumn, CircleStop, Copy, Cpu, Folder, Globe, LayoutGrid, Package, PanelLeft, Pause, Pin, RotateCw, Search, Server, Settings, Sparkles, SquareTerminal } from 'lucide-react'
import type { CSSProperties, ReactNode } from 'react'
import { Count, Stage, type Act } from '../stageshow/kit'
import {
  ActionPill, BrandMark, Glyph, GroupHeading, Hairline, LevelLine, Readout, Row, Trace, TraceBand, TrafficLights,
  tightUnit, type Tool,
} from './Instrument'
import './window-demo.css'

// The Dashbar window in its Instrument design: the sidebar (pages, then the running workspaces), the toolbar and the
// page. It opens on Overview, the workspaces by state with the tightest plan limits under them. The pointer reaches
// storefront-web and its row shows its details; a click opens its page: the CPU trace draws in, the figures roll, its subagents and then the
// processes behind the numbers arrive. That last frame is also the poster.
//
// Every word is copied from the app's own demo data (`--snapshot --demo --app`, DASHBAR_APP_PAGE=overview and
// storefront-web, at 1160 × 760). Sizes are the app's points: the window is 1160 wide, as the stage.

type S = {
  /** 0 Overview, 1 storefront-web */
  page: number
  /** Seconds past 4:11 on the working agent's clock */
  tick: number
  /** The pointer is on storefront-web's row, which shows its details */
  lit: boolean
  /** The workspace page's trace and figures */
  drawn: boolean
  /** How many subagent lines, then process rows, have arrived */
  subs: number
  procs: number
}

const initial: S = { page: 0, tick: 0, lit: false, drawn: false, subs: 0, procs: 0 }
const POSTER: S = { page: 1, tick: 1, lit: false, drawn: true, subs: 4, procs: 6 }
const REST = { wide: { x: 1000, y: 690 }, compact: { x: 380, y: 420 } }

async function script(a: Act<S>) {
  await a.wait(1000)
  await a.set({ tick: 1 })
  await a.wait(500)
  await a.move('ws-row')
  await a.set({ lit: true })
  await a.wait(900)
  await a.click()
  await a.set({ page: 1, lit: false })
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
                  <div className="wd-pane" data-on={s.page === 0 || undefined}><Overview clock={clock} lit={s.lit} /></div>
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
      {/* Overview's own sentence says it, so its toolbar doesn't */}
      <span className="in-counts wd-counts" data-on={page === 1 || undefined}><span data-tone="working">1 working</span></span>
      <span className="in-iconbar">
        <span className="in-iconbtn" data-lucide><Pause fill="currentColor" strokeWidth={0} style={{ width: 18, height: 18 }} /></span>
        <span className="in-iconbtn" data-lucide><RotateCw strokeWidth={1.9} /></span>
        <span className="in-iconbtn" data-lucide><Pin strokeWidth={1.7} /></span>
      </span>
    </div>
  )
}

/* ---------- Overview ---------- */

/** An idle workspace on one line: its name, its session, its port and how long (`WindowOverviewRow`). */
const IDLE: { name: string; session: string; port?: number; for?: string }[] = [
  { name: 'billing-api', session: 'Fix flaky invoice export test', port: 4000, for: '38m' },
  { name: 'docs-site', session: 'Write docs for the plugin API', port: 5173, for: '1h 35m' },
  { name: 'notes-ios', session: 'Migrate settings screen to SwiftUI', for: '2h 50m' },
  { name: 'ml-notebooks', session: 'Server only', port: 8888 },
]

/** Each account's tightest limit (`LimitLine`): what is used, and where it is heading by the reset behind it. */
const LIMITS: { tool: Tool; name: string; window: string; used: number; forecast: number; resets: string }[] = [
  { tool: 'claude', name: 'Claude', window: '5-hour', used: 55, forecast: 98, resets: 'resets in 2h 11m' },
  { tool: 'codex', name: 'Codex', window: 'Weekly', used: 34, forecast: 82, resets: 'resets Mon 17:12' },
]

function Overview({ clock, lit }: { clock: string; lit: boolean }) {
  return (
    <>
      <div className="wd-readout">
        <Readout line1="One agent working." line2="Nothing needs you." figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }} />
      </div>
      <div className="wd-page wd-groups">
        <div>
          <div className="wd-h" data-tone="working">Working</div>
          <div className="wd-orow" data-two-line data-lit={lit || undefined} data-target="ws-row">
            <div className="wd-o-words"><b>storefront-web</b><span>Add Stripe checkout and webhooks · 3 subagents</span></div>
            <span className="wd-o-detail">Claude Sonnet · context 34% · CPU 12% · 1.1 GB</span>
            <span className="wd-o-port">:3000</span>
            <span className="wd-o-for">{clock}</span>
          </div>
        </div>
        <div>
          <div className="wd-h">Idle</div>
          {IDLE.map((r) => (
            <div key={r.name} className="wd-orow">
              <div className="wd-o-words"><b>{r.name}</b><span>{r.session}</span></div>
              <span className="wd-o-port">{r.port && `:${r.port}`}</span>
              <span className="wd-o-for">{r.for}</span>
            </div>
          ))}
          <div className="wd-also">Also running: Codex</div>
        </div>
        <div>
          <div className="wd-h">Plan limits<span>Usage ›</span></div>
          <div className="wd-limits">
            {LIMITS.map((l) => (
              <div key={l.name} className="wd-limit" style={{ '--wd-tool': `var(--in-${l.tool})` } as CSSProperties}>
                <span className="wd-l-name">{l.name}<small>{l.window}</small></span>
                <span className="wd-l-bar"><i style={{ width: `${l.forecast}%` }} /><b style={{ width: `${l.used}%` }} /></span>
                <span className="wd-l-used">{l.used}%</span>
                <span className="wd-l-resets">{l.resets}</span>
              </div>
            ))}
          </div>
        </div>
      </div>
    </>
  )
}

/* ---------- storefront-web's page ---------- */

/** A figure with its unit after a thin space, as the sessions table draws them; a percent sign sits tight ("34%"). */
function Fig({ v, u }: { v: string; u?: string }) {
  return <span className="wd-fig">{v}{u && <small>{tightUnit(u) ? '' : ' '}{u}</small>}</span>
}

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
