# Dashbar: notes for agents

Dashbar is a native macOS menu bar app (SwiftUI, SwiftPM, macOS 14+) that shows Claude Code and Codex
sessions, token usage, plan limits, local dev servers, system stats and a clean-up of rebuildable caches.
It is open source (MIT) at `stevenmckinnon/dashbar`. The product site lives in `site/` and is deployed to
Cloudflare at https://usedashbar.com/ as Workers static assets (`site/wrangler.jsonc`, deployed by `.github/workflows/site.yml`). The domain is on Cloudflare; Always Use HTTPS and a Redirect Rule (www to the apex) are set in its dashboard. Read `README.md` for what
the app does; this file is how to work on it.

## Where things are

What the code doesn't tell you:

- `Sources/Dashbar/` is the app. Every word on a tab comes from the pure, tested rules files (`ReadoutRules`,
  `RunwayModel`, `PromptFocus`, `OverviewRules`, `UsageRules`), never from a view. `Demo.swift` invents data for screenshots.
- `UI.Instrument` tokens are for the panel and the window. The older `UI` tokens, `Card`, `SectionHeader` and `ListRow` remain
  only for Settings, the island and the window's System page. The Usage tab's enum case is still `.agents`.
- `URLScheme.swift` installs the "open URL" Apple event handler itself, because SwiftUI drops URLs in an app whose only
  scenes are a MenuBarExtra and Settings.
- `Diagnostics.swift` (Copy Diagnostics): add a line only after checking it can carry no project or folder name, session,
  account label, token, hostname or user name.
- `Sources/DashbarStatus/` and `Sources/dashbar-cli/` are the `dashbar` command, Foundation only. `CLIStatus.swift` in the app
  writes its status file. Add a field only after checking it carries no prompt, title, session id or sign-in, and list it in
  `CLIStatusTests.allowedKeys`. `dashbar mcp` reads only that file, writes nothing to disk and never listens on a socket.
- `Sources/DashbarWidgetUI/` and `Sources/DashbarWidgets/` are the desktop widgets, fed by `WidgetBridge.swift`. Their data holds
  no sessions, workspaces, folders or servers, because a desktop widget is visible to anyone near the screen. Before changing
  them, read `.claude/skills/widgets/SKILL.md`.
- `site/agent-files.js` writes `/index.md`, `/llms.txt`, `/llms-full.txt`, the sitemap and the served skills at build time. Edit
  the words in `site/src/content.js`, `faq.js`, `policy.js` or `docs.js`, never those outputs. Keep `docs.js` in step with the
  README and the app.
- `skills/` is published to users (`npx skills add stevenmckinnon/dashbar`, and served by the site). Every field that
  `dashbar-status` names must exist in `StatusSnapshot`. Skills for working on this repo go in `.claude/skills/`.
- `release-notes/X.Y.Z.md` feeds Sparkle's dialog, the GitHub release and the site's "What's new".
- `docs/images/` is also the site's public root. After re-rendering `overview-dark.png`, run `scripts/render-og.sh`.
- `packaging/dmg/background.png` is 1x only, because macOS 27's Finder mis-sized every Retina variant.
- `packaging/homebrew/dashbar.rb` is a copy; the live cask is in `stevenmckinnon/homebrew-tap`.
- `video/` is the launch film (Remotion), with its own `package.json`. The site serves its encode as `docs/images/launch.mp4`.

## Run it

```bash
swift build                  # debug build
swift test                   # all tests; run before any commit
./build.sh --install         # local build into /Applications/Dashbar Local.app, beside the installed release
open "/Applications/Dashbar Local.app"

cd site && npm install && npm run dev   # the site, with hot reload
cd site && npm run build                # must pass before committing site changes
```

- Before calling a UI or site change done, follow `.claude/skills/verify/SKILL.md`: it has every snapshot and demo flag. Tests
  do not cover appearance, so look at a render or the running app.
- Quit a build you are testing with `pkill -x "Dashbar Local"`. Never `pkill -x Dashbar`: that quits the installed release,
  which may be the copy the user is relying on.
