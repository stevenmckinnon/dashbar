import { staticFile } from "remotion";

export const FPS = 30;
export const WIDTH = 1920;
export const HEIGHT = 1080;

// The app's dark Instrument tokens (UI.Instrument in Sources/Dashbar/DesignTokens.swift, --in-* in the site's
// instrument.css): a neutral ground, and colour only where the UI means it. No glows.
export const C = {
  bg: "#0f0f10",      // UI.Instrument.panel
  surface: "#19191b", // the window's sidebar: one step off the ground, for the brew plate
  primary: "#f2f2f0", // text
  muted: "#b6b6b1",   // text2
  faint: "#8d8d89",   // text3
  hairline: "rgba(255,255,255,0.13)",
  hairStrong: "rgba(255,255,255,0.24)",
  amber: "#e3b341",   // needs you, running out
  green: "#3fd06a",   // working
  red: "#ff6b5e",     // a problem: a limit used up
  hatchRed: "rgba(255,107,94,0.55)",
  nowLine: "rgba(242,242,240,0.5)",
  claude: "#d97857",
  codex: "#40c8e0",
  // Just lighter than the menu bar in menubar.png (38 as Chrome draws it): the item crops blend with "lighten",
  // so their background drops out and only the icon and text show.
  menubar: "rgb(41,41,42)",
};

export const FONT = '"Instrument Sans Variable", "Instrument Sans", sans-serif';
export const MONO = '"JetBrains Mono Variable", "JetBrains Mono", monospace';
export const SYSTEM = 'system-ui, -apple-system, sans-serif'; // only for the drawn macOS menu bar

// Panel and island shots are 4x renders, the menu bar 6x, the window a 2x on-screen capture. Crops are given in
// 2x layout units (the size each image would have at 2x), so the extra pixels only add detail.
export const shot = (name: string) => staticFile(`shots/${name}.png`);

// Seconds, from storyboard.json. Adjacent scenes overlap for their transitions.
export const TIMELINE = {
  hook: { start: 0, duration: 3.2 },
  notch: { start: 3.0, duration: 4.6 },
  sessions: { start: 7.4, duration: 4.8 },
  limits: { start: 12.0, duration: 5.4 },
  serversCleanup: { start: 17.2, duration: 5.4 },
  window: { start: 22.4, duration: 4.0 },
  close: { start: 26.2, duration: 3.8 },
};
export const DURATION_SEC = 30;
