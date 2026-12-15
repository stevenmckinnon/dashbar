import type { ReactNode } from 'react'
import { CircleStop, Search, Settings, SquareArrowOutUpRight, ArrowUpRight } from 'lucide-react'
import { Stage, type Act } from '../stageshow/kit'
import {
  Chevron, CountdownRuler, DetailLines, Glyph, GroupHeading, Hairline, HourStrip, KeyHints, MetricRow, PromptBlock,
  Readout, RichRow, RunwayBlock, ShareLine, TickBox, Trace, TraceBand, type Cell, type RunwaySpec,
} from './Instrument'
import './feature-demos.css'

// Six small demos for the "What it shows" list, each a cropped piece of the Instrument panel (420 wide, the app's
// point sizes) and one event: a permission prompt arrives under its row and is answered, a plan limit's runway draws
// in and says it runs out early, a Today row opens into hours, a server row opens to its command and process, the
// System readout draws its CPU trace, and two cache folders are ticked and the move asks once. All play once; none
// runs over 5 s. Every word is copied from the app's own `--snapshot --demo --hosted` renders of that state.

type Props = { dark?: boolean }

/** The stage: the panel's 420 points and a 16-point gutter each side, so the panel lines up with the copy. */
const W = 452

type FrameProps<S> = {
  height: number
  /** The panel's height, from 16 down. Left out, the panel runs off the bottom of the stage (a crop of a longer tab). */
  panel?: number
  initial: S
  poster: S
  script: (a: Act<S>) => Promise<void>
  cursor?: { x: number; y: number }
  dark: boolean
  children: (s: S) => ReactNode
}

function Frame<S extends object>({ height, panel, initial, poster, script, cursor, dark, children }: FrameProps<S>) {
  return (
    <Stage width={W} height={height} initial={initial} poster={poster} script={script} play="once"
      cursor={cursor ? { at: cursor, style: 'real' } : undefined} theme={dark ? 'dark' : 'light'} greys="cool" className="fd">
      {(s) => (
        <div className="fd-panel in in-surface" data-bleed={panel === undefined || undefined}
          style={{ height: panel ?? height }}>
          {children(s)}
        </div>
      )}
    </Stage>
  )
}

/** The readout's four cells on their own, as a Today fold shows them. */
function Cells({ cells }: { cells: Cell[] }) {
  return (
    <div className="in-cells">
      {cells.map((c) => (
        <div key={c.label} className="in-cell">
          <span className="in-cell-label">{c.label}</span>
          <span className="in-cell-value">{c.value}</span>
        </div>
      ))}
    </div>
  )
}

/** The panel's footer: the keys that work, then the clean-up link (if any), the filter's magnifier and the gear. */
function Footer({ hints, link = true }: { hints: [string, string][]; link?: boolean }) {
  return (
    <div className="in-footer">
      <KeyHints hints={hints} />
      {link && <span className="in-link-btn"><b>7.0 GB</b>&nbsp;rebuildable ›</span>}
      <span className="in-iconbtn" data-lucide><Search strokeWidth={1.8} /></span>
      <span className="in-iconbtn" data-lucide><Settings strokeWidth={1.6} /></span>
    </div>
  )
}

/** "Tokens and cost for  Today 7d 14d", over Usage's blocks. */
function RangeRow() {
  return (
    <div className="fd-range">
      <span>Tokens and cost for</span>
      <span className="fd-range-pick"><b>Today</b><span>7d</span><span>14d</span></span>
    </div>
  )
}

/** A tool's heading on Usage (26 tall): glyph, name, and the way to History on the right. */
function BlockHeading({ tool, name }: { tool: 'claude' | 'codex'; name: string }) {
  return (
    <div className="fd-block-h">
      <Glyph tool={tool} />
      <b>{name}</b>
      <span className="in-iconbtn fd-history"><ArrowUpRight strokeWidth={1.4} /></span>
    </div>
  )
}

