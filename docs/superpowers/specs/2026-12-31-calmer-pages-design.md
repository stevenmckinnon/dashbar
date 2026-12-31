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

## Usage (the window's page)

Approved from its mockup on 31 December 2026. It answers: will a limit run out, and where did the tokens go?

- **Top:** the limits in one sentence, then who did the work, and the range's total with its estimated cost under it. A
  limit running out early is named with its time, and how long before its reset.
- **Limits:** one line each: name, a bar (solid to what is used, faint on to the forecast at the reset), the percentage,
  and when it resets. Only a limit in trouble says so: "runs out 20:58" amber, "used up" red. A click opens its runway,
  the forecast in words and, for a weekly limit, today's share. Setup steps, problems and old readings always show.
- **Where it went:** Today, 7 or 14 days; projects and models with every tool's tokens together, cost on hover. Logs that
  can't be read are always named.
- **Each tool:** hours or days, sessions, models, in, out and cache, subagents, accounts and premium requests, behind "Show
  each tool". "Experimental" is on a limit's hover.

The menu bar panel's tab is described under The menu bar panel.

## Overview (the window's page)

Approved from its mockup on 31 December 2026. It answers: does anything need me, and what is running?

- **Top:** the sentence and its figure (with the countdown while a prompt waits). No row of stats, and no counts in the
  toolbar, which said the same.
- **Workspaces by state:** the panel's groups. A row is the name, its session, its port and how long. Agent, context, CPU and
  memory show while the pointer or the keyboard is on it. A context window from 70% full shows without that.
- **Quick actions** are the row's right-click menu; on a touch Mac they stay as buttons. No tool icons in the rows: the
  sidebar has them, and the details name the tool.
- **Prompts** are answered exactly as before, under their row.
- **Plan limits:** each account's tightest limit, drawn as on Usage. A click opens Usage.
- **Gone:** the table's columns and "Today", which Usage, Servers and Clean-up already say, with its setting.

## A workspace's page

Approved from its mockup on 31 December 2026. It answers: what is happening here, and how do I get to it?

- **Top:** the sentence and how long. With no agent, "No agent here. One dev server running." and the server's uptime. No
  row of stats, and no counts in the toolbar unless the sidebar, which shows the other workspaces' states, is hidden.
- **Actions:** the apps, Finder and Copy path, in words. A server's port and Stop are on the server's own row.
- **Sessions by state:** a title, and its running subagents. Agent, context, app and tokens show on hover; a context window
  from 70% full shows without that. Finished subagents fold into "1 done". A time shows only with more than one session.
- **Using now:** CPU, memory and energy, each a figure over its trace; peaks and averages on hover. Nothing shows until
  something is measured. The processes start closed.
- **Clean-up:** one line for all its folders. One folder at a time is done on the Clean-up page.
- **Prompts** are answered exactly as before. A touch Mac always shows the rows' details and actions.

## The menu bar panel

Approved from its mockup on 31 December 2026. It answers in a glance: does anything need me, and am I about to run out?

- **Every tab:** the sentence and one figure, then one line per thing. Only an agent that is working or waiting has a second
  line. Agent, context, uptime, cost and Stop show on hover, on the keyboard's row and when open; on a touch Mac, always.
- **No row of stats, row numbers, column labels or key hints.** Every key still works and is in the tooltips and the docs.
  Prompts keep the keys on their buttons.
- **Plan limits** are bars, as in the window: solid used, faint forecast, amber and "runs out 15:31" when one won't last. A
  click opens the chart. Usage lists them all, then each tool's tokens; the hourly chart and in/out/cache are in the window.
- **Antigravity's limits** go by their model group ("Gemini", "Weekly") beside its glyph, or the window's name is cut off.
- **Tool icons stay** in the rows: unlike the window, the panel has no sidebar to say which tool it is.
- **Servers** and **Clean-up** are one list each, largest first. The move bar shows once something is ticked.
- **Prompts** are answered exactly as before. The countdown is a plain bar.
- The window's Servers, System and Clean-up pages are the same views, so they follow.

## Approaches considered

- **Cut and fold on the same page (chosen).** Everything worth keeping is one click or a hover away.
- Restyle only (more space, same content): still too much to read, and longer to scroll.
- Split History into Usage and Limits tabs: more navigation, and each half still repeats itself.

## Not changing

What Dashbar reads or keeps, how prompts are answered, and the colours. Words stay in the rules files, and sizes
in the `UI.Instrument` tokens.

## Order of work

1. Words and limit verdicts, tests first (`ReadoutRules.history`, `PlanHistory.closeness`).
2. The page (`HistoryView.swift`), then remove what only it used.
3. README, agent notes and render flags; check light, dark, narrow, one tool, 7 days, a picked day and no limits.

Usage, Overview, the workspace pages and the menu bar panel are done, each from its own mockup.
