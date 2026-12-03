import { AbsoluteFill, interpolateColors, useCurrentFrame } from "remotion";
import { C, FONT } from "../constants";
import { Words } from "../components/Kit";
import { Runway, type RunwaySpec } from "../components/Runway";
import { EASE, SPRINGS, enter, pop, ramp, sceneExit } from "../utils/animations";

// Two runways from the demo with DASHBAR_DEMO_RUNS_OUT=early, as the Usage tab draws them (public/shots/usage-runs-out.png,
// from scripts/shots.sh). The points are the site's copy of the same demo (site/src/demos/FeatureDemos.tsx); every word
// and number is copied from that render. Its clock times are the render's: a new render moves them.
const CLAUDE: RunwaySpec = {
  points: [[0, 0.045], [0.064, 0.166], [0.126, 0.256], [0.25, 0.332], [0.312, 0.377], [0.405, 0.559], [0.466, 0.695], [0.528, 0.8], [0.56, 0.83], [0.6, 0.83]],
  now: 0.6, runsOutAt: 0.723,
};
const CODEX: RunwaySpec = {
  points: [[0, 0.02], [0.1, 0.08], [0.2, 0.14], [0.28, 0.19], [0.322, 0.21]],
  now: 0.322, forecast: 0.66,
};

type Row = {
  tool: "Claude" | "Codex"; window: string; used: number; spec: RunwaySpec; color: string; warn: boolean;
  lead: string; rest: string; reset: string; y: number;
  // Seconds into the scene: the row slides in, its use draws, then the forecast, the mark, the hatch and the words.
  delay: number; draw: number; drawDur: number; forecast: number; forecastDur: number; mark: number; hatch: number; verdict: number;
};

const ROWS: Row[] = [
  { tool: "Claude", window: "5-hour", used: 83, spec: CLAUDE, color: C.claude, warn: true,
    lead: "Runs out at 17:59", rest: " · 1h 22m before reset", reset: "resets 19:22 · in 1h 59m", y: 360,
    delay: 0.25, draw: 0.7, drawDur: 1.1, forecast: 1.95, forecastDur: 0.4, mark: 2.35, hatch: 2.45, verdict: 2.95 },
  { tool: "Codex", window: "5-hour", used: 21, spec: CODEX, color: C.codex, warn: false,
    lead: "On course", rest: " · about 66% at reset", reset: "resets 20:46 · in 3h 23m", y: 660,
    delay: 0.4, draw: 1.0, drawDur: 1.0, forecast: 2.2, forecastDur: 0.7, mark: 2.9, hatch: 99, verdict: 3.1 },
];
const X = 160, W = 1600;

const Glyph = ({ tool, color }: { tool: Row["tool"]; color: string }) => tool === "Claude"
  ? <svg width="40" height="40" viewBox="0 0 12 12" fill="none" stroke={color} strokeWidth="1.5" strokeLinecap="round">
      <path d="M6 0.8v10.4M1.5 3.4l9 5.2M1.5 8.6l9-5.2" />
    </svg>
  : <svg width="42" height="42" viewBox="0 0 12 12" fill="none" stroke={color} strokeWidth="1.2" strokeLinecap="round" strokeLinejoin="round">
      <path d="M3.3 3.2 0.9 6l2.4 2.8M8.7 3.2 11.1 6 8.7 8.8M7 2.2 5 9.8" />
    </svg>;

const RowView = ({ r }: { r: Row }) => {
  const f = useCurrentFrame();
  const used = ramp(f, r.draw, r.drawDur, 0, 1, EASE.glide);
  const now = pop(f, r.draw + r.drawDur - 0.05, SPRINGS.gentle);
  const forecast = ramp(f, r.forecast, r.forecastDur, 0, 1, EASE.glide);
  const mark = pop(f, r.mark, SPRINGS.gentle);
  const hatch = ramp(f, r.hatch, 0.4, 0, 1, EASE.glide);
  // The figure counts up with the line; for a limit running out it turns amber as the red mark lands, as the app shows it.
  const figure = interpolateColors(ramp(f, r.mark, 0.3, 0, r.warn ? 1 : 0), [0, 1], [C.primary, C.amber]);
  return (
    <div style={{ position: "absolute", left: X, top: r.y, width: W, fontFamily: FONT, ...enter(f, r.delay, { x: 140, y: 0, scale: 1, dur: 0.6 }) }}>
      <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
        <Glyph tool={r.tool} color={r.color} />
        <span style={{ fontSize: 46, fontWeight: 600, color: C.primary, letterSpacing: "-0.02em" }}>{r.tool}</span>
        <span style={{ fontSize: 46, fontWeight: 500, color: C.muted, letterSpacing: "-0.02em" }}>{r.window}</span>
        <span style={{ marginLeft: "auto", fontSize: 34, color: C.muted, wordSpacing: "0.1em" }}>
          <b style={{ fontSize: 46, fontWeight: 600, color: figure, fontVariantNumeric: "tabular-nums", letterSpacing: "-0.02em" }}>
            {Math.round(r.used * used)}%
          </b> used
        </span>
      </div>
      <div style={{ marginTop: 22 }}>
        <Runway spec={r.spec} color={r.color} width={W} p={{ used, now, forecast, mark, hatch }} />
      </div>
      <div style={{ marginTop: 22, display: "flex", alignItems: "baseline", fontSize: 34, wordSpacing: "0.1em", ...enter(f, r.verdict, { y: 14, blur: 8, scale: 1, dur: 0.45 }) }}>
        <span style={{ color: r.warn ? C.amber : C.muted }}>
          <b style={{ fontWeight: r.warn ? 600 : 500, color: r.warn ? C.amber : C.primary }}>{r.lead}</b>{r.rest}
        </span>
        <span style={{ marginLeft: "auto", color: C.faint, fontVariantNumeric: "tabular-nums" }}>{r.reset}</span>
      </div>
    </div>
  );
};

export const Limits = () => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={sceneExit(f, 5.0, 0.4, 0.94)}>
      <div style={{ position: "absolute", left: X, top: 150 }}>
        <Words text="See if you'll run out." delay={0} size={92} />
      </div>
      {ROWS.map((r) => <RowView key={r.tool} r={r} />)}
    </AbsoluteFill>
  );
};
