import type { ReactNode } from 'react'
import { Stage, type Act } from '../stageshow/kit'
import {
  CountdownBar, DetailLines, Glyph, LimitLine, PanelFooter, PanelHeading, PanelRow, PromptBlock, RangePicker, Readout,
  TickBox, Trace, type RunwaySpec,
} from './Instrument'
import './feature-demos.css'

// Six small demos for the "What it shows" list, each a cropped piece of the Instrument panel (420 wide, the app's
// point sizes) and one event: a permission prompt arrives under its row and is answered, a plan limit that runs out
// early opens into its forecast, a tool's tokens open and switch to 7 days, a server row opens to its command and
// process, Memory opens into what it is made of, and two cache folders are ticked and the move asks once. All play once;
// none runs over 5 s. Every word is copied from the app's own `--snapshot --demo` renders of that state.

type Props = { dark?: boolean }

/** The stage: the panel's 420 points and a 16-point gutter each side, so the panel lines up with the copy. */
const W = 452

type FrameProps<S> = {
  height: number
  /** The panel is as tall as what is in it, as the app fits it. Left out, it runs off the bottom of the stage (a crop of a longer tab). */
  fit?: boolean
  initial: S
  poster: S
  script: (a: Act<S>) => Promise<void>
  cursor?: { x: number; y: number }
  dark: boolean
  children: (s: S) => ReactNode
}

function Frame<S extends object>({ height, fit, initial, poster, script, cursor, dark, children }: FrameProps<S>) {
  return (
    <Stage width={W} height={height} initial={initial} poster={poster} script={script} play="once"
      cursor={cursor ? { at: cursor, style: 'real' } : undefined} theme={dark ? 'dark' : 'light'} greys="cool" className="fd">
      {(s) => (
        <div className="fd-panel in in-surface" style={fit ? undefined : { height }}>
          {children(s)}
        </div>
      )}
    </Stage>
  )
}

/* ---------- 1. Agents, and when they need you ---------- */

// Overview with one agent working. Then billing-api's Claude Code asks to run a command: it moves to Needs you, the
// readout counts down the time left to answer it here, and the command sits under the row with Allow once and Deny. The
// cursor answers Allow once and billing-api carries on working. The poster is the question.
type A = { phase: 'before' | 'ask' | 'after'; waited: number }

const STOREFRONT = { title: 'storefront-web', ports: [3000], caption: { text: 'Add Stripe checkout and webhooks', tail: '· 3 subagents' } }
const BILLING = { title: 'billing-api', ports: [4000], caption: { text: 'Fix flaky invoice export test' } }

function IdleRows({ billing }: { billing?: boolean }) {
  return (
    <div>
      <PanelHeading title="Idle" />
      {billing && <PanelRow glyph={<Glyph tool="claude" />} title="billing-api" ports={[4000]} value="38m" />}
      <PanelRow glyph={<Glyph tool="claude" />} title="docs-site" ports={[5173]} value="1h 35m" />
      <PanelRow glyph={<Glyph tool="claude" />} title="notes-ios" value="2h 50m" />
      <PanelRow glyph={<Glyph tool="server" />} title="ml-notebooks" ports={[8888]} />
    </div>
  )
}

async function agentsScript(a: Act<A>) {
  await a.wait(900)
  await a.set({ phase: 'ask', waited: 33 })
  await a.wait(1000)
  await a.set({ waited: 34 })
  await a.wait(1000)
  await a.set({ waited: 35 })
  await a.move('allow')
  await a.wait(200)
  await a.click()
  await a.set({ phase: 'after' })
  await a.wait(500)
  await a.move({ x: 404, y: 510 })
}