/** "Today · 153M tokens · ≈ $56 ›", turning down while open. */
function TodayRow({ tokens, cost, open, target }: { tokens: string; cost: string; open?: boolean; target?: string }) {
  return (
    <div className="in-today fd-today" data-target={target}>
      <span><b>Today</b> · <b>{tokens}</b> tokens · ≈ {cost}</span>
      <Chevron open={open} />
    </div>
  )
}

/* ---------- 1. Agents, and when they need you ---------- */

// Overview with one agent working. Then billing-api's Claude Code asks to run a command: it moves to Needs you, the
// readout counts down the time left to answer it here, and the command sits under the row with Allow once and Deny. The
// cursor answers Allow once and billing-api carries on working. The poster is the question.
type A = { phase: 'before' | 'ask' | 'after'; waited: number }

const OVERVIEW_CELLS: Cell[] = [
  { label: 'Subagents', value: '3', unit: 'running' },
  { label: 'Idle agents', value: '3' },
  { label: 'Servers', value: '4' },
  { label: 'Claude 5-hour', value: '55', unit: '%' },
]
const STOREFRONT = { title: 'storefront-web', caption: { text: 'Add Stripe checkout and webhooks', plus: '+3 subagents', tail: '· Sonnet · 34% context' } }
const BILLING_CAPTION = { text: 'Fix flaky invoice export test', tail: '· Opus · 12% context' }

function IdleRows({ from, billing }: { from: number; billing?: boolean }) {
  const rows: { title: string; inline: string; ports?: number[]; value: string; tool: 'claude' | 'server' }[] = [
    ...(billing ? [{ title: 'billing-api', inline: 'Opus', ports: [4000], value: '38m', tool: 'claude' as const }] : []),
    { title: 'docs-site', inline: 'Sonnet', ports: [5173], value: '1h 35m', tool: 'claude' },
    { title: 'notes-ios', inline: 'Opus', value: '2h 50m', tool: 'claude' },
    { title: 'ml-notebooks', inline: 'python jupyter-lab ·', ports: [8888], value: '—', tool: 'server' },
  ]
  return (
    <div className="in-group">
      {/* The heading counts idle agents, as the readout's Idle agents cell does: ml-notebooks is a server, not an agent. */}
      <GroupHeading title="Idle" count={rows.filter((r) => r.tool !== 'server').length} column="idle for" rule />
      {rows.map((r, i) => <RichRow key={r.title} n={from + i} glyph={<Glyph tool={r.tool} />} title={r.title} inline={r.inline} ports={r.ports} value={r.value} compact />)}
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
    <Frame height={538} panel={506} initial={{ phase: 'before', waited: 33 } as A} poster={{ phase: 'ask', waited: 35 } as A}
      script={agentsScript} cursor={{ x: 404, y: 510 }} dark={dark}>
      {(s: A) => {
        const left = 60 - s.waited - 0.7
        const clock = `4:1${s.phase === 'before' ? 0 : s.phase === 'ask' ? 1 : 2}`
        return (
          <div className="fd-col">
            {s.phase === 'ask' ? (
              <div className="in-say-whole">
                <Readout line1="billing-api wants" line2="to run a command."
                  figure={{ value: `0:${Math.floor(left)}`, dim: `.${Math.round((left % 1) * 10)}`, caption: 'left to answer here', tone: 'needs' }}
                  cells={[
                    { label: 'Agent', value: 'Claude · Opus', tool: 'claude' },
                    { label: 'Waiting', value: String(s.waited), unit: 's' },
                    { label: 'Context', value: '12', unit: '%' },
                    { label: 'Server', value: ':4000', link: true },
                  ]}>
                  <CountdownRuler waited={s.waited + 0.7} total={60} endLabel="then in the session" />
                </Readout>
              </div>
            ) : s.phase === 'before' ? (
              <Readout line1="One agent working." line2="Nothing needs you."
                figure={{ value: clock, caption: 'in storefront-web', tone: 'working' }} cells={OVERVIEW_CELLS} />
            ) : (
              <Readout line1="Two agents working." line2="Nothing needs you."
                figure={{ value: clock, lead: 'storefront-web', caption: ', the longest', tone: 'working' }}
                cells={OVERVIEW_CELLS.map((c) => (c.label === 'Idle agents' ? { ...c, value: '2' } : c))} />
            )}
            <Hairline />
            <div className="fd-body">
              <div className="fd-table fd-swap" key={s.phase}>
                {s.phase === 'before' && (
                  <>
                    <div className="in-group">
                      <GroupHeading title="Working" count={1} tone="working" column="running for" />
                      <RichRow n={1} glyph={<Glyph tool="claude" />} {...STOREFRONT} value={clock} />
                    </div>
                    <IdleRows from={2} billing />
                  </>
                )}
                {s.phase === 'ask' && (
                  <>
                    <div className="in-group">
                      <GroupHeading title="Needs you" count={1} tone="needs" column="waiting" />
                      <RichRow n={1} glyph={<Glyph tool="claude" />} title="billing-api" caption={BILLING_CAPTION} value={`${s.waited}s`}
                        below={<div className="fd-unfold"><PromptBlock command="npm test -- --runInBand src/invoices/export.test.ts" reason="Run the invoice export tests" allowTarget="allow" /></div>} />
                    </div>
                    <div className="in-group">
                      <GroupHeading title="Working" count={1} tone="working" column="running for" rule />
                      <RichRow n={2} glyph={<Glyph tool="claude" />} {...STOREFRONT} value={clock} />
                    </div>
                    <IdleRows from={3} />
                  </>
                )}
                {s.phase === 'after' && (
                  <>
                    <div className="in-group">
                      <GroupHeading title="Working" count={2} tone="working" column="running for" />
                      <RichRow n={1} glyph={<Glyph tool="claude" />} {...STOREFRONT} value={clock} />
                      <RichRow n={2} glyph={<Glyph tool="claude" />} title="billing-api" caption={BILLING_CAPTION} value="0:01" />
                    </div>
                    <IdleRows from={3} />
                  </>
                )}
              </div>
            </div>
            {/* While asking, the app's key hints keep only the three that fit beside "7.0 GB rebuildable" (KeyHintBar) */}
            <Footer hints={s.phase === 'ask'
              ? [['⏎', 'allow once'], ['⌫', 'deny'], ['↑↓', 'select']]
              : [['↑↓', 'select'], ['⏎', 'open'], ['1–5', 'tabs'], ['⌘K', 'filter']]} />
          </div>
        )
      }}
    </Frame>
  )
}

