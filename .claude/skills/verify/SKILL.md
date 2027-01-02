---
name: verify
description: "Check a change to Dashbar by really running it: build and install the local app, render any tab, window, widget, island or Settings page with invented data, and check the site. Use before calling a UI or site change done, and whenever you need a snapshot or demo flag."
metadata:
  internal: true
---

# Check a change by running it

Run `swift test` first (and `cd site && npm run build` for site changes). Then render the part that changed, in light and dark, look at the picture, and try a state that should strain it (`DASHBAR_DEMO_WORST`, `DASHBAR_DEMO_LONG_NAMES`, a quiet or empty state). Keep renders out of the repo.

## Before you say it works

- After `./build.sh --install`, check the installed binary is the new build: compare its modified time and run
  `strings "/Applications/Dashbar Local.app/Contents/MacOS/Dashbar Local" | grep "<a string you just added>"`. Once an install
  silently kept the old build. Swift strings of 15 bytes or fewer are inline and will not appear in `strings`.
- Quit the running app before judging a change: `pkill -x "Dashbar Local"`, then open it again. Never `pkill -x Dashbar`:
  that quits the installed release, which may be the copy the user is relying on.
- UI changes: look at a render or the running app before saying it works. Tests do not cover appearance.
- Site changes: check the page in a browser at about 390, 905 and 1280 px wide, light and dark, with no
  horizontal overflow. The 12-column sections break between roughly 900 and 1180 px, so test that range.

## Render with invented data

Useful flags on the binary (run it from `build/Dashbar Local.app/Contents/MacOS/Dashbar Local`, since the bare `.build`
binary cannot find `Sparkle.framework`):