- In Claude Code, a Stop hook (`.claude/hooks/on-stop.sh`) runs `swift test` when Swift code has changed. CI runs the tests
  and the site build on every pull request and push to `main`.

## Touch Macs

The MacBook Pro with the PROLED XDR display has a touch screen and a Dynamic Island instead of the notch. macOS has
no API for the island, so `TouchDisplay.present` (`TouchDisplay.swift`) asks whether any screen's
`NSScreen.touchCapabilities` (macOS 27) contains `.multiTouch`, or `DASHBAR_DEMO_TOUCH=1` is set. Nobody here has that
hardware: the touch paths are checked only with the demo flag.

- The island: a new install turns it on (`Onboarding.decideAtLaunch`), except on a touch Mac, where `islandEnabled` is
  left unset (it reads as off) so Dashbar's island never sits on Apple's. A saved value is never changed, in either
  direction (`IslandSettings.enabledAtLaunch`, tested). Settings → Notifications says why under the toggle while it's off.
- The panel and the window set `\.touchFriendly` at their root. On, rows whose actions wait for a hover (Servers,
  Clean-up) always show them, and `IconButton`, `ConfirmButton`, the prompt's Allow/Deny, the gear menu and the filter's
  clear button get a 30-point hit area through `.touchTarget()`, with the drawn glyph unchanged. Overview's quick
  actions show once a row is opened with a tap, and every row's hover details always show. Off, every view must
  stay pixel-identical: compare offline renders against a build of the previous commit when touching this.

## Local builds and the release

`build.sh` makes a local build unless `DASHBAR_HARDENED=1` (only `scripts/release.sh` sets it). A local build is a
separate app so it can sit beside the installed release: `Dashbar Local.app`, bundle id `fun.dashbar.app.local`,
process name `Dashbar Local`, its own settings and cache folder, no Sparkle feed (it never offers to update), and a
version from `git describe` (like `0.4.0-3-gabc1234-dirty`). It is marked as local in the UI: a "Local" pill in the
panel header, a dot on the menu bar icon, a "LOCAL" band on the Dock icon, the popout title and Settings → About.
`BuildInfo.isLocal` (`Brand.swift`) drives all of it; offline snapshots never show the marker, so README and site
images stay clean.

## Rules