/* ---------- 2. Plan limits, with pace ---------- */

// The Usage tab while Claude's 5-hour limit is on course to run out: each runway draws in (use so far, then the dashed
// forecast), then the verdicts arrive in words under the drawings. The 5-hour one stops at a red mark, hatched to its
// reset, and says when it runs out. The poster is the end.
type L = { drawn: boolean; verdicts: boolean }

const CLAUDE_5H_EARLY: RunwaySpec = {
  points: [[0, 0.045], [0.064, 0.166], [0.126, 0.256], [0.25, 0.332], [0.312, 0.377], [0.405, 0.559], [0.466, 0.695], [0.528, 0.8], [0.56, 0.83], [0.6, 0.83]],
  now: 0.6, state: { kind: 'runsOutEarly', at: 0.723 },
}
const CLAUDE_5H: RunwaySpec = {
  points: [[0, 0.01], [0.12, 0.16], [0.28, 0.22], [0.39, 0.43], [0.5, 0.54], [0.562, 0.55]],
  now: 0.562, forecast: 0.98,
}
const CLAUDE_WEEKLY: RunwaySpec = {
  points: [[0, 0], [0.04, 0], [0.089, 0.08], [0.187, 0.08], [0.23, 0.14], [0.273, 0.17], [0.328, 0.17], [0.371, 0.26], [0.403, 0.32], [0.485, 0.32], [0.501, 0.38]],
  now: 0.501, forecast: 0.76, dayTicks: [0.129, 0.271, 0.414, 0.557, 0.701, 0.844, 0.987], today: [0.414, 0.557],
}
const CODEX_5H: RunwaySpec = {
  points: [[0, 0.02], [0.1, 0.08], [0.2, 0.14], [0.28, 0.19], [0.322, 0.21]],
  now: 0.322, forecast: 0.66,
}

