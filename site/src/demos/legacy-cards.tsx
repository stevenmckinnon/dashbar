// The card design's parts, from before the panel became Instrument. FeatureDemos.tsx and WindowDemo.tsx still build
// on them (DashbarDemo.tsx re-exports them under their old names). Delete this file and legacy-cards.css once those
// two demos are rebuilt on Instrument.tsx and no longer import them. Their styles are scoped under `.dd`.
import { ArrowUpRight, Asterisk, Braces, ChevronDown, ChevronRight, CodeXml, Compass, Folder, Moon, Server, Split, SquareTerminal } from 'lucide-react'
import { Bar, Count } from '../stageshow/kit'
import './legacy-cards.css'

export function Mark({ size = 22 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 48 48" aria-hidden="true">
      <path d="M8 26a16 16 0 0 1 32 0" fill="none" stroke="var(--dd-arc)" strokeWidth="6" strokeLinecap="round" />
      <rect x="4" y="33" width="40" height="10" rx="5" fill="var(--dd-track)" />
      <rect x="6" y="35" width="26" height="6" rx="3" fill="var(--dd-signal)" />
    </svg>
  )
}

/** The Now card's title: the workspace, then the arrow that opens it in the Dashbar window */
export function NowTitle({ letter, name, sub, attention, children }: { letter: string; name: string; sub: string; attention?: boolean; children: React.ReactNode }) {
  return (
    <div className="dd-now-top">
      <span className="dd-mono">{letter}<i className="dd-dot" data-attention={attention || undefined} /></span>
      <div className="dd-grow dd-now-name"><b>{name}</b><small>{sub}</small></div>
      <ArrowUpRight size={13} strokeWidth={2} className="dd-now-open" />
      {children}
    </div>
  )
}

/** The agent's session in the Now card, with how full its context is */
export function NowSession({ title, sub, context }: { title: string; sub: string; context: number }) {
  return (
    <div className="dd-session">
      <span className="dd-claude"><Asterisk size={14} strokeWidth={2} /></span>
      <div className="dd-grow"><b>{title}</b><small>{sub}</small></div>
      <div className="dd-context"><span className="dd-meter"><i style={{ width: `${context}%` }} /></span><b>{context}%</b><small>context used</small></div>
    </div>
  )
}

/** The Now card's four labelled actions */
export function QuickActions({ port }: { port: string }) {
  return (
    <div className="dd-actions">
      <span><Braces size={15} strokeWidth={1.75} />VS Code</span>
      <span><SquareTerminal size={15} strokeWidth={1.75} />Ghostty</span>
      <span><Folder size={15} strokeWidth={1.75} />Finder</span>
      <span className="dd-wide-only"><Compass size={15} strokeWidth={1.75} />localhost{port}</span>
    </div>
  )
}

/** Filler: the rows that run off the bottom of the panel */
export function FillerRow() {
  return (
    <div className="dd-ws">
      <Bar w={32} h={32} r={9} tone={3} />
      <div className="dd-grow dd-filler"><Bar w={96} h={7} tone={3} /><Bar w={128} h={6} tone={2} /></div>
    </div>
  )
}

export function CardHead({ icon, tone, title, count, children }: { icon: React.ReactNode; tone: string; title: string; count?: string; children?: React.ReactNode }) {
  return (
    <div className="dd-head">
      <span className="dd-chip" data-tone={tone}>{icon}</span>
      <b>{title}</b>
      {count && <span className="dd-faint">{count}</span>}
      {children}
    </div>
  )
}

export function WorkspaceRow({ tone, letter, name, sub, port, note, working, attention, wideOnly }: { tone: string; letter: string; name: string; sub: string; port?: string; note?: string; working?: boolean; attention?: boolean; wideOnly?: boolean }) {
  return (
    <div className="dd-ws" data-wide-only={wideOnly || undefined}>
      <span className={`dd-mono dd-mono--${tone}`}>{letter}{(working || attention) && <i className="dd-dot" data-attention={attention || undefined} />}</span>
      <div className="dd-grow"><b>{name}</b><small data-working={working || undefined} data-attention={attention || undefined}>{sub}</small></div>
      {(port || note) && (
        <span className="dd-ws-end">
          {port && <span className="dd-port-text">{port}</span>}
          {note && <small data-port-note={port ? true : undefined}>{note}</small>}
        </span>
      )}
      <ChevronRight size={14} strokeWidth={1.75} className="dd-chevron" />
    </div>
  )
}

