# Calmer pages, starting with History

Approved by Steve on 31 December 2026, from a mockup of the History page.

## Why

The window feels overwhelming, History most of all: it says things twice, gives every label the same weight, repeats
the Usage page's live limits and gives empty things full space. A page should answer its question at a glance, with more
only when asked for.

## Rules for every page

1. Say each fact once.
2. One main thing per page; everything else is quieter.
3. Details on demand: behind a click, or on hover.
4. Nothing empty takes space.

## History

It answers: where did my usage go, and how close did I come to a limit?

- **Top:** a sentence on who did the work, a sentence on the busiest day, and the total with its estimated cost under
  it. No row of stats.
- **Per day:** one taller chart, stacked by tool. No cost line, scale line or key hints. The colour key shows only tools
  with at least 0.5% of the range, and not at all for a single tool. Clicking a day (or ← →) puts that day in the top;
  "Show all days" or Esc goes back.
- **Limits:** one line per limit: name, a strip of peaks, a verdict ("Reached twice" red, "Got to 94%" amber, "Peaked at
  82%" plain). The current window counts, so a limit reached today shows. A limit not used in the range is left out. The
  counts are on hover. Live runways, forecasts and today's share stay on Usage.
- **Projects and models:** name and tokens; cost on hover. A model with no known price is still named, in one line.
- **Every day:** the daily table and the note on how costs are estimated, behind "Show every day".

The "even pace" line goes entirely, since only History drew it.

## Approaches considered

- **Cut and fold on the same page (chosen).** Everything worth keeping is one click or a hover away.
- Restyle only (more space, same content): still too much to read, and longer to scroll.
- Split History into Usage and Limits tabs: more navigation, and each half still repeats itself.

## Not changing

What Dashbar reads or keeps, the Usage page, the menu bar panel and the colours. Words stay in the rules files, and sizes
in the `UI.Instrument` tokens.

## Order of work

1. Words and limit verdicts, tests first (`ReadoutRules.history`, `PlanHistory.closeness`).
2. The page (`HistoryView.swift`), then remove what only it used.
3. README, agent notes and render flags; check light, dark, narrow, one tool, 7 days, a picked day and no limits.

Usage, Overview, the workspace pages and the panel follow, each with its own mockup first.
