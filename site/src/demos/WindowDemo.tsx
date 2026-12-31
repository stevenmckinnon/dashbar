import { ChartColumn, Cpu, LayoutGrid, Package, PanelLeft, Pause, Pin, RotateCw, Search, Server, Settings, Sparkles } from 'lucide-react'
import type { CSSProperties, ReactNode } from 'react'
import { Count, Stage, type Act } from '../stageshow/kit'
import { ActionPill, BrandMark, Chevron, Glyph, Readout, Trace, TrafficLights, type Tool } from './Instrument'
import './window-demo.css'

// The Dashbar window in its Instrument design: the sidebar (pages, then the running workspaces), the toolbar and the
// page. It opens on Overview, the workspaces by state with the tightest plan limits under them. The pointer reaches
// storefront-web and its row shows its details; a click opens its page: the figures roll, their traces draw and its
// subagents arrive. The pointer rests on the dev server, whose row shows its details and Stop, then leaves; that last
// frame is also the poster.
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
  /** How many subagent lines have arrived */
  subs: number
  /** The pointer is on the dev server's row */
  server: boolean
}

const initial: S = { page: 0, tick: 0, lit: false, drawn: false, subs: 0, server: false }
const POSTER: S = { page: 1, tick: 1, lit: false, drawn: true, subs: 4, server: false }
const REST = { wide: { x: 1000, y: 690 }, compact: { x: 380, y: 715 } }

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
  await a.wait(600)
  await a.move('server')
  await a.set({ server: true })
  await a.wait(1500)
  await a.set({ server: false })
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
      {/* No counts: each page's own sentence says them */}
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

const N = 40   // samples: two minutes at the 3 s refresh, as Demo.swift fills them
const CPU_TRACE = Array.from({ length: N }, (_, i) => 0.12 * (i === N - 1 ? 1 : 0.75 + 0.35 * Math.sin(i / 3) + (i % 9 === 4 ? 0.9 : 0)))
const MEMORY = Array.from({ length: N }, (_, i) => 1.11 * (0.9 + (0.1 * i) / N))
const ENERGY = Array.from({ length: N }, (_, i) => 3.1 * (i === N - 1 ? 1 : 0.8 + 0.3 * Math.sin(i / 3 + 0.5)))

/** `Sparkbars.lineDomain`: the samples' range, widened to at least ±10% of their average. */
function lineDomain(v: number[]): [number, number] {
  const mean = v.reduce((a, b) => a + b, 0) / v.length
  return [Math.min(Math.min(...v), mean * 0.9), Math.max(Math.max(...v), mean * 1.1)]
}

/** The running subagents; the finished one is folded under them ("1 done"). */
const SUBAGENTS = [
  { title: 'Write webhook signature tests', time: '3m' },
  { title: 'Find every place prices are rounded', time: '2m' },
  { title: 'Review the checkout diff', time: '1m' },
]

/** CPU, memory and energy (`WorkspaceUsing`): the figure rolls up from nothing and its trace draws in. */
const USING: { label: string; to: number; format: (n: number) => string; values: number[]; range: [number, number] }[] = [
  { label: 'CPU', to: 12, format: (n) => `${Math.round(n)}%`, values: CPU_TRACE, range: [0, Math.max(...CPU_TRACE)] },
  { label: 'Memory', to: 111, format: (n) => `${(n / 100).toFixed(1)}\u2009GB`, values: MEMORY, range: lineDomain(MEMORY) },
  { label: 'Energy', to: 31, format: (n) => `${(n / 10).toFixed(1)}\u2009W`, values: ENERGY, range: lineDomain(ENERGY) },
]

function Workspace({ s, clock, compact }: { s: S; clock: string; compact: boolean }) {
  // A third of the page less its two 24 gaps, and the end dot's radius
  const trace = ((compact ? 432 : 892) - 48) / 3 - 2.5
  return (
    <>
      <div className="wd-readout">
        <Readout
          line1="Claude is working." line2="Three subagents running, one done."
          figure={{ value: clock, caption: 'since 14:44', tone: 'working' }}
        />
      </div>
      <div className="wd-page">
        <div className="wd-actions">
          {['VS Code', 'Ghostty', 'Finder', 'Copy path'].map((t) => <ActionPill key={t} title={t} />)}
        </div>
        <div className="wd-groups wd-ws">
          <div>
            <div className="wd-h" data-tone="working">Working</div>
            <div className="wd-orow"><div className="wd-o-words"><b className="wd-session">Add Stripe checkout and webhooks</b></div></div>
            {SUBAGENTS.map((a, i) => (
              <div key={a.title} className="wd-sub wd-arrive" data-show={s.subs > i || undefined}>
                <i /><span>{a.title}</span><small>{a.time}</small>
              </div>
            ))}
            <div className="wd-sub wd-fold wd-arrive" data-show={s.subs > SUBAGENTS.length || undefined}>1 done<Chevron /></div>
          </div>
          <div>
            <div className="wd-h">Dev server</div>
            <div className="wd-orow" data-lit={s.server || undefined} data-target="server">
              <div className="wd-o-words"><b>node next dev</b><span className="wd-link">:3000</span></div>
              <span className="wd-o-detail">Started by Claude · 412 MB · pid 9101</span>
              <span className="wd-o-detail wd-o-act">Stop process…</span>
              <span className="wd-o-for">up 52m</span>
            </div>
          </div>
          <div>
            <div className="wd-h">Using now</div>
            <div className="wd-using">
              {USING.map((u) => (
                <div key={u.label}>
                  <small>{u.label}</small>
                  <b><Count value={s.drawn ? u.to : 0} format={u.format} /></b>
                  <Trace values={u.values} width={trace} height={20} range={u.range} endDot drawn={s.drawn} />
                </div>
              ))}
            </div>
            <div className="wd-fold">9 processes<Chevron /></div>
          </div>
          <div>
            <div className="wd-h">Clean-up</div>
            <div className="wd-orow">
              <div className="wd-o-words"><b>node_modules and .next</b><span>in use</span></div>
              <span className="wd-o-for">2.1 GB</span>
            </div>
          </div>
        </div>
      </div>
    </>
  )
}