/* ---------- Usage: one card per tool ---------- */

/** The key to the tick on the limit bars, once at the top of the tab */
export function PaceKey() {
  return <span className="dd-pace-key"><i />even pace</span>
}

type Tone = 'claude' | 'codex'

/** One limit as the Usage tab draws it. The fill is the agent's colour, amber while it is on course to run out,
 *  red from 90% used; the track is neutral. */
export function Limit({ label, resets, used, mark, verdict, tone, attention, s }: { label: string; resets: string; used: number; mark: number; verdict: string; tone: Tone; attention?: boolean; s: { limits: boolean; marks: boolean } }) {
  const state = used >= 90 ? 'problem' : attention ? 'attention' : undefined
  return (
    <div className="dd-limit" data-tone={tone} data-state={state}>
      <div className="dd-limit-top">
        <b>{label}</b><span className="dd-faint">{resets}</span>
        <span className="dd-used" data-show={s.limits || undefined}>
          <Count value={s.limits ? used : 0} format={(n) => `${String(n).padStart(2, '0')}%`} />
          <span>used</span>
        </span>
      </div>
      <div className="dd-bar">
        <i style={{ width: s.limits ? `${used}%` : 0 }} />
        <u data-show={s.marks || undefined} style={{ left: `${mark}%` }} />
      </div>
      <small className="dd-verdict" data-show={s.marks || undefined} data-attention={attention || undefined}>{verdict}</small>
    </div>
  )
}

export type LimitSpec = { label: string; resets: string; used: number; mark: number; verdict: string; attention?: boolean }

export const CLAUDE_LIMITS: LimitSpec[] = [
  { label: '5-hour', resets: 'resets in 2h 11m', used: 55, mark: 56, verdict: 'At this rate, lasts until it resets' },
  { label: 'Weekly', resets: 'resets Wed 23:33', used: 38, mark: 50, verdict: 'At this rate, plenty left when it resets' },
]
export const CODEX_LIMITS: LimitSpec[] = [
  { label: '5-hour', resets: 'resets in 3h 23m', used: 21, mark: 32, verdict: 'At this rate, plenty left when it resets' },
  { label: 'Weekly', resets: 'resets Thu 13:57', used: 34, mark: 41, verdict: 'At this rate, lasts until it resets' },
]

/** The tab's top: one period for every card, the key to the pace tick (when a card shows a meter), and with two
 *  tools in use, their total */
export function UsageTop({ period = 0, pace = true, total }: { period?: number; pace?: boolean; total?: { tokens: string; span: string; cost: string } }) {
  return (
    <div className="dd-usage-top">
      <div className="dd-usage-controls">
        <span className="dd-period">{['Today', '7d', '14d'].map((p, i) => <span key={p} data-on={i === period || undefined}>{p}</span>)}</span>
        {pace && <PaceKey />}
      </div>
      {total && (
        <div className="dd-total">
          <b>{total.tokens}</b><span>tokens {total.span} across 2 tools</span>
          <span className="dd-total-cost"><b>≈ {total.cost}</b><span>at API prices</span></span>
        </div>
      )}
    </div>
  )
}

/** A tool's card: the header (it opens History), its plan limits, then what the period's tokens add up to */
export function ToolCard({ tone, title, limits, s, target, children }: { tone: Tone; title: string; limits: LimitSpec[]; s: { limits: boolean; marks: boolean }; target?: string; children?: React.ReactNode }) {
  return (
    <div className="dd-card dd-tool" data-target={target}>
      <div className="dd-head dd-tool-head">
        <span className={`dd-chip dd-${tone}-ink`}>{tone === 'claude' ? <Asterisk size={15} strokeWidth={2} /> : <CodeXml size={15} strokeWidth={2} />}</span>
        <b>{title}</b>
        <ChevronRight size={14} strokeWidth={2} className="dd-chevron" />
      </div>
      {limits.length > 0 && <div className="dd-tool-limits">{limits.map((l) => <Limit key={l.label} s={s} tone={tone} {...l} />)}</div>}
      {children && <div className="dd-tool-tokens" data-tone={tone}>{children}</div>}
    </div>
  )
}

