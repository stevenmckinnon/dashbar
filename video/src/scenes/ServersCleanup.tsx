import type { CSSProperties } from "react";
import { AbsoluteFill, Sequence, useCurrentFrame } from "remotion";
import { C, FONT, FPS, shot } from "../constants";
import { Crop, Ground, Sub, Words } from "../components/Kit";
import { EASE, blurCss, enter, ramp } from "../utils/animations";

// Crops are in 2x layout units (the shots are 4x). The panel's ground is the film's, so strips cut from it sit on the
// ground with no edge, as the panel's own parts do: no cards, hairlines and alignment group them.
const SIDE = { x: 16, w: 808 }; // the panel's width less half its 16-point gutter
// servers.png 840 × 894: the readout (sentence, figure, cells and the hairline under them), the "In projects" heading,
// then four rows; 2 and 4 are "Barely used".
const SERVER_CUTS = [150, 384, 440, 522, 604, 686, 768];
const BUSY = [2, 4]; // strip indexes of the rows started by Claude, dimmed so the barely used ones stand out
// cleanup.png 840 × 1376 (two folders ticked): Xcode's heading and row, then Packages' heading and three rows.
const CLEAN_CUTS = [392, 440, 522, 600, 682, 764, 848];
// The pinned bar under the list: "Select all · 2 ticked · 3.78 GB" and "Move 2 to Trash", with its hairline.
const BAR = { y: 1212, h: 88 };
const WIPE = 2.6;

const Strips = ({ src, sw, sh, cuts, scale, at }: {
  src: string; sw: number; sh: number; cuts: number[]; scale: number; at: (i: number) => CSSProperties;
}) => (
  <>
    {cuts.slice(0, -1).map((y, i) => (
      <div key={i} style={{ position: "relative", ...at(i) }}>
        <Crop src={src} sw={sw} sh={sh} x={SIDE.x} y={y} w={SIDE.w} h={cuts[i + 1] - y} scale={scale} />
      </div>
    ))}
  </>
);

const ServersBeat = () => {
  const f = useCurrentFrame();
  const S = 1.05;
  const dim = ramp(f, 1.2, 0.4, 0, 1);
  const push = 1 + 0.03 * ramp(f, 0, 2.9, 0, 1, EASE.drift);
  const leave = ramp(f, WIPE, 0.4, 0, 1, EASE.exit);
  return (
    <AbsoluteFill style={{ transform: `translateY(${-40 * leave}px)`, filter: blurCss(leave * 8) }}>
      <div style={{ position: "absolute", left: 130, top: 230, transform: `scale(${push})`, transformOrigin: "0 50%" }}>
        <Strips src={shot("servers")} sw={840} sh={894} cuts={SERVER_CUTS} scale={S}
          at={(i) => enter(f, 0.05 + i * 0.09, { y: 28, blur: 8, scale: 1, dur: 0.5 })} />
        {/* The busy rows sink into the ground. */}
        {BUSY.map((i) => (
          <div key={i} style={{ position: "absolute", left: 0, right: 0, top: Math.round((SERVER_CUTS[i] - SERVER_CUTS[0]) * S),
            height: Math.round((SERVER_CUTS[i + 1] - SERVER_CUTS[i]) * S), background: C.bg, opacity: 0.7 * dim }} />
        ))}
      </div>
      <div style={{ position: "absolute", left: 1200, top: 400, width: 620 }}>
        <Words text="Idle servers, spotted." delay={0.2} size={76} stagger={0.06} />
        <Sub delay={0.55} size={32} style={{ marginTop: 24 }}>Up for hours, barely used. Marked under the project that owns it.</Sub>
      </div>
    </AbsoluteFill>
  );
};

const CleanupBeat = () => {
  const f = useCurrentFrame();
  const S = 1.05;
  const n = ramp(f, 0.1, 0.9, 0, 7);
  const num = ramp(f, 0.1, 0.7, 0, 1);
  const listH = Math.round((CLEAN_CUTS[CLEAN_CUTS.length - 1] - CLEAN_CUTS[0]) * S);
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 150, top: 300, fontFamily: FONT }}>
        <div style={{ fontSize: 240, fontWeight: 600, letterSpacing: "-0.05em", lineHeight: 0.9, color: C.primary, fontVariantNumeric: "tabular-nums",
          opacity: num, transform: `scale(${0.9 + 0.1 * num})`, filter: blurCss((1 - num) * 12), transformOrigin: "0 80%" }}>
          {n.toFixed(n < 7 ? 1 : 0)} GB
        </div>
        <Sub delay={0.4} size={40} style={{ marginTop: 18 }}>of caches you can rebuild</Sub>
      </div>
      <div style={{ position: "absolute", left: 990, top: 200 }}>
        <Strips src={shot("cleanup")} sw={840} sh={1376} cuts={CLEAN_CUTS} scale={S}
          at={(i) => enter(f, 0.15 + i * 0.08, { x: 60, y: 0, blur: 8, scale: 1, dur: 0.5 })} />
        {/* The move bar, pinned under the list as the panel pins it. */}
        <div style={{ position: "absolute", top: listH + 24, ...enter(f, 0.75, { y: 24, blur: 8, scale: 1, dur: 0.5 }) }}>
          <Crop src={shot("cleanup")} sw={840} sh={1376} x={SIDE.x} y={BAR.y} w={SIDE.w} h={BAR.h} scale={S} />
        </div>
      </div>
      <Sub delay={1.3} size={30} style={{ position: "absolute", left: 1008, top: 200 + listH + 24 + Math.round(BAR.h * S) + 28 }}>
        Moved to the Trash, only after you confirm.
      </Sub>
    </AbsoluteFill>
  );
};

export const ServersCleanup = () => {
  const f = useCurrentFrame();
  const wipe = ramp(f, WIPE, 0.35, 0, 1, EASE.dramatic);
  const out = ramp(f, 5.1, 0.3, 0, 1, EASE.exit);
  return (
    <AbsoluteFill style={{ opacity: 1 - out, filter: blurCss(out * 12), transform: `scale(${1 - 0.03 * out})` }}>
      {wipe < 1 && <ServersBeat />}
      {wipe > 0 && (
        <AbsoluteFill style={{ clipPath: `inset(${(1 - wipe) * 100}% 0 0 0)` }}>
          <Ground />
          <Sequence from={Math.round(WIPE * FPS)} layout="none"><CleanupBeat /></Sequence>
        </AbsoluteFill>
      )}
    </AbsoluteFill>
  );
};