export function AgentsDemo({ dark = false }: Props) {
  return (
    <Frame height={538} initial={{ phase: 'before', waited: 33 } as A} poster={{ phase: 'ask', waited: 35 } as A}
      script={agentsScript} cursor={{ x: 404, y: 510 }} dark={dark}>
      {(s: A) => {
        const left = 60 - s.waited - 0.7
        const clock = `4:1${s.phase === 'before' ? 0 : s.phase === 'ask' ? 1 : 2}`
        return (
          <>
            {s.phase === 'ask' ? (
              <Readout line1="billing-api wants" line2="to run a command."
                figure={{ value: `0:${Math.floor(left)}`, dim: `.${Math.round((left % 1) * 10)}`, caption: 'left to answer here', tone: 'needs' }}>
                <CountdownBar waited={s.waited + 0.7} total={60} />
              </Readout>
            ) : s.phase === 'before' ? (
              <Readout line1="One agent working." line2="Nothing needs you." figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }} />
            ) : (
              <Readout line1="Two agents working." line2="Nothing needs you." figure={{ value: clock, lead: 'storefront-web', caption: ', the longest', tone: 'working' }} />
            )}
            <div className="in-body fd-swap" key={s.phase}>
              {s.phase === 'ask' && (
                <div>
                  <PanelHeading title="Needs you" tone="needs" />
                  <PanelRow glyph={<Glyph tool="claude" />} {...BILLING} value={`${s.waited}s`} strong
                    below={<div className="fd-unfold"><PromptBlock command="npm test -- --runInBand src/invoices/export.test.ts" reason="Run the invoice export tests" allowTarget="allow" /></div>} />
                </div>
              )}
              <div>
                <PanelHeading title="Working" tone="working" />
                {s.phase === 'after' && <PanelRow glyph={<Glyph tool="claude" />} {...BILLING} value="0:01" strong />}
                <PanelRow glyph={<Glyph tool="claude" />} {...STOREFRONT} value={clock} strong />
              </div>
              <IdleRows billing={s.phase === 'before'} />
              <div>
                <PanelHeading title="Plan limits">Usage ›</PanelHeading>
                <LimitLine {...CLAUDE_5H} />
                <LimitLine {...CODEX_WEEKLY} />
              </div>
            </div>
          </>
        )
      }}
    </Frame>
  )
}

/* ---------- 2. Plan limits, with pace ---------- */

// The Usage tab while Claude's 5-hour limit is on course to run out: each bar fills to what is used and on to where it is
// heading, Claude's 5-hour in amber. The cursor opens it: how it was used, where it stops, and when, in words. The poster
// is the end.
type L = { drawn: boolean; open: boolean; chart: boolean }

const CLAUDE_5H = { tool: 'claude' as const, name: 'Claude', window: '5-hour', used: 55, forecast: 98, words: '2h 11m' }
const CLAUDE_WEEKLY = { tool: 'claude' as const, name: 'Claude', window: 'Weekly', used: 38, forecast: 76, words: 'Mon 02:54' }
const CODEX_5H = { tool: 'codex' as const, name: 'Codex', window: '5-hour', used: 21, forecast: 66, words: '3h 23m' }
const CODEX_WEEKLY = { tool: 'codex' as const, name: 'Codex', window: 'Weekly', used: 34, forecast: 82, words: 'Mon 17:18' }

const EARLY: RunwaySpec = {
  points: [[0, 0.045], [0.064, 0.166], [0.126, 0.256], [0.25, 0.332], [0.312, 0.377], [0.405, 0.559], [0.466, 0.695], [0.528, 0.8], [0.56, 0.83], [0.6, 0.83]],
  now: 0.6, state: { kind: 'runsOutEarly', at: 0.723 },
}

async function limitsScript(a: Act<L>) {
  await a.wait(500)
  await a.set({ drawn: true })
  await a.wait(1100)
  await a.move('limit')
  await a.wait(150)
  await a.click()
  await a.set({ open: true })
  await a.wait(150)
  await a.set({ chart: true })
  await a.wait(500)
  await a.move({ x: 300, y: 500 })
}

export function LimitsDemo({ dark = false }: Props) {
  return (
    <Frame height={555} fit initial={{ drawn: false, open: false, chart: false } as L} poster={{ drawn: true, open: true, chart: true } as L}
      script={limitsScript} cursor={{ x: 300, y: 500 }} dark={dark}>
      {(s: L) => (
        <>
          <Readout line1="Claude's 5-hour runs out early." line2="Codex has room to spare." figure={{ value: '162', unit: 'M', caption: 'tokens today' }} />
          <div className="in-body">
            <div className="fd-early">
              <PanelHeading title="Plan limits" />
              <LimitLine tool="claude" name="Claude" window="5-hour" used={83} forecast={100} words="runs out 15:31" tone="warn" drawn={s.drawn}
                target="limit" chartDrawn={s.chart}
                chart={s.open ? { spec: EARLY, verdict: { lead: 'Runs out at 15:31', rest: ' · 1h 22m before reset', reset: 'resets 16:54 · in 1h 59m' } } : undefined} />
              {[CLAUDE_WEEKLY, CODEX_5H, CODEX_WEEKLY].map((l) => <LimitLine key={l.name + l.window} {...l} drawn={s.drawn} />)}
            </div>
            <Tokens range={0} />
          </div>
          <PanelFooter />
        </>
      )}
    </Frame>
  )
}

