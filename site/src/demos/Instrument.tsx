import { useId, type ReactNode } from 'react'
import './instrument.css'

// The app's Instrument parts as small React components, for the site's demos. Each one mirrors the part of the same
// name in Sources/Dashbar/Instrument.swift and emits only the `in-` classes documented at the top of instrument.css.
// They take plain values and hold no state: a demo's script decides what they show.

export type Tool = 'claude' | 'codex' | 'google' | 'opencode' | 'copilot' | 'server'

/* ---------- Glyphs ---------- */

/** A tool's glyph, 12 square, in its colour (as `ToolGlyph`): drawn after the SF Symbols the app uses. */
export function Glyph({ tool, size = 12 }: { tool: Tool; size?: number }) {
  const common = { className: 'in-glyph', 'data-tool': tool, width: size, height: size, viewBox: '0 0 12 12', 'aria-hidden': true, fill: 'none', stroke: 'currentColor', strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const }
  switch (tool) {
    case 'claude': // asterisk
      return <svg {...common} strokeWidth={1.6}><path d="M6 0.8v10.4M1.5 3.4l9 5.2M1.5 8.6l9-5.2" /></svg>
    case 'codex': // chevron.left.forwardslash.chevron.right
      return <svg {...common} strokeWidth={1.35}><path d="M3.3 3.2 0.9 6l2.4 2.8M8.7 3.2 11.1 6 8.7 8.8M7 2.2 5 9.8" /></svg>
    case 'google': // sparkle
      return <svg {...common} stroke="none" fill="currentColor"><path d="M6 0.5C6.5 3.6 8.4 5.5 11.5 6 8.4 6.5 6.5 8.4 6 11.5 5.5 8.4 3.6 6.5 0.5 6 3.6 5.5 5.5 3.6 6 0.5Z" /></svg>
    case 'opencode': // square.dashed.inset.filled
      return <svg {...common} strokeWidth={1.1}><rect x="1" y="1" width="10" height="10" rx="2" strokeDasharray="2 1.6" /><rect x="3.5" y="3.5" width="5" height="5" rx="0.8" fill="currentColor" stroke="none" /></svg>
    case 'copilot': // eyeglasses
      return <svg {...common} strokeWidth={1.1}><circle cx="3.2" cy="7" r="2.3" /><circle cx="8.8" cy="7" r="2.3" /><path d="M5.5 7h1M0.9 6.4 1.6 3M11.1 6.4 10.4 3" /></svg>
    case 'server': // server.rack
      return <svg {...common} strokeWidth={1.05}><rect x="0.8" y="1.6" width="10.4" height="8.8" rx="1.4" /><path d="M0.8 4.53h10.4M0.8 7.47h10.4" /><path d="M2.6 3.07h.01M2.6 6h.01M2.6 8.93h.01" strokeWidth={1.3} /></svg>
  }
}

/** A row's or heading's chevron, 8 pt, tertiary; turned down while open. */
export function Chevron({ open }: { open?: boolean }) {
  return (
    <svg className="in-chev" data-open={open || undefined} viewBox="0 0 8 8" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth={1.4} strokeLinecap="round" strokeLinejoin="round">
      <path d="M2.8 1.2 5.6 4 2.8 6.8" />
    </svg>
  )
}

export function Hairline({ strong }: { strong?: boolean }) {
  return <div className="in-hair" data-strong={strong || undefined} />
}

/* ---------- Readout ---------- */

export type Cell = { label: string; value: ReactNode; unit?: string; tool?: Tool; link?: boolean }
export type Figure = { value: string; dim?: string; unit?: string; caption: string; lead?: string; tone?: 'working' | 'needs' }

/** The top of every tab (`ReadoutView`): two lines beside one large figure, then up to four cells. Follow it with a
 *  `<Hairline />`, as `RulesReadout` does. */