**Privacy and safety (the product's promise: it sends nothing)**
- Never add analytics, accounts or network calls to the app. The only allowed requests are Sparkle update checks to
  GitHub and the opt-in, experimental Claude plan limits request to `api.anthropic.com`.
- The website (`site/`) is served by Cloudflare and counts visits with Cloudflare Web Analytics, which uses no cookies. Its snippet is in
  `site/index.html` (the dev server drops it). Add nothing else: no other trackers, no cookies. If that changes,
  update the line about it in the site's Privacy section, so the site never claims more than is true.
- Claude plan limits come first from Claude Code's status line (`StatusLineBridge.swift`). Dashbar edits
  Claude Code's settings only when the user presses Add (or Remove), only the `statusLine` key, after a backup,
  re-reading the file just before writing, and refuses invalid JSON. The bridge script saves only `rate_limits`
  and a timestamp (never prompts, paths, session ids or tokens), must always run the user's previous status line
  unchanged, and sends nothing. Never touch the real `~/.claude` in tests or while developing: the installer
  takes the settings path as a parameter, so use temp folders.
- Answering permission prompts (`PermissionBridge.swift`, `PermissionPrompt.swift`) is the first feature that acts
  on agents. Its rules: strictly opt-in (the hook is added only when the user presses Add to Claude Code, with the
  same settings-editing care as the status line, and Remove takes out only Dashbar's handler); never auto-approve
  (the script prints a decision only for an answer file Dashbar writes when the user clicks); fail to the terminal
  prompt (timeout, Dashbar not running, a missing folder or any error print nothing and exit 0); Allow is once
  only, never `updatedPermissions` or `updatedInput`; leave `AskUserQuestion` and `ExitPlanMode` to Claude Code;
  keep the queue folder 0700, files 0600, ids 128 random bits; never copy file contents or edits into a request.
  Test the script only in temp folders with sample stdin; never wire it into the real Claude Code while developing.
  (A live check, when asked for, goes in a throwaway project's `.claude/settings.local.json` with `DASHBAR_PERMISSION_DIR`
  pointing at a temp queue, run as `claude --setting-sources project,local`. Claude Code shows its own prompt at once
  beside the hook, and an answer there does not stop the hook.)
- The keyboard and prompts (`PromptFocus.swift`, tested in `PromptFocusTests`): Return allows once and Delete denies
  only the ringed prompt (with one prompt, that one), and only while the keyboard is on it or on nothing else; never on
  a question, with nothing ringed, or while a text field has focus. The ring starts on the oldest answerable prompt and
  moves only by ↑ ↓ or a click: a prompt that arrives later never takes the ring or keyboard focus. A command shown cut
  short (over 100 characters or two lines) expands on the first activation, and only the next one allows. A prompt
  must have been on screen for `settle` (0.5 s) before a key answers it, and keys rest for `afterAnswer` (0.4 s) after
  an answer, so a double press or a prompt arriving under a key press never answers anything. Tab focus starts one
  Shift-Tab from Deny, never on Allow.
- Never read, print, log or store Claude Code's token. Dashbar only reads its Keychain entry, with
  `/usr/bin/security` as Claude Code does (the entry trusts that tool, so macOS doesn't ask; reading it directly
  asked again after every renewal, since Claude Code rewrites the entry), keeps it in memory, makes one read-only request, and never refreshes or saves the sign-in. The reading it shares between
  copies (`~/Library/Caches/Dashbar/claude-plan.json`) holds usage percentages, reset times and the plan name only.
- Google's tools (`Google.swift`, `GeminiCLI.swift`, `AntigravityApp.swift`, `AntigravityBridge.swift`): never read
  `~/.gemini/oauth_creds.json` or any sign-in, and never keep message text. The Antigravity CLI bridge saves an allow-list
  of fields (quota, plan tier, and per session: folder, model, token totals, cost, state, confirmation pending), never the
  email, conversation title or transcript path in its input; add a field only by naming it in the script. It edits only
  `statusLine` in `~/.gemini/antigravity-cli/settings.json`, on Add, after a backup, reusing `StatusLineBridge`'s editing,
  and tests run it in temp folders only. The Antigravity app's `conversation_summaries.db` is opened read-only and only
  its status columns are selected (never `title`, `preview`, `raw_summary` or the `conversations_fts` tables); a schema
  without those columns shows a warning. Antigravity plan history is always saved under a hex group key
  (`AntigravityLimits.historyKey`), never in `plan-history.json`, which older copies must still be able to read.
  Everything Google stays hidden for someone who doesn't use these tools. Colour: indigo (`UI.google`) is Google's agents.
- Codex's live sessions (`CodexSessions.swift`): live means a `codex` process holds the rollout file open (listed with
  libproc; never open or lock Codex's `thread-writer-locks`, which could make Codex refuse its own write). From the first
  line only `id`, `cwd`, `originator`, `source` and `parent_thread_id`; from the rest only the type and time of
  `task_started`, `task_complete` and `turn_aborted`, and `approvals_reviewer` from `turn_context`. Never message text. The terminal UI's background daemon
  (`--managed-daemon`) keeps a quit session's file open (seen on 0.163.0), so its session shows only while a turn runs or
  a `codex` terminal is open in its folder. With several terminals in one folder, `CodexSessions.tabs` matches each session to
  its tab from when the terminal started, the creation time in the session's id (a version 7 UUID) and `codex resume <id>` on the
  command line (compared, never kept); any doubt, such as after `/new`, and a click brings the terminal forward and picks no tab.
  Sessions that would all read "Codex" in one workspace say when they started, never Codex's thread titles, which can come from
  a prompt. (Checked live 2 Jan 2027 with 0.180.0, a temp `CODEX_HOME` and a stand-in model.) Approvals and questions aren't logged, so waiting comes from the opt-in hook (`CodexBridge.swift`): Dashbar's
  handlers in `$CODEX_HOME/hooks.json` beside the user's, all `"async": true` (Codex neither waits for them nor acts on
  their output), on `UserPromptSubmit`, `PermissionRequest`, `PostToolUse`, `Stop` and `Interrupt` (never `PreToolUse`: it
  fires with `PermissionRequest` and the two writes could race). Codex asks the user to trust new hooks at startup;
  Dashbar never writes `hooks.state`. Add backs up the file and re-reads it before writing; an unreadable file is left
  alone; Remove takes out only handlers running its script. The script writes exactly `sessionId`, `cwd`, `state` and
  `timestamp` to `~/Library/Caches/Dashbar/codex-sessions/`. A `needsYou` counts only while the log's turn runs and
  was written during it, and never while the turn's `approvals_reviewer` is `auto_review`: the hook fires before the reviewer
  decides, so it can't tell who is asked (read in 0.180.0's source, not seen live; an approval passed on to the user then reads
  as working). Codex can compress finished logs to `.jsonl.zst` (off by default in 0.180.0): Dashbar can't read those, and warns
  when one in the last 30 days was never counted. Not checked: the ChatGPT app's Codex (0.171 alpha), which doesn't load `hooks.json` at all: its Hooks page showed none.
  Checked 27 Nov 2026 with Codex 0.163.0, a temp `CODEX_HOME` and a local stand-in model server; never test against the
  real `~/.codex`.
