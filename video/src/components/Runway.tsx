// A plan limit's runway, drawn as the app draws it (`Runway` in Sources/Dashbar/Instrument.swift; the site's port is
// site/src/demos/Instrument.tsx), at scene scale: every length of the app's 20-point drawing times K. No words inside
// the plot. The props say how far each part has drawn in, so a scene can animate them one after another.
import { useId } from "react";
import { C } from "../constants";

export type RunwaySpec = {
  /** The used line, oldest first: [elapsed, used], both 0…1. The last point is now. */
  points: [number, number][];
  /** Where now is in the window (0…1). */
  now: number;
  /** Used at the reset at this pace; for a limit on course. */
  forecast?: number;
  /** Where the forecast reaches 100%, for a limit that runs out before its reset. */
  runsOutAt?: number;
};

export type RunwayProgress = {
  used: number;     // 0…1, the used line drawing in from the left
  now: number;      // 0…1, the now marker landing (a spring: may pass 1)
  forecast: number; // 0…1, the dashed forecast extending to the reset or to 100%
  mark: number;     // 0…1, the red mark dropping, or the reset tick for a limit on course (a spring)
  hatch: number;    // 0…1, the red hatching filling from the mark to the reset
};

export const K = 4; // scene pixels per app point
const STROKE = 1.5 * K;

export const Runway = ({ spec, color, width, p }: { spec: RunwaySpec; color: string; width: number; p: RunwayProgress }) => {
  const id = useId().replace(/:/g, "");
  const w = width, h = 20 * K;
  const clamp = (v: number) => Math.min(Math.max(v, 0), 1);
  const x = (v: number) => clamp(v) * w;
  const y = (v: number) => h - K - clamp(v) * (h - 4 * K);
  const top = y(1);
  const used = spec.points[spec.points.length - 1][1];
  const xn = x(spec.now), yn = y(used);
  const path = spec.points.map(([e, u], i) => `${i ? "L" : "M"}${x(e).toFixed(2)} ${y(u).toFixed(2)}`).join(" ");
  const early = spec.runsOutAt !== undefined;
  const xEnd = early ? Math.min(x(spec.runsOutAt!), w - STROKE / 2) : w - STROKE / 2;
  const yEnd = early ? top : y(spec.forecast ?? used);
  const drop = (q: number) => `translateY(${(1 - q) * -9 * K}px)`;
  return (
    <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} style={{ display: "block", overflow: "visible" }}>
      <defs>
        <pattern id={`${id}-hatch`} width={4 * K} height={4 * K} patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
          <line x1="0" y1="0" x2="0" y2={4 * K} stroke={C.hatchRed} strokeWidth={K} />
        </pattern>
        <clipPath id={`${id}-fc`}><rect x={xn} y={-h} width={Math.max(0, (xEnd - xn) * clamp(p.forecast))} height={3 * h} /></clipPath>
        <clipPath id={`${id}-hc`}><rect x={xEnd} y={-h} width={Math.max(0, (w - xEnd) * clamp(p.hatch))} height={3 * h} /></clipPath>
      </defs>
      {/* The 100% line, dotted, and the baseline. */}
      <line x1={0} x2={w} y1={top + K / 2} y2={top + K / 2} stroke={C.faint} strokeWidth={K} strokeDasharray={`${K} ${3 * K}`} />
      <line x1={0} x2={w} y1={h - K / 2} y2={h - K / 2} stroke={C.hairStrong} strokeWidth={K} />
      {/* Use so far, drawing in from the left. */}
      <path d={path} fill="none" stroke={color} strokeWidth={STROKE} strokeLinecap="round" strokeLinejoin="round"
        pathLength={1} strokeDasharray="1 1" strokeDashoffset={1 - clamp(p.used)} style={{ opacity: p.used > 0 ? 1 : 0 }} />
      {/* Where it ends at this pace: dashed, to 100% (then a red mark and hatching to the reset) or to the reset. */}
      {early && w - xEnd > STROKE && <rect x={xEnd} y={top} width={w - xEnd} height={h - K - top} fill={`url(#${id}-hatch)`} clipPath={`url(#${id}-hc)`} />}
      <line x1={xn} y1={yn} x2={xEnd} y2={yEnd} stroke={color} strokeWidth={STROKE} strokeDasharray={`${3 * K} ${3 * K}`} clipPath={`url(#${id}-fc)`} />
      {early ? (
        <line x1={xEnd} x2={xEnd} y1={0} y2={h} stroke={C.red} strokeWidth={STROKE} strokeLinecap="round"
          style={{ opacity: clamp(p.mark * 2), transform: drop(p.mark) }} />
      ) : (
        <line x1={w - STROKE / 2} x2={w - STROKE / 2} y1={yEnd - 4 * K} y2={yEnd + 4 * K} stroke={color} strokeWidth={STROKE} strokeLinecap="round"
          style={{ opacity: clamp(p.mark * 2), transform: `scaleY(${Math.max(0, p.mark)})`, transformOrigin: `${w}px ${yEnd}px` }} />
      )}
      {/* Now: a hairline across the plot and a dot where use stands. */}
      <g style={{ opacity: clamp(p.now * 2), transform: drop(p.now) }}>
        <line x1={xn} x2={xn} y1={0} y2={h} stroke={C.nowLine} strokeWidth={K} />
      </g>
      <circle cx={xn} cy={yn} r={2.5 * K} fill={color} style={{ opacity: clamp(p.now * 3), transform: `scale(${Math.max(0, p.now)})`, transformOrigin: `${xn}px ${yn}px`, transformBox: "view-box" }} />
    </svg>
  );
};