/* ---------- 3. Usage, and what it would cost ---------- */

// The end of the Usage tab: each tool's tokens. The cursor opens Claude Code's: what it would cost, its models, and what
// its subagents did. Then 7d, and the figures follow.
type U = { open: boolean; range: 0 | 1 }

const TOKENS = [
  { claude: '153M', codex: '9.5M', cost: '≈ $56 at API prices', lines: ['Opus 5.5 112M  ·  Sonnet 5.5 36M', '6 sessions · busiest at 11:00 · 27% by subagents'] },
  { claude: '687M', codex: '43M', cost: '≈ $241 at API prices', lines: ['Opus 5.5 504M  ·  Sonnet 5.5 162M', '98M a day · busiest today · 27% by subagents'] },
]

/** Usage's Tokens section: a line per tool, Claude Code's opened with `open`. */
function Tokens({ range, open }: { range: 0 | 1; open?: boolean }) {
  const t = TOKENS[range]
  return (
    <div>
      <PanelHeading title="Tokens"><RangePicker on={range} target="range" /></PanelHeading>
      <PanelRow glyph={<Glyph tool="claude" />} title="Claude Code" value={t.claude} strong target="claude" hl={open}
        detail={open ? t.cost : undefined} below={open ? <div className="fd-unfold"><DetailLines lines={t.lines} /></div> : undefined} />
      <PanelRow glyph={<Glyph tool="codex" />} title="Codex" value={t.codex} strong />
      <div className="in-more">History ›</div>
    </div>
  )
}

async function usageScript(a: Act<U>) {
  await a.wait(700)
  await a.move('claude')
  await a.wait(150)
  await a.click()
  await a.set({ open: true })
  await a.wait(1100)
  await a.move('range')
  await a.wait(150)
  await a.click()
  await a.set({ range: 1 })
  await a.wait(500)
  await a.move({ x: 300, y: 200 })
}

export function UsageDemo({ dark = false }: Props) {
  return (
    <Frame height={272} fit initial={{ open: false, range: 0 } as U} poster={{ open: true, range: 0 } as U} script={usageScript}
      cursor={{ x: 300, y: 200 }} dark={dark}>
      {(s: U) => (
        <>
          <div className="in-body fd-crop"><Tokens range={s.range} open={s.open} /></div>
          <PanelFooter />
        </>
      )}
    </Frame>
  )
}

/* ---------- 4. Idle servers ---------- */

// The Servers tab: four rows arrive, the most memory first, and the readout says two are barely used. The cursor opens
// storefront-web: its command, folder, process and who started it, with how long it has been up and Stop on its row.
type V = { rows: number; open: boolean }

const SERVERS = [
  { port: 3000, name: 'storefront-web', tool: 'claude' as const, mem: '412 MB' },
  { port: 8888, name: 'ml-notebooks', tool: 'server' as const, quiet: 'barely used', mem: '238 MB' },
  { port: 4000, name: 'billing-api', tool: 'server' as const, quiet: 'barely used', mem: '186 MB' },
  { port: 5173, name: 'docs-site', tool: 'claude' as const, mem: '144 MB' },
]

async function serversScript(a: Act<V>) {
  await a.wait(500)
  await a.stagger([1, 2, 3, 4], (n) => a.set({ rows: n }), 110)
  await a.wait(1100)
  await a.move('server')
  await a.wait(150)
  await a.click()
  await a.set({ open: true })
  await a.wait(500)
  await a.move({ x: 300, y: 350 })
}