```bash
DASHBAR_TAB=agents Dashbar --snapshot out.png --demo --dark   # render a tab with invented data (agents is the Usage tab)
DASHBAR_DEMO_WAITING=1 Dashbar --snapshot out.png --demo     # the same, with one agent waiting for permission
DASHBAR_DEMO_PERMISSION=1 Dashbar --snapshot out.png --demo  # the same, with the prompt answerable in Dashbar
DASHBAR_DEMO_RATE_LIMITED=1 Dashbar --snapshot out.png --demo  # the Claude plan limits rate-limited wait (=stale: kept limits)
DASHBAR_DEMO_RUNS_OUT=early Dashbar --snapshot out.png --demo  # Claude's 5-hour at 83%, running out 1h 22m before its reset (=reset: within a minute of it)
DASHBAR_DEMO_CODEX=2 DASHBAR_PANEL_OPEN=mobile-app Dashbar --snapshot out.png --demo  # two Codex sessions in one folder, one waiting
DASHBAR_DEMO_QUIET=1 Dashbar --snapshot out.png --demo     # a quiet moment: all agents idle, no servers, limits at 0%
DASHBAR_DEMO_QUIET=long Dashbar --snapshot out.png --demo  # the same, with every agent idle 30m or more (nothing under Just finished)
DASHBAR_DEMO_IDLE=1 DASHBAR_TAB=agents Dashbar --snapshot out.png --demo --hosted  # Codex unused today and with no limits
DASHBAR_DEMO_SHARE=over DASHBAR_TAB=agents Dashbar --snapshot out.png --demo --hosted  # Claude's Weekly past today's share
DASHBAR_OVERVIEW_ROW=docs-site DASHBAR_APP_PAGE=overview Dashbar --snapshot out.png --demo --app  # the window's Overview with that workspace's row as if pointed at
DASHBAR_USAGE_RANGE=7d DASHBAR_TAB=agents Dashbar --snapshot out.png --demo  # the Usage range: today, 7d or 14d (in memory only)
DASHBAR_USAGE_OPEN=claude DASHBAR_TAB=agents Dashbar --snapshot out.png --demo  # that tool's line opened (claude, codex, google, opencode, copilot)
DASHBAR_USAGE_LIMIT="claude|Weekly" DASHBAR_TAB=agents Dashbar --snapshot out.png --demo  # that limit's forecast open (on Overview, just the tool: claude)
DASHBAR_PANEL_ROW=docs-site DASHBAR_TAB=overview Dashbar --snapshot out.png --demo  # the panel's row with that name as if pointed at (any tab)
DASHBAR_PANEL_OPEN=storefront-web DASHBAR_TAB=overview Dashbar --snapshot out.png --demo  # that workspace opened (on System: Memory, GPU…)
DASHBAR_APP_PAGE=agents DASHBAR_USAGE_LIMIT="claude|Weekly" DASHBAR_USAGE_TOOLS=1 Dashbar --snapshot out.png --demo --app  # the window's Usage page with that limit's forecast open, and each tool's figures
DASHBAR_DEMO_SERVER=open DASHBAR_TAB=servers Dashbar --snapshot out.png --demo  # the first server opened (=stop: asking to stop it)
DASHBAR_DEMO_SERVER=stopped DASHBAR_TAB=servers Dashbar --snapshot out.png --demo  # the message after stopping the first server (=running: it is still running after Stop)
DASHBAR_DEMO_TICKED=2 DASHBAR_TAB=cleanup Dashbar --snapshot out.png --demo  # the first 2 folders ticked (=confirm: two ticked and the move asking)
DASHBAR_DEMO_CLEANUP=empty DASHBAR_TAB=cleanup Dashbar --snapshot out.png --demo  # nothing left to rebuild (=scanning: the first scan still running, =many: 17 folders, more than fit; use --hosted to see the list scroll under the pinned move bar)
DASHBAR_DEMO_LONG_NAMES=1 Dashbar --snapshot out.png --demo  # names long enough to strain Overview's width
DASHBAR_DEMO_SUBAGENTS_OPEN=1 Dashbar --snapshot out.png --demo  # the subagent line opened into its list
DASHBAR_DEMO_LOOSE_SERVER=1 Dashbar --snapshot out.png --demo  # adds a dev server outside every workspace (Overview's Outside projects)
DASHBAR_DEMO_NO_LIMITS=1 Dashbar --snapshot out.png --demo # no plan limits from any tool (no Plan limits on Overview)
Dashbar --snapshot out.png --demo --gallery                   # every Instrument part in every state, dark beside light (InstrumentGallery)
Dashbar --snapshot out.png --demo --glyphs                    # the menu bar glyph at 4x on light and dark bars
DASHBAR_DEMO_CODEX=1 Dashbar --snapshot out.png --demo     # adds a working and an idle Codex session
DASHBAR_DEMO_GOOGLE=unused DASHBAR_TAB=agents Dashbar --snapshot out.png --demo  # Antigravity known only by its limits, beside old Gemini CLI logs (=1, =weekly, =quota: other readings)
DASHBAR_DEMO_OPENCODE=1 Dashbar --snapshot out.png --demo  # adds a working OpenCode session and its Usage card (=waiting: it needs you); also shows its Integrations row
DASHBAR_DEMO_COPILOT=1 Dashbar --snapshot out.png --demo   # adds a working GitHub Copilot session and its Usage card (=waiting: asking permission); also shows its Integrations section
DASHBAR_DEMO_HIDDEN=copilot,codex Dashbar --snapshot out.png --demo  # those tools switched off (codex, google, opencode, copilot), in memory only
DASHBAR_DEMO_TOUCH=1 Dashbar --snapshot out.png --demo     # as on a Mac with a touch display (see Touch Macs in AGENTS.md), in memory only; also works with --settings notifications
DASHBAR_DEMO_TOUCH=1 Dashbar --snapshot out.png --demo --settings notifications -islandEnabled NO  # the touch note under the island toggle (-key value is an argument default: never saved)
Dashbar --snapshot out.png --demo --widget small|medium|codex|antigravity|opencode|copilot|usage [--dark]   # one widget (small is Claude's limits, medium the overview, usage tokens today), transparent around it; docs/images/widget-*.png (the README's, and the reference for the site's HTML widgets) use DASHBAR_SNAPSHOT_SCALE=4 DASHBAR_DEMO_GOOGLE=1, from a copy outside build/ with PlugIns removed (see the widgets skill). (DASHBAR_WIDGET_STATE=nodata|notrunning,
                                                    # =hidden|unused for a tool's own widget with it switched off or never used,
                                                    # DASHBAR_DEMO_HIDDEN=google,copilot for the medium ones, DASHBAR_WIDGET_LOCAL=1 for the Local marker,
                                                    # DASHBAR_DEMO_OPENCODE=1 / DASHBAR_DEMO_COPILOT=1 for those tools' data,
                                                    # DASHBAR_WIDGET_TOOLS=1 for fewer rows, DASHBAR_DEMO_GOOGLE=weekly for two Antigravity groups)
Dashbar --snapshot out.png --demo --menubar all     # the menu bar item: idle|working|needsyou|done|time|all, on light (--dark) bars
Dashbar --snapshot x --demo --menubar working --onscreen   # that state in a real status item for 8s (prints its frame)
DASHBAR_APP_PAGE=storefront-web Dashbar --snapshot out.png --demo --app  # the Dashbar window (a tab name or a workspace)
DASHBAR_APP_PAGE=storefront-web DASHBAR_WORKSPACE_OPEN=1 DASHBAR_WORKSPACE_LIT=1 Dashbar --snapshot out.png --demo --app  # a workspace's page with its folds open and every row as if pointed at
DASHBAR_APP_PAGE=history DASHBAR_APP_HEIGHT=1800 Dashbar --snapshot out.png --demo --app  # the History page whole, in a taller window (not capped at the screen's height)
DASHBAR_APP_PAGE=history DASHBAR_HISTORY_RANGE=7 Dashbar --snapshot out.png --demo --app  # History over 7 days (30 by default)
DASHBAR_APP_PAGE=history DASHBAR_HISTORY_DAY=3 DASHBAR_HISTORY_DAYS=1 Dashbar --snapshot out.png --demo --app  # History with the day 3 days ago picked, and the table of every day open
DASHBAR_APP_WIDTH=980 Dashbar --snapshot out.png --demo --app  # the window at its narrowest (1,100 by default)
DASHBAR_DEMO_ACCOUNTS=2 Dashbar --snapshot out.png --demo   # two Claude Code accounts, labelled
DASHBAR_DEMO_STATUSLINE=1 Dashbar --snapshot out.png --demo # Claude plan limits read from the status line
DASHBAR_DEMO_WORST=1 DASHBAR_DEMO_PERMISSION=1 Dashbar --snapshot out.png --demo --hosted  # worst case: 10 sessions, 2 context windows filling up, a server on 12 ports, a long command, 4 prompts
DASHBAR_ISLAND_HEIGHT=1000 DASHBAR_DEMO_WORST=1 DASHBAR_DEMO_PERMISSION=1 Dashbar --snapshot out.png --demo --island list  # a tall island, uncropped
DASHBAR_SNAPSHOT_SCALE=4 Dashbar --snapshot out.png --demo --dark   # offline panel (and --island) at 4x, sharp enough to scale up in video; not --hosted
Dashbar --snapshot x --demo --app --onscreen   # the window on screen for 8s (prints its number) for `screencapture -o -l`, which draws Liquid Glass and the sidebar's icons (the offline --app render garbles them: use this for published pictures)
Dashbar --snapshot out.png --demo --hosted                    # real scrolling panel, so native controls draw
Dashbar --snapshot out.png --demo --island finished --dark    # the island over a made-up menu bar and notch: collapsed,
                                                              # needsyou, finished, waiting, permission or list
DASHBAR_ISLAND_STYLE=floating Dashbar --snapshot out.png --demo --island collapsed  # as without a notch (or left, right)
Dashbar --snapshot x --demo --island permission --onscreen    # the real panel at the real notch for 8s (screencapture -R)
Dashbar --snapshot x --demo --island live --onscreen          # the real controller: an agent finishes at 1s, folds away at 6s
Dashbar --snapshot out.png --demo --onboarding [--dark]       # the first-run window, with invented folders
DASHBAR_DEMO_JUMP_SHORTCUT=1 Dashbar --snapshot out.png --demo --settings general  # the jump shortcut set to ⌃⌥J (=taken: refused, =othercopy: the other copy has it too), in memory only
Dashbar --snapshot out.png --demo --settings integrations [--dark]  # one Settings tab: general, notifications, menuBar, folders, accounts, integrations, about (DASHBAR_SETTINGS_HEIGHT=1200 to see a whole long tab, DASHBAR_SETTINGS_EXPANDED=1 to open every "What Dashbar changes")
DASHBAR_DEMO_ACCOUNTS=2 DASHBAR_DEMO_PERMISSION=1 Dashbar --snapshot out.png --demo --settings integrations  # two accounts, the hook in one
DASHBAR_DEMO_ACCOUNTS=missing Dashbar --snapshot out.png --demo --settings accounts  # a Work account whose folder is missing (warned, not read or counted)
Dashbar --bench                                               # collector timings
Dashbar --snapshot out.json --demo --cli                      # the dashbar command's status file, from demo data
DASHBAR_STATUS_FILE=out.json "build/Dashbar Local.app/Contents/Helpers/dashbar" line   # the tool on that file (skips the running check)
```

Offline snapshots cannot draw native AppKit controls (segmented pickers, the search field): they show as
yellow "no entry" placeholders. Crop them out or use `--hosted`. A snapshot run also writes `panelTab` into
the real app's preferences, so reset it afterwards (`defaults write fun.dashbar.app panelTab overview`).