async function limitsScript(a: Act<L>) {
  await a.wait(600)
  await a.set({ drawn: true })
  await a.wait(1300)
  await a.set({ verdicts: true })
}

export function LimitsDemo({ dark = false }: Props) {
  return (
    <Frame height={452} initial={{ drawn: false, verdicts: false } as L} poster={{ drawn: true, verdicts: true } as L} script={limitsScript} dark={dark}>
      {(s: L) => (
        <div className="fd-verdicts" data-on={s.verdicts || undefined}>
          <Readout line1="Claude's 5-hour runs out early." line2="Codex has room to spare."
            figure={{ value: '162', unit: 'M', caption: 'tokens today' }}
            cells={[
              { label: 'At API prices', value: '≈ $59' },
              { label: 'Sessions', value: '6' },
              { label: 'Subagents', value: '25', unit: '%' },
              { label: 'Busiest hour', value: '11:00' },
            ]} />
          <RangeRow />
          <div className="fd-block">
            <BlockHeading tool="claude" name="Claude Code" />
            <div className="in-runways">
              <RunwayBlock tool="claude" window="5-hour" used={83} spec={CLAUDE_5H_EARLY} drawn={s.drawn} tone="warn"
                verdict={{ lead: 'Runs out at 15:31', rest: ' · 1h 22m before reset', reset: 'resets 16:54 · in 1h 59m' }} />
              <RunwayBlock tool="claude" window="Weekly" used={38} spec={CLAUDE_WEEKLY} drawn={s.drawn}
                verdict={{ lead: 'On course', rest: ' · about 76% used at reset', reset: 'resets Mon 02:54' }} />
            </div>
            <TodayRow tokens="153M" cost="$56" />
          </div>
          <div className="fd-block">
            <BlockHeading tool="codex" name="Codex" />
            <div className="in-runways">
              <RunwayBlock tool="codex" window="5-hour" used={21} spec={CODEX_5H} drawn={s.drawn}
                verdict={{ lead: 'On course', rest: ' · about 66% used at reset', reset: 'resets 18:18 · in 3h 23m' }} />
            </div>
          </div>
        </div>
      )}
    </Frame>
  )
}

/* ---------- 3. Usage, and what it would cost ---------- */

// Claude Code's block on the Usage tab. The cursor opens its Today row: the models with what they would cost, the
// tokens by hour (the bars rise), in, out and cache, the subagents' share, and today's share of the weekly limit.
type U = { open: boolean; bars: boolean }

const HOURS = [...Array(17).fill(0), 0.19, 0.67, 0.48, 1, 0.4, 0.6, 0.94]

async function usageScript(a: Act<U>) {
  await a.wait(700)
  await a.move('today')
  await a.wait(150)
  await a.click()
  await a.set({ open: true })
  await a.wait(350)
  await a.set({ bars: true })
  await a.wait(900)
  await a.move({ x: 420, y: 150 })
}