export function Readout({ line1, line2, figure, cells, children }: { line1: string; line2?: string; figure: Figure; cells?: Cell[]; children?: ReactNode }) {
  return (
    <div className="in-readout">
      <div className="in-readout-top">
        <p className="in-say"><span>{line1}</span>{line2 && <span className="in-say-2">{line2}</span>}</p>
        <div className="in-figure" data-tone={figure.tone}>
          <span className="in-figure-value">
            {figure.value}
            {figure.dim && <span className="in-figure-dim">{figure.dim}</span>}
            {figure.unit && <span className="in-figure-unit">{figure.unit}</span>}
          </span>
          <span className="in-figure-caption">{figure.lead && <b>{figure.lead}</b>}{figure.caption}</span>
        </div>
      </div>
      {children}
      {cells && cells.length > 0 && (
        <div className="in-cells">
          {cells.map((c) => (
            <div key={c.label} className="in-cell">
              <span className="in-cell-label">{c.label}</span>
              <span className="in-cell-value" data-link={c.link || undefined}>
                {c.tool && <Glyph tool={c.tool} size={11} />}
                {c.value}
                {c.unit && <span className="in-cell-unit">{c.unit}</span>}
              </span>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

/* ---------- Group heading and row ---------- */

/** "Working 1 … running for" (`GroupHeading`). `rule`: the hairline above it, for every group but the first. */
export function GroupHeading({ title, count, tone, column, rule }: { title: string; count?: number; tone?: 'needs' | 'working'; column?: ReactNode; rule?: boolean }) {
  return (
    <div className="in-group-h" data-rule={rule || undefined}>
      <span className="in-group-title" data-tone={tone}>{title}</span>
      {count !== undefined && <span className="in-group-count">{count}</span>}
      {column && <span className="in-group-col">{column}</span>}
    </div>
  )
}

export type Caption = { text: string; plus?: string; tail?: string; mono?: boolean }

/** The table row (`InstrumentRow`): number · glyph · title (inline words, ports, chevron) · value, a caption under the
 *  title in the two-line form; `compact` is the one-line form. `below` sits under it, indented to the glyph column. */
export function Row({ n, tool, title, inline, ports, caption, value, chevron = true, open, compact, below, className, target }: {
  n?: number; tool?: Tool; title: string; inline?: string; ports?: number[]; caption?: Caption; value?: string
  chevron?: boolean; open?: boolean; compact?: boolean; below?: ReactNode; className?: string; target?: string
}) {
  return (
    <div className={className ? `in-row ${className}` : 'in-row'} data-compact={compact || undefined} data-target={target}>
      <div className="in-row-main">
        <span className="in-row-n">{n !== undefined ? String(n).padStart(2, '0') : ''}</span>
        <span className="in-row-glyph">{tool && <Glyph tool={tool} />}</span>
        <div className="in-row-body">
          <div className="in-row-top">
            <div className="in-row-line">
              <span className="in-row-title">{title}</span>
              {inline && <span className="in-row-inline">{inline}</span>}
              {ports && ports.length > 0 && <span className="in-ports">{ports.map((p) => <span key={p} className="in-port">:{p}</span>)}</span>}
              {chevron && <Chevron open={open} />}
            </div>
            <span className="in-row-value">{value}</span>
          </div>
          {caption && (
            <div className="in-row-caption" data-mono={caption.mono || undefined}>
              <span>{caption.text}</span>
              {caption.plus && <span className="in-plus">{caption.plus}</span>}
              {caption.tail && <span className="in-tail">{caption.tail}</span>}
            </div>
          )}
        </div>
      </div>
      {below && <div className="in-row-below">{below}</div>}
    </div>
  )
}

/* ---------- Runway ---------- */

export type RunwayState = { kind: 'onCourse' } | { kind: 'runsOutEarly'; at: number } | { kind: 'tooEarly' } | { kind: 'usedUp'; since: number }

export type RunwaySpec = {
  /** The used line, oldest first: [elapsed, used], both 0…1. The last point is now. */
  points: [number, number][]
  /** Where now is in the window (0…1). */
  now: number
  /** Used at the reset at this pace (may pass 1); left out, no forecast. */
  forecast?: number
  state?: RunwayState
  /** Day boundaries (weekly limits), as fractions of the window. */
  dayTicks?: number[]
  /** Today's span, shaded (Usage's weekly runways). */
  today?: [number, number]
}

/** The drawing alone (`Runway`), 20 tall by default, at `width` points: never stretched, so dashes and dots keep
 *  their size. No words inside it. */
export function Runway({ spec, tool, width = 388, height = 20 }: { spec: RunwaySpec; tool: Tool; width?: number; height?: number }) {
  const id = useId().replace(/:/g, '')
  const color = `var(--in-${tool === 'server' || tool === 'opencode' || tool === 'copilot' ? 'other' : tool})`
  const w = width, h = height
  const clamp = (f: number) => Math.min(Math.max(f, 0), 1)
  const x = (f: number) => clamp(f) * w
  const y = (p: number) => h - 1 - clamp(p) * (h - 3 - 1)
  const top = y(1)
  const used = spec.points.length ? spec.points[spec.points.length - 1][1] : 0
  const xn = x(spec.now)
  const state = spec.state ?? { kind: 'onCourse' }
  const path = spec.points.map(([e, u], i) => `${i ? 'L' : 'M'}${x(e).toFixed(2)} ${y(u).toFixed(2)}`).join(' ')
  const hatch = (from: number) => <rect x={from} y={top} width={Math.max(0, w - from)} height={h - 1 - top} fill={`url(#${id})`} />
  return (
    <svg className="in-runway-plot" width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ width: w }} aria-hidden="true">
      <defs>
        <pattern id={id} width="4" height="4" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
          <line x1="0" y1="0" x2="0" y2="4" stroke="var(--in-hatch-red)" strokeWidth="1" />
        </pattern>
      </defs>
      {spec.today && <rect x={x(spec.today[0])} y={0} width={x(spec.today[1]) - x(spec.today[0])} height={h - 1} fill="var(--in-inset)" />}
      <line x1={0} x2={w} y1={top + 0.5} y2={top + 0.5} stroke="var(--in-text3)" strokeWidth={1} strokeDasharray="1 3" />
      <line x1={0} x2={w} y1={h - 0.5} y2={h - 0.5} stroke="var(--in-hair-strong)" strokeWidth={1} />
      {(spec.dayTicks ?? []).filter((d) => d > 0 && d < 1).map((d) => (
        <line key={d} x1={x(d)} x2={x(d)} y1={h - 5} y2={h} stroke="var(--in-hair-strong)" strokeWidth={1} />
      ))}
      {spec.points.length > 1 && (
        <path className="in-rw-used" d={path} fill="none" stroke={color} strokeWidth={1.5} strokeLinecap="round" strokeLinejoin="round" pathLength={1} strokeDasharray="1 1" />
      )}
      <g className="in-rw-late">
        {state.kind === 'usedUp' && (
          <>
            {hatch(x(state.since))}
            <line x1={x(state.since)} x2={xn} y1={top} y2={top} stroke="var(--in-red)" strokeWidth={1.5} strokeLinecap="round" />
          </>
        )}
        {state.kind === 'runsOutEarly' && (() => {
          const xo = Math.min(x(state.at), w - 0.75)
          return (
            <>
              {xo < w - 1.5 && hatch(xo)}
              <line x1={xn} y1={y(used)} x2={xo} y2={top} stroke={color} strokeWidth={1.5} strokeDasharray="3 3" />
              <line x1={xo} x2={xo} y1={0} y2={h} stroke="var(--in-red)" strokeWidth={1.5} strokeLinecap="round" />
            </>
          )
        })()}
        {state.kind === 'onCourse' && spec.forecast !== undefined && (
          <>
            <line x1={xn} y1={y(used)} x2={w - 1} y2={y(spec.forecast)} stroke={color} strokeWidth={1.5} strokeDasharray="3 3" />
            <line x1={w - 0.75} x2={w - 0.75} y1={y(spec.forecast) - 4} y2={y(spec.forecast) + 4} stroke={color} strokeWidth={1.5} strokeLinecap="round" />
          </>
        )}
        <line x1={xn} x2={xn} y1={0} y2={h} stroke="var(--in-now-line)" strokeWidth={1} />
        <circle cx={xn} cy={y(used)} r={2.5} fill={state.kind === 'usedUp' ? 'var(--in-red)' : color} />
      </g>
    </svg>
  )
}

export type Verdict = { lead: string; rest?: string; reset?: string }

/** A whole runway (`RunwayBlock`): the title row, the drawing and the verdict in words under it. `drawn` false hides
 *  the used line, dot and forecast, so a demo can draw them in. */
export function RunwayBlock({ tool, name, window, used, spec, verdict, tone, drawn = true, width, usedSlot }: {
  tool?: Tool; name?: string; window: string; used: number; spec: RunwaySpec; verdict: Verdict
  tone?: 'warn' | 'bad' | 'stale'; drawn?: boolean; width?: number; usedSlot?: ReactNode
}) {
  return (
    <div className="in-runway" data-tone={tone} data-drawn={String(drawn)}>
      <div className="in-runway-title">
        <span className="in-runway-name">
          {tool && name && <Glyph tool={tool} />}
          {name && <span>{name}</span>}
          <span className="in-runway-window" data-alone={!name || undefined}>{window}</span>
        </span>
        <span className="in-runway-used"><b>{usedSlot ?? `${used}%`}</b> used</span>
      </div>
      <Runway spec={spec} tool={tool ?? 'server'} width={width} />
      <div className="in-runway-verdict">
        <span><b>{verdict.lead}</b>{verdict.rest}</span>
        {verdict.reset && <span className="in-runway-reset">{verdict.reset}</span>}
      </div>
    </div>
  )
}

/* ---------- Pills, key hints ---------- */

export function Pill({ title, keyGlyph, style = 'outline' }: { title: string; keyGlyph?: string; style?: 'filled' | 'outline' | 'text' | 'danger' }) {
  return <span className="in-pill" data-style={style}>{title}{keyGlyph && <span className="in-pill-key">{keyGlyph}</span>}</span>
}

/** The footer's key hints: "↑↓ select", "⏎ open", "1–5 tabs", "⌘K filter". */
export function KeyHints({ hints }: { hints: [string, string][] }) {
  return (
    <div className="in-keys">
      {hints.map(([k, w]) => <span key={k + w} className="in-key"><b>{k}</b>{w}</span>)}
    </div>
  )
}

/* ---------- Header and tab bar ---------- */

/** The tab bar: five words, each with its number, spread over a hairline; the selected one underlined. `targets`
 *  names each tab for a Stage script's cursor. */
export function TabBar({ tabs, on, targets }: { tabs: string[]; on: number; targets?: string[] }) {
  return (
    <div className="in-tabs">
      {tabs.map((t, i) => (
        <span key={t} className="in-tab" data-on={i === on || undefined} data-target={targets?.[i]}>
          <span className="in-tab-word">{t}</span>
          <span className="in-tab-n">{i + 1}</span>
        </span>
      ))}
    </div>
  )
}

export const PANEL_TABS = ['Overview', 'Usage', 'Servers', 'System', 'Clean-up']
