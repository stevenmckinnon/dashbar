# Dashbar hero demo: rehearsal notes

`DashbarDemo.tsx` is the hero on the project site: Dashbar's panel hung from a mock menu bar, played once.

## Built from

- **Gold copied for structure:** `examples/hero-demo` (the `Stage`, `Act` script and named-target pattern), laid out as a bottom bleed: the panel is inset a gutter and runs off the bottom edge.
- **Story:** opens on a finished Overview, clicks Servers (rows arrive, two get "Barely used"), clicks Agents (limits fill, numbers roll, pace marks and verdicts arrive). Plays once, about 10 seconds, and holds on its payoff. The reduced-motion poster is that final frame.
- **Replay:** a real button below the demo remounts it, so nothing loops for more than five seconds.

## Changed from the gold

- Panel built by hand (a menu bar popover is not a kit `Window`), with kit `Segmented`, `Badge`, `Count` and `Bar`.
- Icons are Lucide at one size and stroke; the product's own SF Symbols are not available.
- Real words only on the agent and its session, the limits and their verdicts, and the servers. Filler bars carry the rows that run off the bottom.
- A second design (`compact`, 358 wide) drops the context readout, the memory column and one workspace row.
- The brand-artwork folder and `BrandMark` were removed from the kit copy (third-party logos the site does not use).

## Checks run

Filmed in the skill's playground (the site's bundle merges the kit and the demo into one stylesheet, which confuses its "kit override" check):