export function UsageDemo({ dark = false }: Props) {
  return (
    <Frame height={440} initial={{ open: false, bars: false } as U} poster={{ open: true, bars: true } as U} script={usageScript}
      cursor={{ x: 420, y: 150 }} dark={dark}>
      {(s: U) => (
        <>
          <RangeRow />
          <div className="fd-block">
            <BlockHeading tool="claude" name="Claude Code" />
            <div className="in-runways">
              <RunwayBlock tool="claude" window="5-hour" used={55} spec={CLAUDE_5H}
                verdict={{ lead: 'On course', rest: ' · about 98% used at reset', reset: 'resets 17:06 · in 2h 11m' }} />
              <RunwayBlock tool="claude" window="Weekly" used={38} spec={CLAUDE_WEEKLY}
                verdict={{ lead: 'On course', rest: ' · about 76% used at reset', reset: 'resets Mon 02:54' }} />
            </div>
            <TodayRow tokens="153M" cost="$56" open={s.open} target="today" />
            <div className="fd-fold" data-open={s.open || undefined}>
              <div className="fd-fold-in">
                <div className="in-fold">
                  <div className="in-models">
                    Opus 5.5 112M<span className="in-cost"> ≈ $49</span><span className="in-sep">{'\u00a0\u00a0·\u00a0\u00a0'}</span>Sonnet 5.5 36M<span className="in-cost"> ≈ $7.82</span>
                  </div>
                  <div>
                    <div className="in-strip-title">By hour, last 24 hours · 6 sessions</div>
                    <HourStrip bars={HOURS} labels={{ 5: '20:00', 11: '02:00', 17: '08:00', 23: 'now' }} flat={!s.bars} />
                  </div>
                  <Cells cells={[{ label: 'In', value: '1.2M' }, { label: 'Out', value: '640K' }, { label: 'Cache read', value: '148M' }, { label: 'Cache write', value: '2.9M' }]} />
                  <div className="in-fold-line">
                    <svg viewBox="0 0 10 10" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round"><path d="M5 9.2V5.4M5 5.4 1.6 1.2M5 5.4l3.4-4.2" /></svg>
                    Of which subagents 41M · ≈ $14 · 27%
                  </div>
                  <div className="in-fold-note">Today 6% of about 17% of the weekly limit · plenty left at this rate</div>
                </div>
              </div>
            </div>
          </div>
          <div className="fd-block">
            <BlockHeading tool="codex" name="Codex" />
            <div className="in-runways">
              <RunwayBlock tool="codex" window="5-hour" used={21} spec={CODEX_5H}
                verdict={{ lead: 'On course', rest: ' · about 66% used at reset', reset: 'resets 18:18 · in 3h 23m' }} />
            </div>
          </div>
        </>
      )}
    </Frame>
  )
}

/* ---------- 4. Idle servers ---------- */

// The Servers tab: four rows arrive under In projects and the readout says two are barely used. The cursor opens
// storefront-web: its command, folder, process and who started it, with Open in browser and Stop in the value's place.
type V = { rows: number; open: boolean }

const SERVERS = [
  { port: 3000, name: 'storefront-web', tool: 'claude' as const, caption: 'Started by Claude · up 52m · node next dev', mem: '412 MB' },
  { port: 4000, name: 'billing-api', tool: 'server' as const, caption: 'Barely used · up 20h · node server.js', mem: '186 MB' },
  { port: 5173, name: 'docs-site', tool: 'claude' as const, caption: 'Started by Claude · up 3h · node vite', mem: '144 MB' },
  { port: 8888, name: 'ml-notebooks', tool: 'server' as const, caption: 'Barely used · up 1d 3h · python jupyter-lab', mem: '238 MB' },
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
  await a.move({ x: 300, y: 420 })
}

