import { useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import './instrument.css'

// The app's Instrument parts as small React components, for the site's demos. Each one mirrors the part of the same
// name in Sources/Dashbar/Instrument.swift and emits only the `in-` classes documented at the top of instrument.css.
// They take plain values and hold no state: a demo's script decides what they show.

export type Tool = 'claude' | 'codex' | 'google' | 'opencode' | 'copilot' | 'server'

/* ---------- Glyphs ---------- */

/** A tool's glyph, 12 square, in its colour (as `ToolGlyph`): the tools' own marks, from the same paths as
 *  Sources/Dashbar/ToolMarks.swift, each viewBox fitted to the mark's outline as `ToolMarkView` does; servers keep
 *  the SF Symbol drawing. */
export function Glyph({ tool, size = 12 }: { tool: Tool; size?: number }) {
  const common = { className: 'in-glyph', 'data-tool': tool, width: size, height: size, viewBox: '0 0 12 12', 'aria-hidden': true, fill: 'none', stroke: 'currentColor', strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const }
  const mark = { className: 'in-glyph', 'data-tool': tool, width: size, height: size, 'aria-hidden': true, fill: 'currentColor' }
  switch (tool) {
    case 'claude':
      return <svg {...mark} viewBox="0 0 24 24"><path d="m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z" /></svg>
    case 'codex':
      return <svg {...mark} viewBox="105.31 105.31 400.38 400.38"><path d="M252.794 108.802C289.191 99.0484 326.265 110.305 351.148 135.135C385.113 126.072 422.85 134.862 449.492 161.505C476.136 188.149 484.925 225.888 475.862 259.85V259.854C500.696 284.735 511.95 321.81 502.198 358.207C492.447 394.602 464.161 421.084 430.215 430.217C421.083 464.162 394.603 492.448 358.206 502.199C321.812 511.951 284.734 500.693 259.852 475.864C225.887 484.927 188.15 476.137 161.507 449.495C134.864 422.851 126.073 385.111 135.136 351.149C110.304 326.266 99.0496 289.192 108.801 252.795C118.552 216.4 146.84 189.918 180.784 180.785C189.917 146.841 216.396 118.553 252.794 108.802ZM374.292 407.145C374.292 411.271 372.092 415.086 368.517 417.148L283.723 466.102C302.487 480.585 327.555 486.459 352.217 479.852C386.997 470.532 410.068 439.312 410.555 405.006V317.717C410.555 315.08 409.125 312.621 406.843 311.303L374.292 292.509V407.145ZM251.868 415.897C248.296 417.959 243.893 417.959 240.317 415.897L155.526 366.942C152.366 390.436 159.811 415.08 177.866 433.136H177.863C203.325 458.594 241.896 462.962 271.85 446.232L347.449 402.586C349.735 401.268 351.148 398.8 351.148 396.163V358.579L251.868 415.897ZM368.602 220.628C366.319 219.309 363.474 219.318 361.191 220.637L328.641 239.431L427.921 296.749C431.496 298.811 433.697 302.627 433.697 306.752V404.661C455.622 395.654 473.244 376.881 479.851 352.218C489.169 317.442 473.668 281.85 444.201 264.274L368.602 220.628ZM177.303 206.34C155.377 215.348 137.756 234.122 131.148 258.783C121.832 293.561 137.331 329.153 166.799 346.727L242.398 390.373C244.68 391.692 247.525 391.684 249.807 390.366L282.357 371.572L183.078 314.253C179.504 312.189 177.303 308.375 177.303 304.251V206.34ZM259.849 279.145V331.858L305.5 358.213L351.15 331.858V279.145L305.5 252.789L259.849 279.145ZM327.276 144.9C308.512 130.418 283.445 124.543 258.782 131.15C224.002 140.471 200.931 171.691 200.445 205.995V293.286C200.445 295.923 201.875 298.381 204.158 299.7L236.707 318.493V203.856C236.707 199.731 238.909 195.916 242.483 193.853L327.276 144.9ZM433.137 177.867C407.675 152.407 369.103 148.038 339.149 164.769L263.55 208.415C261.265 209.734 259.852 212.202 259.852 214.838V252.423L359.132 195.105C362.703 193.041 367.108 193.041 370.682 195.105L455.473 244.06C458.635 220.567 451.189 195.922 433.135 177.867H433.137Z" fillRule="evenodd" /></svg>
    case 'google':
      return <svg {...mark} viewBox="22.5 22.84 134.32 134.32"><path d="M144.248 149.062C151.748 154.688 162.998 150.938 152.685 140.625C121.748 110.625 128.31 28.125 89.8727 28.125C51.4352 28.125 57.9977 110.625 27.0602 140.625C15.8102 151.875 27.9977 154.688 35.4977 149.062C64.5602 129.375 62.6852 94.6875 89.8727 94.6875C117.06 94.6875 115.185 129.375 144.248 149.062Z" /></svg>
    case 'opencode':
      return <svg {...mark} viewBox="-30 0 300 300"><path d="M180 240H60V120H180V240Z" opacity={0.28} /><path d="M180 60H60V240H180V60ZM240 300H0V0H240V300Z" /></svg>
    case 'copilot':
      return <svg {...mark} viewBox="0 0 24 24"><path d="M23.922 16.997C23.061 18.492 18.063 22.02 12 22.02 5.937 22.02.939 18.492.078 16.997A.641.641 0 0 1 0 16.741v-2.869a.883.883 0 0 1 .053-.22c.372-.935 1.347-2.292 2.605-2.656.167-.429.414-1.055.644-1.517a10.098 10.098 0 0 1-.052-1.086c0-1.331.282-2.499 1.132-3.368.397-.406.89-.717 1.474-.952C7.255 2.937 9.248 1.98 11.978 1.98c2.731 0 4.767.957 6.166 2.093.584.235 1.077.546 1.474.952.85.869 1.132 2.037 1.132 3.368 0 .368-.014.733-.052 1.086.23.462.477 1.088.644 1.517 1.258.364 2.233 1.721 2.605 2.656a.841.841 0 0 1 .053.22v2.869a.641.641 0 0 1-.078.256Zm-11.75-5.992h-.344a4.359 4.359 0 0 1-.355.508c-.77.947-1.918 1.492-3.508 1.492-1.725 0-2.989-.359-3.782-1.259a2.137 2.137 0 0 1-.085-.104L4 11.746v6.585c1.435.779 4.514 2.179 8 2.179 3.486 0 6.565-1.4 8-2.179v-6.585l-.098-.104s-.033.045-.085.104c-.793.9-2.057 1.259-3.782 1.259-1.59 0-2.738-.545-3.508-1.492a4.359 4.359 0 0 1-.355-.508Zm2.328 3.25c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm-5 0c.549 0 1 .451 1 1v2c0 .549-.451 1-1 1-.549 0-1-.451-1-1v-2c0-.549.451-1 1-1Zm3.313-6.185c.136 1.057.403 1.913.878 2.497.442.544 1.134.938 2.344.938 1.573 0 2.292-.337 2.657-.751.384-.435.558-1.15.558-2.361 0-1.14-.243-1.847-.705-2.319-.477-.488-1.319-.862-2.824-1.025-1.487-.161-2.192.138-2.533.529-.269.307-.437.808-.438 1.578v.021c0 .265.021.562.063.893Zm-1.626 0c.042-.331.063-.628.063-.894v-.02c-.001-.77-.169-1.271-.438-1.578-.341-.391-1.046-.69-2.533-.529-1.505.163-2.347.537-2.824 1.025-.462.472-.705 1.179-.705 2.319 0 1.211.175 1.926.558 2.361.365.414 1.084.751 2.657.751 1.21 0 1.902-.394 2.344-.938.475-.584.742-1.44.878-2.497Z" /></svg>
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
/** A percent sign sits tight against its figure ("55%"), as in the app's `UnitGap`; a word or a quantity's symbol keeps
 *  a small gap ("3 running", "7.0 GB"). */
export const tightUnit = (unit: string) => unit.trim().startsWith('%')

export function Readout({ line1, line2, figure, cells, children }: { line1: string; line2?: string; figure: Figure; cells?: Cell[]; children?: ReactNode }) {
  return (
    <div className="in-readout">
      <div className="in-readout-top">
        <p className="in-say"><span>{line1}</span>{line2 && <span className="in-say-2">{line2}</span>}</p>
        <div className="in-figure" data-tone={figure.tone}>
          <span className="in-figure-value">
            {figure.value}
            {figure.dim && <span className="in-figure-dim">{figure.dim}</span>}
            {figure.unit && <span className="in-figure-unit" data-tight={tightUnit(figure.unit) || undefined}>{figure.unit}</span>}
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
                {c.unit && <span className="in-cell-unit" data-tight={tightUnit(c.unit) || undefined}>{c.unit}</span>}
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
 *  their size. The only word is "100%" at the dotted line's left end, as the app's panel runway names it (so the
 *  height reads as the share used, not a progress bar); the dotted line starts after it. */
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
  // "100%" at 9.5 (`T.Font.axis`), centred on the dotted line but kept inside the top; the line starts 4
  // (`T.Runway.scaleGap`) after the word, measured once it has drawn (21 until then).
  const scaleRef = useRef<SVGTextElement>(null)
  const [scaleW, setScaleW] = useState(21)
  useLayoutEffect(() => {
    const len = scaleRef.current?.getComputedTextLength()
    if (len && Math.abs(len - scaleW) > 0.1) setScaleW(len)
  }, [scaleW])
  const scaleMid = Math.max(top + 0.5, (9.5 * 1.2) / 2)
  const hatch = (from: number) => <rect x={from} y={top} width={Math.max(0, w - from)} height={h - 1 - top} fill={`url(#${id})`} />
  return (
    <svg className="in-runway-plot" width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ width: w }} aria-hidden="true">
      <defs>
        <pattern id={id} width="4" height="4" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
          <line x1="0" y1="0" x2="0" y2="4" stroke="var(--in-hatch-red)" strokeWidth="1" />
        </pattern>
      </defs>
      {spec.today && <rect x={x(spec.today[0])} y={0} width={x(spec.today[1]) - x(spec.today[0])} height={h - 1} fill="var(--in-inset)" />}
      <text ref={scaleRef} className="in-runway-scale" x={0} y={scaleMid} dominantBaseline="central">100%</text>
      <line x1={scaleW + 4} x2={w} y1={top + 0.5} y2={top + 0.5} stroke="var(--in-text3)" strokeWidth={1} strokeDasharray="1 3" />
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

/* ============================================================================================================
   Window: the Dashbar window's own parts (UI.Instrument.Window and .Page in DesignTokens.swift; Trace, TraceBand,
   WindowColumnHeader and WindowActionPill in Instrument.swift and WorkspaceDetail.swift). Classes in the "Window"
   section of instrument.css.
   ============================================================================================================ */

/** The traffic lights of a window that isn't key (grey, as the app's own captures show them). */
export function TrafficLights() {
  return <span className="in-lights"><i /><i /><i /></span>
}

/** The brand mark (`BrandMarkView`): an arc over a bar, drawn flat. */
export function BrandMark({ size = 14 }: { size?: number }) {
  const s = size
  const track = { x: s * 0.1, y: s * 0.7, w: s * 0.8, h: s * 0.24 }
  const inset = track.h * 0.15
  const inner = { x: track.x + inset, y: track.y + inset, w: track.w - 2 * inset, h: track.h - 2 * inset }
  const fill = Math.max(inner.h, inner.w * 0.66)
  const r = s * 0.35, cx = s * 0.5, cy = s * 0.56
  return (
    <svg className="in-brandmark" width={s} height={s} viewBox={`0 0 ${s} ${s}`} aria-hidden="true">
      <path d={`M${cx - r} ${cy} A${r} ${r} 0 0 1 ${cx + r} ${cy}`} fill="none" stroke="#1aa6bf" strokeWidth={Math.max(1.5, s * 0.085)} strokeLinecap="round" />
      <rect x={track.x} y={track.y} width={track.w} height={track.h} rx={track.h / 2} fill="currentColor" opacity={0.14} />
      <rect x={inner.x} y={inner.y} width={fill} height={inner.h} rx={inner.h / 2} fill="#1aa6bf" />
      <rect x={inner.x + fill * 0.62} y={inner.y} width={fill * 0.38} height={inner.h} rx={inner.h / 2} fill="#f97316" />
    </svg>
  )
}

/** Recent samples as a line (`Trace`), oldest first: scaled to `range` (default the samples' own), a dot on the latest
 *  value and, with `baseline`, a hairline under it. Drawn at `width` × `height` points, never stretched. `drawn` false
 *  hides the line and dot so a demo can draw them in. */
export function Trace({ values, width, height, range, endDot, baseline, drawn = true, className }: {
  values: number[]; width: number; height: number; range?: [number, number]; endDot?: boolean; baseline?: boolean; drawn?: boolean
  /** Added to `in-trace` (the System tab's metric rows pass `in-metric-viz`). */
  className?: string
}) {
  const lo = range ? range[0] : Math.min(...values)
  const hi = range ? range[1] : Math.max(...values)
  const span = Math.max(hi - lo, Number.EPSILON)
  const inset = endDot ? 2.5 : 0.75
  const pts = values.map((v, i): [number, number] => [
    (i / (values.length - 1)) * width,
    inset + (1 - (Math.min(Math.max(v, lo), hi) - lo) / span) * (height - 2 * inset),
  ])
  const d = pts.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(2)} ${y.toFixed(2)}`).join(' ')
  const [ex, ey] = pts[pts.length - 1]
  return (
    <svg className={className ? `in-trace ${className}` : 'in-trace'} data-drawn={String(drawn)} width={width} height={height} viewBox={`0 0 ${width} ${height}`} style={{ width }} aria-hidden="true">
      {baseline && <line x1={0} x2={width} y1={height + 0.5} y2={height + 0.5} stroke="var(--in-hair)" strokeWidth={1} />}
      <path className="in-trace-line" d={d} pathLength={1} strokeDasharray="1 1" />
      {endDot && <circle className="in-trace-dot" cx={ex} cy={ey} r={2.5} />}
    </svg>
  )
}

/** A trace as a readout band (`TraceBand`, 27 tall): "CPU, 2 min ago" … "now" above the line. Pass it to `<Readout>`
 *  as its child, so it sits between the sentence and the cells. */
export function TraceBand({ values, width, start, end = 'now', drawn, range }: {
  values: number[]; width: number; start: string; end?: string; drawn?: boolean
  /** The scale (`TraceBand.range`), by default 0 to the highest sample. The System tab's CPU uses 0…100. */
  range?: [number, number]
}) {
  return (
    <div className="in-band">
      <div className="in-band-tags"><span>{start}</span><span>{end}</span></div>
      <Trace values={values} width={width} height={16} range={range ?? [0, Math.max(...values, 0.02)]} endDot baseline drawn={drawn} />
    </div>
  )
}

/** The workspace page's action pill (`WindowActionPill`): a 12 pt glyph and a word, secondary; blue when it opens a
 *  page in the browser. */
export function ActionPill({ icon, title, link, className }: { icon: ReactNode; title: string; link?: boolean; className?: string }) {
  return <span className={className ? `in-action ${className}` : 'in-action'} data-link={link || undefined}>{icon}{title}</span>
}

/** A level line: a 2 pt fill of `fraction` on a 2 pt track (a session's context), or on a 1 pt hairline with `thin`
 *  (Processes' CPU). */
export function LevelLine({ fraction, width, thin }: { fraction: number; width: number; thin?: boolean }) {
  return <span className="in-level" data-thin={thin || undefined} style={{ width }}><i style={{ width: `${Math.min(Math.max(fraction, 0), 1) * 100}%` }} /></span>
}

/* ============================================================================================================
   Feature parts: what the feature demos (FeatureDemos.tsx) need beyond the hero's parts. Each mirrors the part of
   the same name in Sources/Dashbar and emits the classes under FEATURE PARTS at the top of instrument.css.
   ============================================================================================================ */

/** The readout's band while a prompt waits (`CountdownRuler`): "asked" at the left, the end at the right, 60 ticks
 *  (a major every 10), the elapsed part hatched and an amber playhead labelled "now". `width` is the band's width. */
export function CountdownRuler({ waited, total, endLabel, width = 388 }: { waited: number; total: number; endLabel: string; width?: number }) {
  const id = useId().replace(/:/g, '')
  const w = width
  const H = 16 // the drawing under the 11-pt tags
  const h = H - 2
  const px = Math.min(1, Math.max(0, waited / total)) * w
  const ticks = Array.from({ length: 61 }, (_, i) => i)
  return (
    <div className="in-band" data-ruler="">
      <div className="in-band-tags">
        <span>asked</span>
        <span className="in-band-now" style={{ left: Math.min(Math.max(px, 10), w - 10) }}>now</span>
        <span>{endLabel}</span>
      </div>
      <svg width={w} height={H} viewBox={`0 0 ${w} ${H}`} aria-hidden="true">
        <defs>
          <pattern id={id} width="4" height="4" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
            <line x1="0" y1="0" x2="0" y2="4" stroke="var(--in-hatch)" strokeWidth="1" />
          </pattern>
        </defs>
        <rect x={0} y={0} width={px} height={h} fill={`url(#${id})`} style={{ transition: 'width 0.9s linear' }} />
        {ticks.map((i) => {
          const x = Math.min(w - 0.5, Math.max(0.5, (i / 60) * w))
          const major = i % 10 === 0
          return <line key={i} x1={x} x2={x} y1={h - (major ? 9 : 4)} y2={h} stroke="var(--in-tick)" strokeOpacity={major ? 1 : 0.6} strokeWidth={1} />
        })}
        <line x1={0} x2={w} y1={h + 0.5} y2={h + 0.5} stroke="var(--in-hair)" strokeWidth={1} />
        <rect x={px - 1} y={-1} width={2} height={h + 1} rx={1} fill="var(--in-amber)" style={{ transition: 'x 0.9s linear' }} />
      </svg>
    </div>
  )
}

/** A share as a line: the System tab's own level line (PanelSystem.swift's private `LevelLine`, not the window's
 *  context line above): the strong hairline track, the share drawn over it in secondary, centred in a 64 × 18 box. */
export function ShareLine({ fraction, width = 64, height = 18, className }: { fraction: number; width?: number; height?: number; className?: string }) {
  const y = height / 2
  return (
    <svg className={className} width={width} height={height} viewBox={`0 0 ${width} ${height}`} aria-hidden="true">
      <line x1={0} x2={width} y1={y} y2={y} stroke="var(--in-hair-strong)" strokeWidth={1} />
      <line x1={0.75} x2={Math.max(0.75, fraction * width)} y1={y} y2={y} stroke="var(--in-text2)" strokeWidth={1.5} strokeLinecap="round" />
    </svg>
  )
}

/** A permission prompt under its row (`OverviewPromptBlock`, the panel's form): the command in SF Mono over its reason
 *  on the inset fill, then Allow once (filled), Deny and, on the right, Open session. `allowTarget` names the Allow
 *  pill for a Stage script's cursor. */
export function PromptBlock({ command, reason, allowTarget }: { command: string; reason: string; allowTarget?: string }) {
  return (
    <div className="in-prompt">
      <div className="in-command">
        <span className="in-command-text">{command}</span>
        <span className="in-command-why">{reason}</span>
      </div>
      <div className="in-prompt-actions">
        <span className="in-pill" data-style="filled" data-target={allowTarget}>Allow once<span className="in-pill-key">⏎</span></span>
        <span className="in-pill" data-style="outline">Deny<span className="in-pill-key">⌫</span></span>
        <span className="in-spacer" />
        <span className="in-pill" data-style="text">Open session<span className="in-pill-key">⌘O</span></span>
      </div>
    </div>
  )
}

/** An open row's lines (`DetailLines`): 22 tall beside a tree line; the first `mono` of them in SF Mono. */
export function DetailLines({ lines, mono = 0 }: { lines: string[]; mono?: number }) {
  return (
    <div className="in-detail">
      {lines.map((l, i) => <div key={l} data-mono={i < mono || undefined}>{l}</div>)}
    </div>
  )
}

/** Clean-up's tick box: an outline, filled with a check when ticked. Neutral: ticking isn't a state colour. */
export function TickBox({ on }: { on: boolean }) {
  return (
    <span className="in-tickbox" data-on={on || undefined}>
      <svg viewBox="0 0 8 8" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth={1.6} strokeLinecap="round" strokeLinejoin="round"><path d="M1.4 4.2 3.2 6 6.6 2" /></svg>
    </span>
  )
}

/** The table row (`InstrumentRow`) with what the hero's `Row` leaves out: any glyph (a tick box), the fill of an open or
 *  hovered row (`hl`), and quick actions in the value's place. Same classes as `Row`. */
export function RichRow({ n, glyph, title, inline, ports, caption, value, chevron = true, open, hl, actions, compact, below, target }: {
  n?: number; glyph?: ReactNode; title: string; inline?: string; ports?: number[]; caption?: Caption; value?: string
  chevron?: boolean; open?: boolean; hl?: boolean; actions?: ReactNode; compact?: boolean; below?: ReactNode; target?: string
}) {
  return (
    <div className="in-row" data-compact={compact || undefined} data-hl={hl || undefined}>
      <div className="in-row-main" data-target={target}>
        <span className="in-row-n">{n !== undefined ? String(n).padStart(2, '0') : ''}</span>
        <span className="in-row-glyph">{glyph}</span>
        <div className="in-row-body">
          <div className="in-row-top">
            <div className="in-row-line">
              <span className="in-row-title">{title}</span>
              {inline && <span className="in-row-inline">{inline}</span>}
              {ports && ports.length > 0 && <span className="in-ports">{ports.map((p) => <span key={p} className="in-port">:{p}</span>)}</span>}
              {chevron && <Chevron open={open} />}
            </div>
            {actions ? <span className="in-row-actions">{actions}</span> : <span className="in-row-value">{value}</span>}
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

/** The System tab's metric row: name (and a quiet note) over a caption, a 64 × 18 drawing, the figure and its unit
 *  over a word. */
export function MetricRow({ title, inline, caption, viz, value, unit, sub }: {
  title: string; inline?: string; caption: string; viz?: ReactNode; value: string; unit?: string; sub?: string
}) {
  return (
    <div className="in-metric">
      <div className="in-metric-text">
        <div className="in-metric-name"><span className="in-metric-title">{title}</span>{inline && <span className="in-metric-inline">{inline}</span>}</div>
        <div className="in-metric-cap">{caption}</div>
      </div>
      {viz}
      <div className="in-metric-end">
        <span className="in-metric-fig">{value}{unit && <small data-tight={tightUnit(unit) || undefined}>{unit}</small>}</span>
        <span className="in-metric-sub">{sub}</span>
      </div>
    </div>
  )
}

/** Tokens by hour over the last 24 hours (`UsageHourStrip`): 24 slots, bars 8 wide, the current hour in Claude's
 *  colour, an empty hour left blank; `labels` maps a slot to its label ("now" last). `flat` draws them at nothing so
 *  a demo can raise them. */
export function HourStrip({ bars, labels, width = 388, flat }: { bars: number[]; labels: Record<number, string>; width?: number; flat?: boolean }) {
  const slot = width / bars.length
  const peak = Math.max(...bars) || 1
  return (
    <>
      <div className="in-strip" data-flat={flat || undefined}>
        {bars.map((v, i) => v > 0 && (
          <i key={i} data-now={i === bars.length - 1 || undefined}
            style={{ left: (i + 0.5) * slot, height: (v / peak) * 27, transitionDelay: `${(i - (bars.length - 8)) * 40}ms` }} />
        ))}
      </div>
      <div className="in-strip-labels">
        {Object.entries(labels).map(([i, l]) => (
          <span key={i} style={{ left: +i === bars.length - 1 ? width : (+i + 0.5) * slot }}>{l}</span>
        ))}
      </div>
    </>
  )
}