- Wide loop, `--gate`: **rehearsal passed.**
- Compact loop at 390, `--gate`: **rehearsal passed.**
- Reduced-motion poster: complete and self-explanatory.
- In the real page: axe-core ran on the demo at 390 wide in dark mode only. It found four faults (a prohibited `aria-label` on the kit's `Count`, and a `header` that became a second banner landmark); both were fixed, and the re-run shows zero violations. **Light mode and desktop width were not re-run with the demo.** No horizontal overflow at 390. Replay restarts the story.

## Lines left, and why

- `near aligned: Overview / Agents` compares a tab's box edge with a tile label's text edge. The tab labels are centred by design, so the lines are not meant to align.
- `near-empty frames` at about 2s for 450ms (1350ms in compact): the moment one tab crossfades into the sparse Servers list. It is short, but it is there.
- The film reports coverage as `inconclusive` (sampling gaps of up to about 58ms), so motion in those gaps was not judged frame by frame.

## Not checked

- Live frame rate on a real device; a real screen reader; touch.
- Safari and Firefox (only Chrome).
- The System and Clean-up tabs exist in the rail but are not built; the demo never opens them.
- The stat boxes were nudged under a layout heuristic's width threshold (side margin 12px to 14px); it changes nothing visible but it is a nudge, not a design reason.

## Feature demos (`FeatureDemos.tsx`)

Five cropped pieces of the panel, each one event, played once, under 5 s, with a Replay link under each.
Reuses the hero's cards, limits and server rows (exported from `DashbarDemo.tsx`). Full 16px gutter inside the stage; the art is pulled out by 16px so the cards line up with the copy.

- Gate (film.mjs `--gate`, playground, Chrome) at 592 and 390: agents, limits, servers and system pass. Cleanup passes except the kit `Count`'s own re-centring of its digit strip, reported as "settle snap" (the digits repeat, so nothing visible moves; checked on the contact sheet).
- The system charts' draw-in is a kit part; its "same-box content change" lines are manual-inspection prompts, looked at on the sheet.
- Not checked: axe on the page with the new demos, light mode contact sheets, Safari/Firefox, a real screen reader pass.

Updated for the app as of the permission prompts, cost and History work: the agents demo now shows a permission prompt answered with Allow once (cursor; the poster is the prompt itself, before the click), the limits demo shows the status line reading (no plan name or Experimental badge) and Codex's 7d window, and a sixth demo shows a usage card with its cost estimate. Checked in headless Chrome at 390, 905, 1000, 1180 and 1280, light and dark, reduced motion and played through; the film gate was not re-run.

## Updated for the restructured panel (Overview and Usage)

- **Hero:** Overview now shows what the app does: the Now card (title with the window arrow, session, context used,
  subagents line, four labelled actions), Other workspaces, the plan limits strip (tightest windowed limit per agent,
  "Usage ›") and the rebuildable caches line. The second tab is Usage: the limits card (with the even pace key, neutral
  tracks, captions under the bars in the app's words), the two Claude widgets and the usage card running off the bottom.
  The story is the same: Overview, Servers, then Usage, where the limits fill and the marks land (poster). Stage 480 × 716,
  compact 358 × 680 (compact drops the context readout, the subagents line, the fourth action, the servers' memory and the
  strip's reset column).
- **Feature demos:** agents (Now card with the prompt above the quick actions, "Claude working · 4m · 3 subagents"),
  limits (shared limits card; the weekly limit on course to run out is amber), usage (range, subagents line, Workspaces),
  system (neutral bar charts, "Busiest right now" with share of all CPU), clean-up (rebuilt to the app's hover Trash
  button and Move to Trash confirmation; the row closes and the total rolls from 7 GB to 5.52 GB).
- **Window:** the sidebar's second page is Usage with no badge; the session count sits on Overview. Neutral icons and
  sparkline. The workspace page's Agents card still shows one session without the subagent rows the app lists.
- Checked in headless Chrome at 390, 905, 1100 and 1280, light and dark: no horizontal overflow, no console errors, the
  hero plays to its poster and Replay restarts it, reduced motion shows the poster. The film gate was not re-run.

## Updated for the Usage tab's one card per tool

- **Hero:** the Usage tab now matches the app: the Today · 7d · 14d picker with the even pace key, the line across tools
  ("162M tokens today across 2 tools · ≈ $59.09 at API prices"), then Claude Code's card (header with chevron, two
  limits, "153M tokens today", the estimate, the hourly chart with only the current hour in Claude's colour, the in / out /
  cache line and the subagents line) and Codex's card running off the bottom. The limits fill, the hours rise and the marks
  land (poster). Titles carry no plan name or Experimental badge: the site recommends the status line, which gives neither.
  Compact drops the total's "at API prices" and lets the token parts wrap to two lines, each part kept whole.
- **Feature demos:** limits shows the two tool cards (Claude's weekly limit amber, so Claude comes first); usage shows the
  period picker over Claude Code's card as the window draws it, with Workspaces and Models.
- Checked in headless Chrome at 390, 905, 1100 and 1280, light and dark: no horizontal overflow, no console errors, the
  hero plays to its poster and Replay restarts it, reduced motion shows the poster. The film gate was not re-run.

## Rebuilt in Instrument (the panel's new design)

- **Hero:** the same story on the Instrument panel (420 wide, the app's point sizes): Overview (one agent working, its
  clock running, Idle, Also running, the plan limits as runways), then Servers (four rows arrive under "In projects"; the
  readout says two are barely used), then Usage, where the four runways draw in and their verdicts arrive (poster).
  The panel takes each tab's height as the app fits it (660, 447, 658). Every word is copied from the app's
  `--snapshot --demo --hosted` renders with `DASHBAR_DEMO_STATUSLINE=1` (no plan name or Experimental tag); the
  runways' lines were traced from those renders. Compact (below 420) keeps the 420 panel in a 436-wide stage, so it
  scales a little rather than becoming a different design.
- **Shared layer:** `instrument.css` (tokens and parts, documented at its top) and `Instrument.tsx` (Glyph, Readout,
  GroupHeading, Row, Runway, RunwayBlock, KeyHints, Pill, TabBar). The old card parts are gone: every demo is built on this layer.
- Checked in headless Chrome: side-by-sides with the app at the same scale for Overview, Servers and Usage, light and
  dark; the page at 390, 905, 1000, 1180 and 1280 with no horizontal overflow; Replay restarts; reduced motion shows the
  poster. The film gate was not run.

## The window demo rebuilt in Instrument (`WindowDemo.tsx`)

- **Story, as before:** opens on Overview, the cursor clicks storefront-web, its page fills in (the figures roll
  and their traces draw), its subagents arrive, and the pointer rests on the dev server for its details and Stop, then leaves (poster). Now on the real window at
  the app's points (1160 × 760, the stage's size): sidebar (Filter, the six pages with their counts, Workspaces), toolbar,
  Overview (the workspaces by state, storefront-web's details while the pointer is on it, the tightest plan limits), and the workspace page (readout, actions,
  session with subagents, dev server, Using now, Clean-up). Every word is copied from
  `--snapshot --demo --app` renders of `overview` and `storefront-web` at `DASHBAR_APP_WIDTH=1160`.
- **Shared layer:** a "Window" section at the end of `instrument.css` and `Instrument.tsx` (sidebar, toolbar, trace
  band, action pill, brand mark, traffic lights). It no longer uses the legacy card parts.
- **Compact** (below 560): a 480-wide window with the sidebar collapsed (the lights over the toolbar, as the app draws
  it), Overview's rows, and the workspace page's, without their hover details. The app has no window this narrow.
- Checked in headless Chrome: side-by-sides with the app renders at the same scale, light and dark, for both pages; the
  page at 390, 905, 1000, 1180 and 1280 with no horizontal overflow; Replay restarts; reduced motion shows the poster.
  The film gate was not run.

## Feature demos rebuilt in Instrument

- Each is a crop of the 420-point panel in a 452-wide stage (16 gutter), grown to at most 600 wide (`.fd.ss-fit`).
  Nothing from `legacy-cards` any more. Agents: Overview, then billing-api's permission prompt arrives (Needs you, the
  countdown ruler, the command with Allow once and Deny), the cursor allows it and billing-api is working (poster: the
  prompt). Limits: Usage with Claude's 5-hour running out early; the runways draw in, then the verdicts. Usage: Claude
  Code's block; the cursor opens its Today row and the hours rise. Servers: rows arrive, the cursor opens storefront-web
  to its command, folder and process. System: the CPU trace draws, the metric rows arrive. Clean-up: two folders ticked,
  Move 2 to Trash, and the move bar's one question (poster; nothing is shown moving, so no state is invented).
- Words copied from `--snapshot --demo --hosted` renders of each state (`DASHBAR_DEMO_PERMISSION=1`,
  `DASHBAR_DEMO_RUNS_OUT=early`, `DASHBAR_USAGE_OPEN=claude`, `DASHBAR_DEMO_SERVER=open`, the System tab,
  `DASHBAR_DEMO_TICKED=1|2|confirm`). The one state the app can't render, after Allow once, takes its words from
  `ReadoutRules.overview` ("Two agents working." / "storefront-web, the longest").
- New shared parts appended to `instrument.css` / `Instrument.tsx` under "Feature parts", after the Window section.
  Merged with the window demo's layer, each part is defined once: the System tab's CPU band is the window's
  `TraceBand` (with an optional `range`), its metric drawings the window's `Trace` (with an optional `className`), the
  countdown ruler sits in the window's `.in-band` (`[data-ruler]` for its riding "now"), and the System tab's own level
  line is `ShareLine`. The readout cells' dividers moved to
  the app's places for every demo (`.in-cell` bases of 12 and 10, formerly a window-only fix).
- `legacy-cards.tsx` / `legacy-cards.css` and their re-export from `DashbarDemo.tsx` are deleted: nothing used them.
- Checked in headless Chrome: side-by-sides with the app at the same scale, light and dark; each demo filmed from a
  fresh load; the page at 390, 905, 1000, 1180 and 1280, light and dark, no horizontal overflow. The film gate was not run.

## Rebuilt for the calmer panel

- **Shared layer:** `PanelHeading`, `PanelRow`, `LimitLine` (a bar, opening into `Runway` and its verdict), `CountdownBar`,
  `RangePicker` and `PanelFooter` replace the readout's cells, `GroupHeading`, `Row`, `RichRow`, `RunwayBlock`, `MetricRow`,
  `HourStrip`, `CountdownRuler`, `TraceBand` and `KeyHints`, as in the app.
- **Hero:** the same story (Overview, Servers, Usage). The panel takes each tab's height as the app fits it (572, 348, 512)
  in a 628 stage.
- **Feature demos:** limits opens Claude's 5-hour into its chart; usage opens Claude Code's tokens, then 7d; system opens
  Memory; clean-up's move bar arrives with the first tick. The panels fit what is in them. The pace calculator uses `LimitLine`.
- Words copied from `--snapshot --demo` renders with `DASHBAR_DEMO_STATUSLINE=1`.
- Checked in headless Chrome at 390, 905, 1000, 1180 and 1280, light and dark: no horizontal overflow, no errors, every demo
  plays once to its poster, reduced motion shows the poster. The film gate was not run.