export function ServersDemo({ dark = false }: Props) {
  return (
    <Frame height={388} fit initial={{ rows: 0, open: false } as V} poster={{ rows: 4, open: true } as V} script={serversScript}
      cursor={{ x: 300, y: 350 }} dark={dark}>
      {(s: V) => (
        <>
          <Readout line1="Four servers running." line2="Two are barely used." figure={{ value: '980', unit: 'MB', caption: 'memory in all' }} />
          <div className="in-body">
            <div>
              {SERVERS.map((v, i) => {
                const open = i === 0 && s.open
                return (
                  <div key={v.name} className="fd-arrive" data-show={s.rows > i || undefined}>
                    <PanelRow glyph={<Glyph tool={v.tool} />} title={v.name} ports={[v.port]} quiet={v.quiet} value={v.mem}
                      hl={open} target={i === 0 ? 'server' : undefined} detail={open ? <><span>up 52m</span><span>Stop…</span></> : undefined}
                      below={open ? <div className="fd-unfold"><DetailLines mono={2} lines={['node next dev', '/Users/demo/Development/storefront-web', 'pid 9101 · 127.0.0.1 · port :3000', 'Started by Claude in storefront-web']} /></div> : undefined} />
                  </div>
                )
              })}
            </div>
          </div>
          <PanelFooter />
        </>
      )}
    </Frame>
  )
}

/* ---------- 5. System ---------- */

// The System tab: the readout's CPU trace over the last two minutes draws in, then the figures arrive. The cursor opens
// Memory into what it is made of.
type Y = { on: boolean; rows: number; open: boolean }

const CPU_SAMPLES = [33, 33.4, 33.6, 33.4, 34.6, 33.5, 33.3, 33, 32.8, 33.5, 32, 31.7, 31.6, 31.6, 31.7, 32.9, 32, 32.4, 32.8, 33.3, 34.4, 33.6, 33.6, 33.6, 33.4, 34.2, 33, 33, 32.8, 32.4]
// The samples' swings widened round their mean, as the app's trace draws them
const CPU = CPU_SAMPLES.map((v) => 33 + (v - 33) * 6)
const wave = (cycles: number, n = 40) => Array.from({ length: n }, (_, i) => Math.sin((i / (n - 1)) * cycles * Math.PI * 2 - Math.PI / 2))

const small = (values: number[], range?: [number, number]) => <Trace values={values} width={64} height={18} range={range} />
const METRICS = [
  { title: 'Memory', quiet: 'of 36.0 GB', drawing: small([21.2, 21.15, 21.1, 21.05, 21], [0, 21.2]), value: '21.0 GB' },
  { title: 'Network', quiet: 'down', drawing: small(wave(2).map((v) => -v)), value: '2.4 MB/s' },
  { title: 'GPU', drawing: small(wave(1).map((v) => -v)), value: '18%' },
  { title: 'Disk', quiet: 'free of 994 GB', value: '421 GB' },
  { title: 'Battery', value: '82%' },
]

async function systemScript(a: Act<Y>) {
  await a.wait(500)
  await a.set({ on: true })
  await a.wait(600)
  await a.stagger([1, 2, 3, 4, 5], (n) => a.set({ rows: n }), 110)
  await a.wait(500)
  await a.move('memory')
  await a.wait(150)
  await a.click()
  await a.set({ open: true })
  await a.wait(400)
  await a.move({ x: 300, y: 290 })
}

export function SystemDemo({ dark = false }: Props) {
  return (
    <Frame height={330} initial={{ on: false, rows: 0, open: false } as Y} poster={{ on: true, rows: 5, open: true } as Y} script={systemScript}
      cursor={{ x: 300, y: 290 }} dark={dark}>
      {(s: Y) => (
        <>
          <Readout line1="Your Mac has headroom." line2="Memory pressure is normal." figure={{ value: '34', unit: '%', caption: 'CPU of 12 cores' }}>
            <Trace values={CPU} width={388} height={22} range={[0, 100]} endDot drawn={s.on} />
          </Readout>
          <div className="in-body">
            <div className="fd-metrics">
              {METRICS.map((m, i) => {
                const open = i === 0 && s.open
                return (
                  <div key={m.title} className="fd-arrive" data-show={s.rows > i || undefined}>
                    <PanelRow {...m} strong hl={open} target={i === 0 ? 'memory' : undefined}
                      below={open ? <div className="fd-unfold"><div className="fd-made-of">App 14.0 GB · Wired 4.0 GB · Compressed 3.0 GB · Swap 512 MB</div></div> : undefined} />
                  </div>
                )
              })}
            </div>
          </div>
        </>
      )}
    </Frame>
  )
}