- OpenCode (`OpenCode.swift`, `OpenCodeBridge.swift`; write the name "OpenCode" in anything people read, as opencode.ai/brand asks, and `opencode` only for the command, paths, the status file's tool id and identifiers): its database (`~/.local/share/opencode/opencode.db`, `$XDG_DATA_HOME`
  if set) is opened read-only (`mode=ro`, else `immutable`), only if it exists, and never created. From session tables
  (`session`, `session_v2`) select only `id`, `directory`, `parent_id`, `fork_session_id` and `time_*` columns; from message
  tables (`message`, `session_message`) only `session_id`, `type`, `time_*` and, through `json_extract` on `data`, the role,
  model, token counts, cost and times. Never `title`, `slug`, `summary_*`, `metadata`, `permission`, message text or content,
  or the `part`/`session_part` tables. `OpenCodeColumnGuardTests` checks every statement: add a field only by adding it
  there on purpose. A store with both layouts reads a session from `session_v2` only. An unknown schema shows a warning.
  The plugin (`dashbar.js` in `~/.config/opencode/plugins/`) is added only on Add and Remove deletes only a file starting
  with its marker (a `dashbar.js` someone else wrote is left alone). It writes exactly `session_id`, `directory`, `state`
  (working, idle, needsYou) and `written_at` per session to `~/Library/Caches/Dashbar/opencode-sessions/` (folder 0700,
  files 0600); never prompt text, tool input, titles or what a permission asks; never answers a permission; every call
  inside `try`, so it can't break OpenCode. Its state machine runs in tests in JavaScriptCore, on sample events carrying
  private text; the installer runs in temp folders only. Colour: neutral grey (`UI.neutralTool`), no new hue. No plan
  limits, so no strip. Everything OpenCode stays hidden without its database or process.
