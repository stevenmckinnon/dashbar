import { AbsoluteFill, useCurrentFrame } from "remotion";
import { C, shot } from "../constants";
import { Crop, Sub, Words } from "../components/Kit";
import { EASE, SPRINGS, blurCss, pop, ramp } from "../utils/animations";

// overview.png is 840 × 1320 in 2x layout units (rendered at 4x). It is cut above the footer's hairline (y 1240), whose
// gear menu the offline renderer can't draw. The panel's ground is the film's, so a hairline is all that frames it.
const S = 0.9;
const SRC = { w: 840, h: 1320, cut: 1240 };
const X = 1040, Y = 110, W = SRC.w * S;
const RADIUS = 14 * 2 * S; // UI.Instrument.Radius.panel, 14 pt
const OUT = 4.4;

export const Sessions = () => {
  const f = useCurrentFrame();
  const rise = pop(f, 0, SPRINGS.heavy);
  const q = ramp(f, OUT, 0.4, 0, 1, EASE.exit);
  // A slow drift down the panel: from the readout and its groups toward the plan limits, never past the cut.
  const scroll = -110 * ramp(f, 0.6, 4.2, 0, 1, EASE.drift);
  const rotY = -16 + 5 * ramp(f, 0, 4.4, 0, 1, EASE.drift) - 19 * q;
  const rotX = 30 - 24 * rise;
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 0, top: 0, width: 1920, height: 1080, perspective: 1800, perspectiveOrigin: "70% 40%" }}>
        <div style={{ position: "absolute", left: X, top: Y, width: W, height: 1100, borderRadius: RADIUS, overflow: "hidden",
          background: C.bg,
          transform: `translate(${-260 * q}px, ${320 * (1 - rise)}px) rotateY(${rotY}deg) rotateX(${rotX}deg)`,
          transformOrigin: "50% 30%", opacity: Math.min(1, rise * 1.6) * (1 - q), filter: blurCss((1 - rise) * 16 + q * 12) }}>
          <div style={{ transform: `translateY(${scroll}px)` }}>
            <Crop src={shot("overview")} sw={SRC.w} sh={SRC.h} x={0} y={0} w={SRC.w} h={SRC.cut} scale={S} />
          </div>
          {/* The frame's hairline, drawn over the picture so it stays crisp at the panel's edge. */}
          <div style={{ position: "absolute", inset: 0, borderRadius: RADIUS, boxShadow: `inset 0 0 0 1.5px ${C.hairStrong}` }} />
        </div>
      </div>
      <div style={{ position: "absolute", left: 150, top: 390, width: 880, transform: `translateX(${-80 * q}px)`, opacity: 1 - q, filter: blurCss(q * 12) }}>
        <Words text="Every session, by project." delay={0.3} size={76} />
        <Sub delay={0.7} style={{ marginTop: 28 }}>Working, idle or waiting for you, and how full each context window is.</Sub>
      </div>
    </AbsoluteFill>
  );
};