/** Tokens by hour over the last 24 hours: the current hour in the tool's colour, earlier hours neutral */
export const HOURS = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 12, 45, 32, 80, 25, 42, 75]

export function HourBars({ on, values = HOURS }: { on: boolean; values?: number[] }) {
  return (
    <div className="dd-hours">
      <div className="dd-hours-bars">
        {values.map((v, i) => (
          <i key={i} data-zero={v === 0 || undefined} data-now={i === values.length - 1 || undefined}
            style={{ height: v === 0 || !on ? 2 : `${v}%`, transitionDelay: `${Math.max(0, i - 16) * 60}ms` }} />
        ))}
      </div>
      <div className="dd-hours-axis"><span>12</span><span>18</span><span>00</span><span>06</span></div>
    </div>
  )
}

/** The total's parts, each kept on one line when the line wraps: "In 1.2M · Out 640K · Cache read 148M · …" */
export function SplitLine({ text }: { text: string }) {
  return <small className="dd-split">{text.split(' · ').map((p) => p.replaceAll(' ', '\u00a0')).join(' · ')}</small>
}

/** "153M tokens today" with the estimate on the right, the chart, the total's parts and the subagents' share */
export function ToolTokens({ tokens, span = 'today', cost, sessions, on, split, sub }: { tokens: string; span?: string; cost: React.ReactNode; sessions: string; on: boolean; split: string; sub?: string }) {
  return (
    <>
      <div className="dd-headline">
        <strong>{tokens}</strong><small>tokens {span}</small>
        <span className="dd-cost"><b>≈ {cost}</b><small>at API prices</small></span>
      </div>
      <small className="dd-caption">By hour, last 24 hours · {sessions}</small>
      <HourBars on={on} />
      <SplitLine text={split} />
      {sub && <small className="dd-split dd-sub"><Split size={13} strokeWidth={2} />{sub}</small>}
    </>
  )
}

/* ---------- Servers ---------- */

const SERVERS = [
  { port: ':3000', name: 'storefront-web', by: 'Started by Claude', up: 'up 52m', cmd: 'node next dev', mem: '412 MB', idle: false },
  { port: ':4000', name: 'billing-api', by: '', up: 'up 20h', cmd: 'node server.js', mem: '186 MB', idle: true },
  { port: ':5173', name: 'docs-site', by: 'Started by Claude', up: 'up 3h', cmd: 'node vite', mem: '144 MB', idle: false },
  { port: ':8888', name: 'ml-notebooks', by: '', up: 'up 1d 3h', cmd: 'python jupyter-lab', mem: '238 MB', idle: true },
]

const LISTENERS = [96, 70, 120, 84, 110, 76, 100, 88, 116, 80, 104]

export function Servers({ s }: { s: { rows: number; flags: boolean } }) {
  return (
    <div className="dd-card">
      <CardHead icon={<Server size={14} strokeWidth={1.75} />} tone="blue" title="Dev servers" count="4" />
      {SERVERS.map((v, i) => (
        <div key={v.name} className="dd-srv" data-show={s.rows > i || undefined}>
          <span className="dd-port">{v.port}</span>
          <div className="dd-grow">
            <b>{v.name}</b>
            <small>
              {v.idle ? (
                <>
                  <span className="dd-flag" data-show={s.flags || undefined}>
                    <span className="dd-flag-in"><Moon size={12} strokeWidth={1.75} />Barely used<i> · </i></span>
                  </span>
                  {v.up}
                </>
              ) : (
                <>{v.by} · {v.up}</>
              )}
              <span className="dd-cmd"> · <code>{v.cmd}</code></span>
            </small>
          </div>
          <span className="dd-faint">{v.mem}</span>
        </div>
      ))}
      <div className="dd-more" data-show={s.rows > 3 || undefined}>
        <ChevronDown size={14} strokeWidth={1.75} className="dd-chevron" />
        <span>Other apps listening (35)</span>
      </div>
      {LISTENERS.map((w, i) => (
        <div key={i} className="dd-listener" data-show={s.rows > 3 || undefined}>
          <Bar w={44} h={18} r={9} tone={2} />
          <Bar w={w} h={7} tone={3} />
        </div>
      ))}
    </div>
  )
}
