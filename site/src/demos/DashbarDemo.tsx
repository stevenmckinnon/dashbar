import { Pause, RotateCw, SquareArrowOutUpRight } from 'lucide-react'
import { Bar, Stage, type Act } from '../stageshow/kit'
import { Glyph, LimitLine, PANEL_TABS, PanelFooter, PanelHeading, PanelRow, RangePicker, Readout, TabBar } from './Instrument'
import './dashbar-demo.css'

// Dashbar's panel in its Instrument design, hung from the menu bar. It opens on Overview (one agent working, the
// idle workspaces, the plan limits as bars), looks at Servers (two are barely used), then at Usage, where each limit's
// bar fills to what is used and on to where it is heading, and the story ends. That last frame is also the poster.
//
// Every word is copied from the app's own demo data (`--snapshot --demo` with DASHBAR_DEMO_STATUSLINE=1, so no plan name
// or Experimental note: the site recommends the status line). The sizes are the app's points; the panel is 420 wide, as
// in the app.

type S = {
  /** 0 Overview, 1 Usage, 2 Servers (the tab bar's order) */
  tab: number
  /** Seconds past 4:10 on Overview's running clock */
  tick: number
  /** How many server rows have arrived */
  rows: number
  /** Usage: the bars fill */
  drawn: boolean
}

const initial: S = { tab: 0, tick: 0, rows: 0, drawn: false }
const POSTER: S = { tab: 1, tick: 0, rows: 4, drawn: true }

const REST = { wide: { x: 458, y: 590 }, compact: { x: 420, y: 590 } }
const TARGETS = PANEL_TABS.map((_, i) => `tab-${i}`)
/** The panel's height on each tab, as the app fits it: Overview 572, Usage 512, Servers 348. */
const HEIGHT = [572, 512, 348]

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

  // Usage: each limit's bar fills
  await a.move('tab-1')
  await a.wait(150)
  await a.click()
  await a.set({ tab: 1 })
  await a.wait(450)
  await a.set({ drawn: true })
  await a.wait(900)
  await a.move('rest')
}

export function DashbarDemo({ dark = false }: { dark?: boolean }) {
  return (
    <Stage
      width={480}
      height={628}
      compact={{ below: 420, width: 436, height: 628 }}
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
            <Header counts={s.tab !== 0} />
            <TabBar tabs={PANEL_TABS} on={s.tab} targets={TARGETS} />
            <div className="dp-body">
              <div className="dp-pane" data-on={s.tab === 0 || undefined}><Overview tick={s.tick} /></div>
              <div className="dp-pane" data-on={s.tab === 1 || undefined}><Usage drawn={s.drawn} /></div>
              <div className="dp-pane" data-on={s.tab === 2 || undefined}><ServersTab rows={s.rows} /></div>
            </div>
            <PanelFooter />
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

/** "Dashbar", the counts in words (not on Overview, which says them itself), then pause, refresh and open window (40 tall). */
function Header({ counts }: { counts: boolean }) {
  return (
    <div className="in-header">
      <span className="in-brand">Dashbar</span>
      <span className="in-counts">{counts && <span data-tone="working">1 working</span>}</span>
      <span className="in-iconbar">
        <span className="in-iconbtn" data-lucide><Pause fill="currentColor" strokeWidth={0} style={{ width: 18, height: 18 }} /></span>
        <span className="in-iconbtn" data-lucide><RotateCw strokeWidth={1.9} /></span>
        <span className="in-iconbtn" data-lucide><SquareArrowOutUpRight strokeWidth={1.8} /></span>
      </span>
    </div>
  )
}

/* ---------- Overview ---------- */

const CLAUDE_5H = { tool: 'claude' as const, name: 'Claude', window: '5-hour', used: 55, forecast: 98, words: '2h 11m' }
const CLAUDE_WEEKLY = { tool: 'claude' as const, name: 'Claude', window: 'Weekly', used: 38, forecast: 76, words: 'Mon 02:26' }
const CODEX_5H = { tool: 'codex' as const, name: 'Codex', window: '5-hour', used: 21, forecast: 66, words: '3h 23m' }
const CODEX_WEEKLY = { tool: 'codex' as const, name: 'Codex', window: 'Weekly', used: 34, forecast: 82, words: 'Mon 16:50' }

function Overview({ tick }: { tick: number }) {
  const clock = `4:${String(10 + tick).padStart(2, '0')}`
  return (
    <>
      <Readout line1="One agent working." line2="Nothing needs you." figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }} />
      <div className="in-body">
        <div>
          <PanelHeading title="Working" tone="working" />
          <PanelRow glyph={<Glyph tool="claude" />} title="storefront-web" ports={[3000]} value={clock} strong
            caption={{ text: 'Add Stripe checkout and webhooks', tail: '· 3 subagents' }} />
        </div>
        <div>
          <PanelHeading title="Idle" />
          <PanelRow glyph={<Glyph tool="claude" />} title="billing-api" ports={[4000]} value="38m" />
          <PanelRow glyph={<Glyph tool="claude" />} title="docs-site" ports={[5173]} value="1h 35m" />
          <PanelRow glyph={<Glyph tool="claude" />} title="notes-ios" value="2h 50m" />
          <PanelRow glyph={<Glyph tool="server" />} title="ml-notebooks" ports={[8888]} />
        </div>
        <div>
          <PanelHeading title="Plan limits">Usage ›</PanelHeading>
          <LimitLine {...CLAUDE_5H} />
          <LimitLine {...CODEX_WEEKLY} />
        </div>
      </div>
    </>
  )
}

/* ---------- Usage: every plan limit, then each tool's tokens ---------- */

function Usage({ drawn }: { drawn: boolean }) {
  return (
    <>
      <Readout line1="Every limit is on course." line2="Claude did 94% of today's work." figure={{ value: '162', unit: 'M', caption: 'tokens today' }} />
      <div className="in-body">
        <div>
          <PanelHeading title="Plan limits" />
          {[CLAUDE_5H, CLAUDE_WEEKLY, CODEX_5H, CODEX_WEEKLY].map((l) => <LimitLine key={l.name + l.window} {...l} drawn={drawn} />)}
        </div>
        <div>
          <PanelHeading title="Tokens"><RangePicker on={0} /></PanelHeading>
          <PanelRow glyph={<Glyph tool="claude" />} title="Claude Code" value="153M" strong />
          <PanelRow glyph={<Glyph tool="codex" />} title="Codex" value="9.5M" strong />
          <div className="in-more">History ›</div>
        </div>
      </div>
    </>
  )
}

/* ---------- Servers: the most memory first ---------- */

const SERVERS = [
  { port: 3000, name: 'storefront-web', tool: 'claude' as const, mem: '412 MB' },
  { port: 8888, name: 'ml-notebooks', tool: 'server' as const, quiet: 'barely used', mem: '238 MB' },
  { port: 4000, name: 'billing-api', tool: 'server' as const, quiet: 'barely used', mem: '186 MB' },
  { port: 5173, name: 'docs-site', tool: 'claude' as const, mem: '144 MB' },
]

function ServersTab({ rows }: { rows: number }) {
  return (
    <>
      <Readout line1="Four servers running." line2="Two are barely used." figure={{ value: '980', unit: 'MB', caption: 'memory in all' }} />
      <div className="in-body">
        <div>
          {SERVERS.map((v, i) => (
            <div key={v.name} className="dp-arrive" data-show={rows > i || undefined}>
              <PanelRow glyph={<Glyph tool={v.tool} />} title={v.name} ports={[v.port]} quiet={v.quiet} value={v.mem} />
            </div>
          ))}
        </div>
      </div>
    </>
  )
}