- GitHub Copilot, CLI and VS Code agent (`CopilotCLI.swift`, `CopilotBridge.swift`; "GitHub Copilot" on cards, "GitHub
  Copilot (CLI and VS Code agent)" as the Integrations heading, "Copilot" in compact session lines, `copilot` for the status
  file's tool id and identifiers). Copilot's agent in VS Code (`copilot-runtime`, `client_name: vscode-agent-host`) and the
  Copilot app (`github/autopilot`) write the same session folders and are shown too; a session is live while the pid in its
  `inuse.<pid>.lock` is alive, whatever it's called (folder and time are the fallback for a `copilot` with no lock), and a
  folder with only lock files is ignored. Copilot's hooks run in VS Code as well (seen on a real session). Its folder is `$COPILOT_HOME` else `~/.copilot`.
  From `session-state/<id>/` Dashbar reads only: folder names, file dates and sizes, `inuse.<pid>.lock` names, the top-level
  `cwd:` and `client_name:` lines of `workspace.yaml` (never `summary` or `name`), each event's `type` in the last 64 KB of
  `events.jsonl` (for working, waiting or idle), from `session.usage_record` lines only `data.usage.model`, `inputTokens`,
  `outputTokens`, `cacheReadTokens` and `cacheWriteTokens` (usage while a session runs), and from `session.shutdown` lines
  only `modelMetrics` (requests and token counts per model), `totalPremiumRequests` and `currentModel`, both found by a
  byte match before any parsing. A shutdown's totals replace that session's records since its previous shutdown (never
  both). Sessions filed under `~/.copilot/chats/` (VS Code with no folder) aren't workspaces, as OpenCode's folderless
  sessions aren't; their usage counts under "Copilot chat". Never message
  text, prompts, tool arguments or results, `codeChanges` file paths or any sign-in. Shutdown totals are cumulative across
  resumes, so only their growth is booked; a format warning shows only when every recent usage line failed. A folder with no `events.jsonl` is a session where nothing was
  typed (Copilot writes the log once a prompt is sent; checked on a real Mac), an empty scaffold or one being set up: it
  counts as no usage, not unknown, and never warns. No cost (plan-billed) and no plan limits:
  premium-request quotas need GitHub's API, and Dashbar adds no network calls. The hook is `dashbar.json` in
  `~/.copilot/hooks/` (Dashbar's own file, never anyone else's): added only on Add; Remove deletes it only if every
  command in it is Dashbar's, and a foreign or invalid `dashbar.json` is left alone. It uses only `sessionStart`,
  `userPromptSubmitted`, `postToolUse`, `notification` (`permission_prompt`, `elicitation_dialog`), `agentStop` and
  `sessionEnd` (never `preToolUse` or `permissionRequest`, where a hook's output or failure decides something). Its script
  writes exactly `sessionId`, `cwd`, `state` (working, idle, needsYou, ended) and `timestamp` to
  `~/Library/Caches/Dashbar/copilot-sessions/` (folder 0700, files 0600), never reads `prompt`, `initialPrompt`, `toolArgs`,
  `toolResult`, `transcriptPath` or a notification's `message`, prints nothing and always exits 0. Tests run it only in temp
  folders with sample stdin carrying private text, and run the reader on fixture folders; never the real `~/.copilot`.
  When checking a real session, read event `type` names only (a script printing names and counts), never anything else.
  Colour: neutral grey (`UI.neutralTool`; `UI.copilotHistory`, a lighter grey, where it stacks beside OpenCode).
- "Show in Dashbar" (`ToolVisibility.swift`): every tool but Claude Code has a switch, first in its Integrations section
  (Google's three tools share one). Off is saved as `hiddenTools` in UserDefaults (never from a `--demo` run, which uses
  `DASHBAR_DEMO_HIDDEN` in memory). Off means its collectors are not called (`Worker.otherSessions`, `scanUsage`), its paths
  aren't watched, and `LiveResult.hiding` / `UsageResult.hiding` / `Store.applyVisibility` drop anything it had, so it is
  gone from workspaces, Usage, History (Codex's and Antigravity's plan cards too), limits and alerts, notifications, the
  island, the menu bar, widgets and the status file. Plugins, hooks and status lines stay installed. Codex hidden also
  drops its Overview limits strip row and "other AI tools" chip.
- The jump shortcut (`JumpToAgent.swift`) only brings an app forward, through `HostApp.open` as a session click does. It
  never answers a permission prompt or types into a session. No shortcut by default; each copy registers only its own
  saved one. Two processes can register the same Carbon hot key without an error (seen on macOS 27), so a clash with
  the other copy is found by reading that copy's preferences, and one with another app can't be detected at all.
- `dashbar://jump` (`URLScheme.swift`) runs the same `Store.jumpToAgent` as the shortcut, with the same limits: it brings
  an app forward and nothing else, answers no prompt, takes no other command or parameter (a query is ignored) and hands
  nothing back to whoever opened it, since any app or web page can open a URL. The release registers `dashbar`, a local
  build `dashbar-local` (build.sh), so the two copies never share one scheme. Add a command only if it is as harmless.
- Orca (`OrcaJump` in `Features.swift`) is the only app whose own command Dashbar runs (beside `osascript` for the
  terminals, below): on a click that goes back to a session
  in Orca, it runs the `orca` inside the Orca.app found above that session (never one from PATH) as exactly
  `worktree activate --worktree path:<root> --json`, with only `PATH` and `HOME` in its environment, reads nothing back,
  and stops it after 5 seconds; Orca is brought forward as before either way. Never on a timer or a notification arriving,
  never any other subcommand, and never to send input to a session. A session in an Orca terminal pane runs under its
  `Orca Agents.app` daemon, which `HostApp.resolvingDaemon` turns back into Orca.app.
- Terminal, iTerm2 and Ghostty (`TerminalFocus.swift`): on the same click, and only then, after the app has come forward,
  Dashbar reads the session's controlling tty with libproc and runs `/usr/bin/osascript` with one of its fixed scripts and
  the tty (checked to be `/dev/ttysN`) as the only argument, never in the script's text, with only `PATH` and `HOME`,
  reading nothing back, stopped after 60 seconds. The scripts read only each tab's `tty` and only select, focus or raise:
  never a title, contents or working directory, and never input text, keys, new tabs or closing anything
  (`TerminalFocusTests` checks the words). macOS asks once per terminal whether Dashbar may control it (the app's
  `NSAppleEventsUsageDescription` and its `automation.apple-events` entitlement, both in `build.sh`); a refusal only
  leaves the app as it came forward. A session under tmux has no app above it, so it isn't covered.
- T3 Code and the Claude app (`HostLinks.swift`): on the same click, and only then, off the main thread, Dashbar finds the
  link to that Claude Code session's conversation. T3: the one line of `~/.t3/userdata/environment-id`, and from
  `statev2.sqlite` (opened `mode=ro`, never created) only `thread_id`, matched on the provider thread's
  `nativeThreadRef.nativeId` (`orchestration_v2_projection_provider_threads`) or, for threads T3 imported from its older
  store, the resume cursor's `resume` (`provider_session_runtime`), giving `t3code://threads/<environment>/<thread>`. Claude: the `local_*.json` file names under
  `~/Library/Application Support/Claude/claude-code-sessions/` (two folders deep) and a byte match for
  `"cliSessionId":"<id>"` or `"lastAssistantCliSessionId":"<id>"`, never parsing or keeping the rest (it holds prompt
  suggestions), giving `claude://code/continue?session=<local id>`. Nothing is cached or kept. Neither link is documented:
  a miss only leaves the app as it came forward. Tests (`HostLinksTests`) use fixtures with private stand-ins, never the
  real folders.
- Clean-up only moves rebuildable folders (`node_modules`, `.next`, build output, DerivedData) to the Trash
  after confirmation. Never delete permanently.
- Clean-up's batch move (`CleanupMove` in `PanelCleanup.swift`, tested): the ticked folders go after the one
  confirmation, each in turn, through `FileManager.trashItem`. Just before each, `CleanupMove.isSafe` checks it is
  still what the scan found: a real folder (not a link) named as its kind, a kind Clean-up looks for, never at the top
  of the disk or inside the Trash, DerivedData only in its own place. A folder that fails the check stops the move
  there, so nothing after a surprise is touched; one the Trash refuses is noted and the rest carry on, and the notice
  names them.
- Do not scan outside the user's chosen folders and the project's own folder for icons.

**Code**
- Swift 6 toolchain in Swift 5 language mode. No new dependencies without a clear reason; Sparkle is the only one.
- Collectors read incrementally and cache (see the Performance notes in CONTRIBUTING.md). Do not spawn `lsof` or
  `ps`; use libproc. Keep the panel cheap when it is closed.
- When Claude Code or Codex change their log format, show a warning. Never silently report zero.
- Add or update a test for any parser, grouping or summary change. Tests use fixtures, never the real
  `~/.claude` or `~/.codex`.

**Design (app and site)**
- Colour carries meaning. Green means a working agent, amber means something needs your attention soon (an agent
  waiting for you, a limit on course to run out; `UI.attention`), orange is Claude, teal is Codex, red is a problem
  (an error, a limit used up). Indigo is Google's agents (Gemini CLI, Antigravity), `UI.google`. OpenCode, GitHub Copilot CLI and any later tool are neutral grey (`UI.neutralTool`).
  Do not add decorative tints, gradients or coloured icon tiles. Workspace tiles show the project's own icon
  or a neutral monogram.
- The panel speaks one language, Instrument (the mocks are in `dashbar-design/instrument/`). No cards: space and
  alignment group things. Every tab, and every page of the window, opens with one readout through `RulesReadout`: a
  sentence of at most two lines, one large figure, sometimes a band (a prompt's countdown, the CPU trace). Lists are
  `PanelRow`s under a `PanelHeading`: one line each, two only for an agent that is working or waiting, with `detail` on a
  hover or the keyboard (always shown when `touchFriendly`). Plan limits are `PanelLimitLine`s (bars), which open into a
  `Runway` and a verdict in words. Keys are not drawn (except on a prompt's buttons and Clean-up's move button): tooltips,
  the README and the site's docs list them, so update those when a key changes. On Overview,
  state decides order (Needs you, Working, Just finished, then Idle) and each group's heading says the state in words.
  Sentences use only what the app knows (tool, state, counts, names, times), never what an agent is doing, and their
  words come from the rules files (`ReadoutRules`, `RunwayModel`, `OverviewRules`, `UsageRules`), never from a view.
  Space between groups is at least twice the space inside one (`UI.Instrument.Panel.groupGap`, `.Readout`,
  `.Page.sectionGap`), without loosening the rows. Spacing, sizes, type, radii and colours come from the `UI.Instrument`
  tokens (`Step`, `Size`, `Font`, `Row`, `Radius`, `Window`, `Page`) only, never a literal. One colour per tool
  everywhere (panel, window, island, Settings, widgets), each at least 4.5:1 as text in both themes.
- Calm pages: say each fact once, one main thing per page, details on demand (a click or a hover), nothing empty takes
  space. The window's Overview (`WindowOverviewPage`), workspace pages (`WorkspaceDetailPage`), History and its Usage page
  (`UsagePage`; the panel's tab is `UsagePanel`) and the panel's five tabs are done this way; the window's Servers, System and Clean-up pages are the panel's tabs (`PageHeading`, `Page.sectionGap`); live limits belong to Usage, never to History. The design is in
  `docs/superpowers/specs/2026-12-31-calmer-pages-design.md`.
- Demo and screenshot data is invented (`Demo.swift`). Never put a real project name, path or token in
  anything that gets published.
- The site is content first: no gradients, glows, shadows at rest, mono labels or eyebrows. One typeface
  (Instrument Sans). Respect `prefers-reduced-motion`. Every demo plays once and has a Replay pill.
- Do not invent facts on the site: no user counts, quotes, star counts or prices. FAQ answers must state
  what the app really does today.
- The site's only code is `site/worker/index.js`, and it runs only for `/` (`run_worker_first`): agents that ask for `text/markdown` get `/index.md`, and both answers carry a `Link` header (Markdown copy, `llms.txt`, sitemap). Keep everything else static, so traffic spikes never use Worker requests (the free plan allows 100,000 a day). Headers for static files go in `docs/images/_headers`. Agents also find the Markdown copy through `llms.txt` and the `<link rel="alternate">` in `index.html`.
- Site demos mirror the app. When a visual in the app changes (tiles, header icons, card layout), update
  `site/src/demos/` to match, then re-render `docs/images/` (and `og.png` with `scripts/render-og.sh`) and re-check the demos' heights.

## Release

Only when the user asks, following `.claude/skills/release/SKILL.md`. A release publishes publicly and cannot be quietly undone.
Never commit, paste or print the Sparkle signing key.

## Working style

- Do not commit, push, tag, release or change repository settings unless asked. Do not leave scratch files
  (mocks, temp renders) in the repo.
- Report what was and was not verified. If you did not look at something, say so.