export function ServersDemo({ dark = false }: Props) {
  return (
    <Frame height={436} initial={{ rows: 0, open: false } as V} poster={{ rows: 4, open: true } as V} script={serversScript}
      cursor={{ x: 300, y: 420 }} dark={dark}>
      {(s: V) => (
        <>
          <Readout line1="Four servers running." line2="Two are barely used."
            figure={{ value: '980', unit: 'MB', caption: 'memory in all' }}
            cells={[
              { label: 'Started by Claude', value: '2' },
              { label: 'Outside projects', value: '0' },
              { label: 'Ports', value: '4' },
              { label: 'Oldest', value: '1d 3h' },
            ]} />
          <Hairline />
          <div className="fd-table">
            <div className="in-group">
              <GroupHeading title="In projects" count={4} column="memory" />
              {SERVERS.map((v, i) => {
                const open = i === 0 && s.open
                return (
                  <div key={v.name} className="fd-arrive" data-show={s.rows > i || undefined}>
                    <RichRow n={i + 1} glyph={<Glyph tool={v.tool} />} title={v.name} ports={[v.port]} value={v.mem} caption={{ text: v.caption }}
                      open={open} hl={open} target={i === 0 ? 'server' : undefined}
                      actions={open ? (
                        <>
                          <span className="in-iconbtn"><SquareArrowOutUpRight strokeWidth={1.8} /></span>
                          <span className="in-iconbtn"><CircleStop strokeWidth={1.8} /></span>
                        </>
                      ) : undefined}
                      below={open ? <div className="fd-unfold"><DetailLines mono={2} lines={['node next dev', '/Users/demo/Development/storefront-web', 'pid 9101 · 127.0.0.1 · port :3000', 'Started by Claude in storefront-web']} /></div> : undefined} />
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

/* ---------- 5. System ---------- */

// The System tab: the readout's CPU trace over the last two minutes draws in, then the metric rows arrive.
type Y = { on: boolean; rows: number }

const CPU_SAMPLES = [33, 33.4, 33.6, 33.4, 34.6, 33.5, 33.3, 33, 32.8, 33.5, 32, 31.7, 31.6, 31.6, 31.7, 32.9, 32, 32.4, 32.8, 33.3, 34.4, 33.6, 33.6, 33.6, 33.4, 34.2, 33, 33, 32.8, 32.4]
// The samples' swings widened round their mean, as the app's trace draws them
const CPU = CPU_SAMPLES.map((v) => 33 + (v - 33) * 6)
const wave = (cycles: number, n = 40) => Array.from({ length: n }, (_, i) => Math.sin((i / (n - 1)) * cycles * Math.PI * 2 - Math.PI / 2))

const METRICS = [
  { title: 'Memory', inline: 'of 36.0 GB', caption: 'App 14.0 GB · Wired 4.0 GB · Compressed 3.0 GB', viz: <Trace className="in-metric-viz" values={[21.2, 21.15, 21.1, 21.05, 21]} width={64} height={18} range={[0, 30]} />, value: '21.0', unit: 'GB', sub: 'swap 512 MB' },
  { title: 'Network', caption: 'Up 180 KB/s · Peak down 3.3 MB/s', viz: <Trace className="in-metric-viz" values={wave(2).map((v) => -v)} width={64} height={18} />, value: '2.4', unit: 'MB/s', sub: 'down' },
  { title: 'GPU', inline: 'Apple M3 Pro', caption: 'Average 17% · Peak 25%', viz: <Trace className="in-metric-viz" values={wave(1).map((v) => -v)} width={64} height={18} />, value: '18', unit: '%' },
  { title: 'Disk', inline: 'of 994 GB', caption: '573 GB used', viz: <ShareLine className="in-metric-viz" fraction={0.58} />, value: '421', unit: 'GB', sub: 'free' },
  { title: 'Battery', caption: '5h 20m left at this rate', viz: <ShareLine className="in-metric-viz" fraction={0.82} />, value: '82', unit: '%' },
]

async function systemScript(a: Act<Y>) {
  await a.wait(500)
  await a.set({ on: true })
  await a.wait(800)
  await a.stagger([1, 2, 3, 4, 5], (n) => a.set({ rows: n }), 120)
}

export function SystemDemo({ dark = false }: Props) {
  return (
    <Frame height={394} initial={{ on: false, rows: 0 } as Y} poster={{ on: true, rows: 5 } as Y} script={systemScript} dark={dark}>
      {(s: Y) => (
        <>
          <Readout line1="Your Mac has headroom." line2="Memory pressure is normal."
            figure={{ value: '34', unit: '%', caption: 'CPU of 12 cores' }}
            cells={[
              { label: 'User', value: '24', unit: '%' },
              { label: 'System', value: '10', unit: '%' },
              { label: 'Load', value: '3.10' },
              { label: 'Uptime', value: '3d 4h' },
            ]}>
            <TraceBand values={CPU} width={388} start="CPU, 2 min ago" range={[0, 100]} drawn={s.on} />
          </Readout>
          <Hairline />
          <div className="fd-table fd-metrics">
            {METRICS.map((m, i) => (
              <div key={m.title} className="fd-arrive" data-show={s.rows > i || undefined}>
                <MetricRow {...m} />
              </div>
            ))}
          </div>
        </>
      )}
    </Frame>
  )
}

/* ---------- 6. Clean-up ---------- */

// The Clean-up tab: rebuildable folders grouped by kind, with tick boxes. The cursor ticks Xcode's DerivedData and
// storefront-web's node_modules (the readout and the pinned move bar follow), then presses Move 2 to Trash, and the
// bar asks once with the count and the size. The poster is that question: nothing moves until it is answered.
type C = { ticked: number; confirm: boolean }

// Folders in a project in use right now (an agent or a server there) say so after their kind, as the app's demo does.
const KINDS = [
  { title: 'Xcode', size: '2.3 GB', rows: [{ project: 'Xcode', kind: 'DerivedData', size: '2.3 GB' }] },
  { title: 'Packages', size: '2.9 GB', rows: [
    { project: 'storefront-web', kind: 'node_modules', size: '1.5 GB', inUse: true },
    { project: 'billing-api', kind: 'node_modules', size: '920 MB', inUse: true },
    { project: 'docs-site', kind: 'node_modules', size: '540 MB', inUse: true },
  ] },
  { title: 'Build output', size: '1.8 GB', rows: [
    { project: 'notes-ios', kind: '.build', size: '1.2 GB' },
    { project: 'storefront-web', kind: '.next', size: '610 MB', inUse: true },
  ] },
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
    <Frame height={432} panel={400} initial={{ ticked: 0, confirm: false } as C} poster={{ ticked: 2, confirm: true } as C} script={cleanupScript}
      cursor={{ x: 320, y: 240 }} dark={dark}>
      {(s: C) => {
        const r = CLEANUP_READOUT[s.ticked]
        let n = 0
        return (
          <div className="fd-col">
            <Readout line1={r.line1} line2={r.line2} figure={{ value: r.value, unit: 'GB', caption: r.caption }}
              cells={[
                { label: 'Largest', value: '2.3 GB' },
                { label: 'Packages', value: '2.9 GB' },
                { label: 'Build output', value: '1.8 GB' },
                { label: 'Last scan', value: '2m ago' },
              ]} />
            <Hairline />
            <div className="fd-body">
              <div className="fd-table">
                {KINDS.map((k, g) => (
                  <div key={k.title} className="in-group">
                    <GroupHeading title={k.title} count={k.rows.length} column={k.size} rule={g > 0} />
                    {k.rows.map((row) => {
                      n += 1
                      return (
                        <RichRow key={row.project + row.kind} n={n} glyph={<TickBox on={n <= s.ticked} />} title={row.project}
                          caption={{ text: row.kind, mono: true, tail: 'inUse' in row && row.inUse ? '· In use' : undefined }} value={row.size} chevron={false} target={n <= 2 ? `tick-${n}` : undefined} />
                      )
                    })}
                  </div>
                ))}
              </div>
            </div>
            <div className="in-movebar">
              {s.confirm ? (
                <>
                  <span className="in-confirm-q">Move two folders, 3.8 GB, to the Trash?<br />One is in use.</span>
                  <span className="in-pill" data-style="danger">Move to Trash</span>
                  <span className="in-pill" data-style="text">Cancel</span>
                </>
              ) : (
                <>
                  <span className="in-pill" data-style="text">Select all</span>
                  {s.ticked > 0 && <span>{s.ticked} ticked · {TICKED_SIZE[s.ticked]}</span>}
                  <span className="in-spacer" />
                  <span className="in-pill" data-style="outline" data-off={s.ticked === 0 || undefined} data-target="move">
                    {s.ticked > 0 ? `Move ${s.ticked} to Trash` : 'Move to Trash'}<span className="in-pill-key">⌫</span>
                  </span>
                </>
              )}
            </div>
            <Footer link={false} hints={[['↑↓', 'select'], ['space', 'tick'], ['⌫', 'trash'], ['⌘K', 'filter']]} />
          </div>
        )
      }}
    </Frame>
  )
}