/* ---------- 6. Clean-up ---------- */

// The Clean-up tab: rebuildable folders, largest first, with tick boxes. The cursor ticks Xcode's DerivedData, which
// brings the move bar, and storefront-web's node_modules (the readout and the bar follow), then presses Move 2, and the
// bar asks once with the count and the size. The poster is that question: nothing moves until it is answered.
type C = { ticked: number; confirm: boolean }

// Folders in a project in use right now (an agent or a server there) say so after their kind, as the app's demo does.
const FOLDERS = [
  { project: 'Xcode', kind: 'DerivedData', size: '2.3 GB' },
  { project: 'storefront-web', kind: 'node_modules · in use', size: '1.5 GB' },
  { project: 'notes-ios', kind: '.build', size: '1.2 GB' },
  { project: 'billing-api', kind: 'node_modules · in use', size: '920 MB' },
  { project: 'storefront-web', kind: '.next · in use', size: '610 MB' },
  { project: 'docs-site', kind: 'node_modules · in use', size: '540 MB' },
]

const CLEANUP_READOUT = [
  { line1: 'Six folders can be rebuilt.', line2: 'Tick the ones to move.', value: '7.0', caption: 'rebuildable' },
  { line1: 'One folder selected.', line2: 'Move it to the Trash?', value: '2.3', caption: 'selected' },
  { line1: 'Two folders selected.', line2: 'Move them to the Trash?', value: '3.8', caption: 'selected' },
]
const TICKED_SIZE = ['', '2.3 GB', '3.8 GB']

async function cleanupScript(a: Act<C>) {
  await a.wait(700)
  await a.move('tick-1')
  await a.wait(100)
  await a.click()
  await a.set({ ticked: 1 })
  await a.wait(450)
  await a.move('tick-2')
  await a.wait(100)
  await a.click()
  await a.set({ ticked: 2 })
  await a.wait(550)
  await a.move('move')
  await a.wait(150)
  await a.click()
  await a.set({ confirm: true })
  await a.wait(400)
  await a.move({ x: 320, y: 240 })
}

export function CleanupDemo({ dark = false }: Props) {
  return (
    <Frame height={438} fit initial={{ ticked: 0, confirm: false } as C} poster={{ ticked: 2, confirm: true } as C} script={cleanupScript}
      cursor={{ x: 320, y: 240 }} dark={dark}>
      {(s: C) => {
        const r = CLEANUP_READOUT[s.ticked]
        return (
          <>
            <Readout line1={r.line1} line2={r.line2} figure={{ value: r.value, unit: 'GB', caption: r.caption }} />
            <div className="in-body">
              <div>
                <PanelHeading title="Largest first">Select all</PanelHeading>
                {FOLDERS.map((f, i) => (
                  <PanelRow key={f.project + f.kind} glyph={<TickBox on={i < s.ticked} />} title={f.project} quiet={f.kind} value={f.size}
                    target={i < 2 ? `tick-${i + 1}` : undefined} />
                ))}
              </div>
            </div>
            {s.ticked > 0 && (
              <div className="fd-unfold">
                <div className="in-movebar">
                  {s.confirm ? (
                    <>
                      <span className="in-confirm-q">Move two folders, 3.8 GB, to the Trash?<br />One is in use.</span>
                      <span className="in-pill" data-style="danger">Move to Trash</span>
                      <span className="in-pill" data-style="text">Cancel</span>
                    </>
                  ) : (
                    <>
                      <span>To the Trash, never deleted for good</span>
                      <span className="in-spacer" />
                      <span className="in-pill" data-style="filled" data-target="move">Move {s.ticked}, {TICKED_SIZE[s.ticked]}<span className="in-pill-key">⌫</span></span>
                    </>
                  )}
                </div>
              </div>
            )}
            <PanelFooter link={false} />
          </>
        )
      }}
    </Frame>
  )
}
