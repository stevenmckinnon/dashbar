// The docs page at /docs: the `dashbar` command and what each integration in Settings changes. DocsPage.jsx renders
// it, and at build time vite.config.js writes the same text into docs.html (for readers without JavaScript) and
// agent-files.js into /docs.md and /llms-full.txt. Every statement must be true of the app today: check README.md,
// Sources/Dashbar and Sources/DashbarStatus/CLI.swift (the command's --help) before changing one.
// Blocks: { text }, { list }, { code, lang }, { h3 }, { facts: [[label, text]…] } (what an integration changes, saves
// and puts back) and { table: { head: […], rows: [[…]…] } }. Text may use **bold**, `code` and [links](https://…).
// A section with `parent` nests under that section in the page's contents.
import { REPO } from "./content.js";
import { richHtml } from "./policy.js";

export const DOCS_URL = "https://usedashbar.com/docs";

/** How to uninstall, on /docs/settings and in the install skill for agents (agent-files.js). */
export const UNINSTALL = "If you added Dashbar to Claude Code’s or the Antigravity CLI’s status line, added it to OpenCode or GitHub Copilot, or turned on permission prompts, press Remove for each in Settings, under Integrations, first, so their settings go back to how they were. Then quit Dashbar and drag it to the Trash. With Homebrew, run `brew uninstall --cask dashbar`, and add `--zap` to remove its settings, data and caches too.";

export const DOCS = {
  title: "Docs",
  description: "How to use Dashbar’s dashbar command in tmux, shell prompts and scripts, and what each integration in Settings changes, saves and puts back.",
  lede: "Dashbar works as soon as you open it: it reads what your agents already write on your Mac. These pages cover the parts you set up yourself: the `dashbar` command for status bars and scripts, and the integrations in Settings that change another tool’s settings, what each one saves and how Remove puts things back.",
  sections: [
    {
      id: "cli",
      heading: "The dashbar command",
      blocks: [
        { text: "Dashbar comes with `dashbar`, a small command that prints what Dashbar knows, for tmux status bars, shell prompts and scripts. It reads a status file the running app keeps up to date and never reads agent logs itself, so it costs nothing, and Dashbar has to be running." },
        { h3: "Install it" },
        { text: "Homebrew links it for you. With the DMG, link it yourself, or copy the same command from Settings, under Integrations, Command-line tool:" },
        { code: "sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/Dashbar.app/Contents/Helpers/dashbar /usr/local/bin/dashbar", lang: "sh" },
        { h3: "Commands" },
        { table: { head: ["Command", "What it prints"], rows: [
          ["`dashbar` or `dashbar status`", "Agents that need you, agents working and idle, every plan limit (the one closest to running out first, with its pace: when it runs out, or about how much will be used at reset), today’s tokens and dev servers. If Claude Code is in use but its plan limits aren’t set up, it says what to press."],
          ["`dashbar line`", "One line for a status bar or prompt. Add `--ascii` where `⚠` and `·` don’t draw. An arrow (`↑`, or `(!)` with `--ascii`) after a limit means it’s on course to run out, and `(old)` that the figure is kept from an earlier reading. A tool whose reading failed shows as `Claude: no reading` rather than dropping out (`dashbar status` says why)."],
          ["`dashbar status --json`", "The same status as JSON, with each limit’s pace worked out when you ask, about how much will be used at reset while it’s on course (`atReset`), and for weekly limits today’s share (`todayShare`) and what today has used (`usedToday`). `notSetUp` names the tools whose plan limits Dashbar could read but isn’t set up to: `claude` while Claude Code is in use and neither way of reading its limits is on."],
          ["`dashbar check [<limit>]`", "Whether there’s room for heavy work, as an exit code: `0` if no chosen limit is on course to run out, used up or within `--needs` points of full (10 by default, so 90% used is too much), `1` if one is, with a line for each saying why and when it resets, `5` if Dashbar can’t tell (it says what to do). A limit is a provider (`claude`, `codex`, `antigravity`) or a provider and window (`claude/5h`, `claude/weekly`); with none, every limit counts. Every account’s limits count unless `--account` names one, and with more than one account the answer says which were read. A “There’s room” answer also says when a limit is on course to be 90% or more used at reset."],
          ["`dashbar wait reset <limit>`", "Waits, printing nothing, until that limit’s window has reset, then prints one line. It waits for one limit, so with more than one account name one with `--account`."],
          ["`dashbar wait limit <limit> --below <percent>`", "Waits until every chosen limit, every account’s unless `--account` names one, is below that percentage. A reading that’s old or failed, or updates paused, keeps it waiting."],
          ["`dashbar wait idle [--folder <path>]`", "Waits until no agent is working, or none in that folder. Every agent counts, including one that runs it. If it gives up, it says how many are still working and with which tools."],
          ["`dashbar mcp`", "Runs an MCP server for your agents, with the same status, check and wait as tools. See MCP server, below."],
          ["`--timeout <time>`", "With `wait`: gives up after `90` seconds, `30m`, `2h` and so on, with exit status `1`. A wait reads the status every 3 seconds and stops at once if Dashbar quits."],
          ["`--local`", "Reads a local build (Dashbar Local) instead of the release. Without it, the release is read if it’s running, otherwise the local build."],
          ["`--help`, `--version`", "How to use it, and its version. `dashbar <command> --help` shows one command’s usage and options."],
        ] } },
        { code: "$ dashbar\nNeeds you\n  billing-api  Claude · needs permission · 32s\nWorking\n  storefront-web  Claude · 4m · 3 subagents\nIdle\n  docs-site  Claude · 1h 35m\nPlan limits\n  Claude 5-hour  55% · resets in 2h 11m · about 98% used at reset\n  Claude Weekly  38% · resets Thu 06:02 · about 76% used at reset\n  Codex Weekly   34% · resets Thu 20:26 · about 82% used at reset\nToday\n  Claude 152.7M tokens · Codex 9.5M tokens\nServers\n  storefront-web  :3000 node\n\n$ dashbar line\n⚠ 1 needs you · 1 working · Claude 5h 55%", lang: "console" },
        { code: "$ dashbar check claude\nClaude 5-hour at 92%: 8% left, on course to run out about 19:13, resets in 1h 5m.\n\n$ dashbar wait reset claude/5h --timeout 3h && echo \"limit reset\"\nClaude 5-hour reset at 19:58.\nlimit reset", lang: "console" },
        { h3: "Exit status" },
        { text: "If Dashbar isn’t running, `dashbar` prints nothing on standard output, says why on standard error and exits non-zero, so a status bar shows nothing rather than old figures." },
        { table: { head: ["Code", "Means"], rows: [
          ["`0`", "Printed the current status, there’s room (`check`) or the wait is over."],
          ["`1`", "`check`: not enough room. `wait`: gave up when `--timeout` passed."],
          ["`2`", "Dashbar hasn’t saved a status yet. Open Dashbar 0.7.1 or later."],
          ["`3`", "Dashbar isn’t running."],
          ["`4`", "The status file can’t be read."],
          ["`5`", "`check` or `wait` can’t tell: no such limit, a tool switched off in Dashbar, plan limits not set up, old or couldn’t be read, or updates paused. Standard error says why and what to do."],
          ["`64`", "An unknown command or option, or one missing, such as `--account` for `wait reset` with more than one account."],
        ] } },
        { h3: "In tmux" },
        { text: "In `~/.tmux.conf`. tmux reruns it every `status-interval` seconds." },
        { code: "set -g status-right '#(dashbar line --ascii)'\nset -g status-interval 10", lang: "tmux" },
        { h3: "In your zsh prompt" },
        { text: "In `~/.zshrc`:" },
        { code: "setopt prompt_subst\nRPROMPT='$(dashbar line 2>/dev/null)'", lang: "zsh" },
        { h3: "In Starship" },
        { text: "In `~/.config/starship.toml`:" },
        { code: "[custom.dashbar]\ncommand = \"dashbar line\"\nwhen = \"command -v dashbar\"\nformat = \"[$output]($style) \"", lang: "toml" },
        { h3: "In Claude Code’s status line" },
        { text: "`dashbar line` works as Claude Code’s [status line](https://code.claude.com/docs/en/statusline) command too:" },
        { code: "\"statusLine\": {\"type\": \"command\", \"command\": \"dashbar line\"}", lang: "json" },
        { text: "If Dashbar’s plan limits bridge is already in your status line, press Remove in Settings, under Integrations, set the status line to `dashbar line`, then press Add to Status Line again. The bridge runs your status line after saving the limits, so both work." },
        { h3: "For your agents" },
        { text: "Agents that can run commands can check `dashbar status --json` themselves: your plan limits before heavy or parallel work, dev servers already running before starting another, and other agents working in the same folder. The [dashbar-status skill](https://github.com/stevenmckinnon/dashbar/blob/main/skills/dashbar-status/SKILL.md) tells them when to check and what to do with what they find. It only reads. Add it with the [skills](https://skills.sh) command, which asks which of your agents to add it to:" },
        { code: "npx skills add stevenmckinnon/dashbar --skill dashbar-status", lang: "sh" },
        { text: "Or put the [file](https://usedashbar.com/.well-known/agent-skills/dashbar-status/SKILL.md) in your agent’s skills folder yourself, such as `~/.claude/skills/dashbar-status/` for Claude Code." },
        { h3: "MCP server" },
        { text: "`dashbar mcp` runs a [Model Context Protocol](https://modelcontextprotocol.io) server, for agents that find tools more readily than commands. Its three tools only read, and give the same answers as the commands: `status` (the same JSON as `dashbar status --json`), `check` (`room`, `not-enough` or `cant-tell`, with the same words) and `wait` (for a reset, a limit or idle agents; it gives up after 50 seconds by default, at most 600, and the agent calls it again to keep waiting). Like the commands, they read every account’s limits unless the agent names one. `check` and `wait` always answer with one of their words, even when Dashbar isn’t running (`cant-tell`, saying why)." },
        { text: "It runs only while the agent that started it is talking to it, over standard input and output: no network and no listening port. Like the command, it reads only the status file. Add it to your agent’s MCP servers with the command `dashbar` and the argument `mcp`, or the full path to the command inside `Dashbar.app` if `dashbar` isn’t on the agent’s `PATH`. The key that holds the servers differs between clients:" },
        { code: "{\n  \"mcpServers\": {\n    \"dashbar\": { \"command\": \"dashbar\", \"args\": [\"mcp\"] }\n  }\n}", lang: "json" },
        { text: "In Claude Code:" },
        { code: "claude mcp add --transport stdio dashbar -- dashbar mcp", lang: "sh" },
        { h3: "The status file" },
        { facts: [
          ["File", "`~/Library/Caches/Dashbar/CLI/status.json`, readable only by you."],
          ["Holds", "Each session’s tool, state, workspace folder and how long it’s been in that state, plan percentages and reset times, today’s token counts and dev server ports."],
          ["Never", "Prompts, session titles, session ids, permission request details or sign-ins."],
          ["Updated", "Only when something in it changes, at most every 3 seconds. Servers are as of the last time Dashbar read ports, which it does while its panel or window is open, and `dashbar` leaves out any that have stopped since."],
        ] },
      ],
    },
    {
      id: "integrations",
      heading: "Integrations",
      blocks: [
        { text: "Everything here is off until you press Add in Settings, under Integrations. Each one changes a single setting or adds a single file of the other tool’s, and Remove takes out only what Dashbar added. None of them sends anything, and none answers anything for you." },
      ],
    },
    {
      id: "claude-limits",
      parent: "integrations",
      heading: "Claude plan limits",
      blocks: [
        { text: "Claude Code passes your 5-hour and weekly usage to its [status line](https://code.claude.com/docs/en/statusline) after each reply, on Pro, Max and Ultra plans. **Add to Status Line** points that status line at a small script that saves the usage, then runs the status line you had before, with the same input, so it looks the same." },
        { facts: [
          ["Changes", "The `statusLine` key in `~/.claude/settings.json` (or `$CLAUDE_CONFIG_DIR/settings.json`), after a backup in `~/Library/Application Support/Dashbar/Backups`."],
          ["Script", "`~/Library/Application Support/Dashbar/claude-statusline-bridge.sh`."],
          ["Saves", "Only the `rate_limits` part and the time, to `~/Library/Caches/Dashbar/claude-statusline.json`. Never prompts, paths, session ids or tokens."],
          ["Remove", "Puts your previous status line back exactly."],
        ] },
        { text: "The reading is as fresh as your last Claude Code reply, and Dashbar says how old it is." },
        { h3: "The older, experimental way" },
        { text: "Off by default, under Experimental in Integrations. Dashbar reads Claude Code’s sign-in from the Keychain with macOS’s `security` tool, as Claude Code does, and makes the same read-only request to `api.anthropic.com` as Claude Code’s `/usage`, at most every 5 minutes. It never refreshes or stores the sign-in. With both on, Dashbar shows the newer reading and doesn’t ask while the status line’s is current. The status line way is recommended: it sends nothing." },
      ],
    },
    {
      id: "permissions",
      parent: "integrations",
      heading: "Answering permission prompts",
      blocks: [
        { text: "When Claude Code is about to ask you to allow a tool, Dashbar shows what it wants to do (the command, file or address) under that session, in the window, on the island and on the notification, with **Allow once** and **Deny**. **Add to Claude Code** turns it on." },
        { facts: [
          ["Changes", "Adds one [`PermissionRequest` hook](https://code.claude.com/docs/en/hooks#permissionrequest) to `~/.claude/settings.json`, after a backup, keeping any hooks you have."],
          ["Script", "`~/Library/Application Support/Dashbar/claude-permission-bridge.sh`. It leaves the request in `~/Library/Application Support/Dashbar/Permissions`, readable only by you, with file contents and edits left out, and waits up to 5 minutes (adjustable) for your answer."],
          ["Remove", "Takes out only Dashbar’s hook."],
        ] },
        { list: [
          "**Never answers by itself.** If you don’t answer, Dashbar isn’t running or anything goes wrong, it prints nothing and the terminal prompt is the one that counts. Claude Code keeps its own prompt up the whole time, so you can answer in either place.",
          "**Allow once** adds nothing to your permission rules. **Deny** tells Claude you said no. **Open session** hands the prompt back to the terminal.",
        ] },
        { text: "Dashbar can only answer prompts Claude Code would show you anyway. With more than one account, Integrations lists each one, and Add puts the hook in that account’s own settings." },
      ],
    },
    {
      id: "antigravity",
      parent: "integrations",
      heading: "Antigravity CLI",
      blocks: [
        { text: "For Antigravity’s 5-hour and weekly limits per model group, its usage and its sessions, **Add to Status Line** under Antigravity CLI points its [status line](https://antigravity.google/docs/cli/statusline/) at a small script, which then runs your own status line as before." },
        { facts: [
          ["Changes", "The `statusLine` key in `~/.gemini/antigravity-cli/settings.json`, after a backup."],
          ["Saves", "The plan quota and tier, and each session’s folder, model, token totals, estimated cost and state, to `~/Library/Caches/Dashbar/antigravity-*`. Never your email, conversation titles or transcripts."],
          ["Remove", "Puts your previous status line back exactly."],
        ] },
        { text: "The Antigravity app and Gemini CLI need nothing added: Dashbar reads them as they are." },
      ],
    },
    {
      id: "opencode",
      parent: "integrations",
      heading: "OpenCode",
      blocks: [
        { text: "Dashbar shows OpenCode’s sessions and usage from its database without any setup. To see when a session is waiting for you, **Add to OpenCode** adds a plugin." },
        { facts: [
          ["Adds", "One file, `dashbar.js`, in `~/.config/opencode/plugins/`."],
          ["Saves", "Only each session’s id, folder, state (working, idle or waiting for you) and time, to `~/Library/Caches/Dashbar/opencode-sessions/`. Never prompts, tool input or titles."],
          ["Answers", "Never. It doesn’t answer permissions."],
          ["Remove", "Deletes the file, and only if Dashbar wrote it."],
        ] },
      ],
    },
    {
      id: "codex",
      parent: "integrations",
      heading: "Codex",
      blocks: [
        { text: "Dashbar shows Codex’s sessions as working or idle, and its usage and plan limits, without any setup. Codex doesn’t log when it’s waiting for your approval, so to see that, **Add to Codex** adds a hook, using Codex’s own hooks. Codex asks you to trust it the next time it starts. It works with Codex in the terminal; the ChatGPT app’s Codex doesn’t load it yet, so its sessions show working or idle only. While Codex’s automatic review answers approvals, a session stays working, even if the review passes one on to you." },
        { facts: [
          ["Adds", "Dashbar’s entries to `~/.codex/hooks.json` (`$CODEX_HOME/hooks.json` if set), beside any hooks of yours. A copy of the file from before is kept in `~/Library/Application Support/Dashbar/Backups`."],
          ["Saves", "Only each session’s id, folder, state and time, to `~/Library/Caches/Dashbar/codex-sessions/`. Never prompts, commands or output."],
          ["Answers", "Never. Codex runs the hook without waiting for it and ignores anything it prints, so it can’t approve or deny anything."],
          ["Remove", "Takes out only Dashbar’s entries, and deletes the file if they were all it held."],
        ] },
      ],
    },
    {
      id: "copilot",
      parent: "integrations",
      heading: "GitHub Copilot",
      blocks: [
        { text: "Dashbar shows Copilot’s sessions, in the terminal and as VS Code’s agent, and their usage without any setup. To see a session that needs you the moment it asks, **Add to Copilot** adds a hook, using Copilot’s own hooks." },
        { facts: [
          ["Adds", "One file, `dashbar.json`, in `~/.copilot/hooks/` (`$COPILOT_HOME/hooks/` if set)."],
          ["Saves", "Only each session’s id, folder, state and time, to `~/Library/Caches/Dashbar/copilot-sessions/`. Never prompts, tool arguments or results."],
          ["Answers", "Never. It doesn’t answer permissions."],
          ["Remove", "Deletes the file, and only if every command in it is Dashbar’s."],
        ] },
      ],
    },
    {
      id: "go-back",
      heading: "Going back to a session",
      blocks: [
        { text: "Click a session, its app’s button beside a workspace, a notification or the island, or press the jump shortcut, and Dashbar brings back the app the session runs in. In six apps it goes further and opens that session’s own tab, workspace or conversation. There’s nothing to set up." },
        { table: { head: ["Runs in", "A click opens", "How"], rows: [
          ["VS Code, another terminal or another app", "That app. An editor opens the project’s folder.", "Dashbar finds the app above the session’s process."],
          ["Terminal, iTerm2 or Ghostty", "That session’s tab", "AppleScript: Dashbar asks the terminal to select the tab whose terminal device is the session’s. macOS asks once whether Dashbar may control it; if you say no, the app still comes forward. With several Codex sessions in one folder, Dashbar picks a tab only when it’s sure which one is the session’s."],
          ["Orca", "That session’s workspace", "Dashbar runs Orca’s own `orca` command, `orca worktree activate`, from inside Orca."],
          ["T3 Code", "That thread", "A `t3code://` link. Dashbar reads T3’s environment id and, from its database opened read-only, only the id of the thread that belongs to the session."],
          ["Claude, the app", "That Code conversation", "A `claude://` link. Dashbar finds which of the app’s Code session files holds the session’s id, without reading the rest of the file."],
        ] } },
        { text: "Dashbar only looks these up when you click, keeps nothing, and never reads titles, messages or prompts. Links these apps don’t document can change: if one stops working, the app still comes forward as before." },
      ],
    },
    {
      id: "window",
      heading: "The Dashbar window",
      blocks: [
        { text: "Press **⌃⌥D**, or the arrow at the top of the panel, to open the Dashbar window: the panel’s pages, History and every running workspace in a sidebar. A pin keeps it on top of other windows." },
        { text: "A workspace’s page shows its agents and their subagents, its dev servers, and its CPU, memory and energy with the processes behind them. Point at a row for its details. It never starts anything. It acts only when you click: stopping a server, quitting a process after you confirm, or moving a workspace’s caches to the Trash." },
      ],
    },
    {
      id: "widgets",
      heading: "Widgets",
      blocks: [
        { text: "Add them from the desktop: right-click it, choose **Edit Widgets** and look for Dashbar. There are seven." },
        { table: { head: ["Size", "Shows"], rows: [
          ["Small", "One tool each: Claude’s, Codex’s or Antigravity’s plan limits and when they reset, or OpenCode’s or GitHub Copilot’s tokens today."],
          ["Medium", "Every tool’s limits with how many agents are working, or each tool’s tokens today with the estimated cost."],
        ] } },
        { text: "macOS refreshes them about every 15 minutes, sooner when Dashbar’s figures change, so they are not live. When Dashbar isn’t running they dim and say since when. A tool switched off in Show in Dashbar is left out, and its own widget says so." },
        { text: "They read only the plan limits, agent counts and daily totals Dashbar saves for them, never project names, folders or sessions." },
      ],
    },
    {
      id: "shortcuts",
      heading: "Keyboard shortcuts",
      blocks: [
        { table: { head: ["Shortcut", "What it does"], rows: [
          ["`⌃⌥D`", "Opens the Dashbar window. You can turn it off in Settings → General."],
          ["Your own", "Jumps to the agent that needs you: it brings forward the app of the session that has waited longest for you, or the one that finished last. It has no keys until you choose some in Settings → General."],
        ] } },
        { text: "Codex sessions count once they finish, and when they’re waiting for you once you’ve added Dashbar to Codex." },
        { h3: "In the menu bar panel" },
        { table: { head: ["Key", "What it does"], rows: [
          ["`1` to `5`, or `⌘1` to `⌘5`", "Switches tabs: Overview, Usage, Servers, System and Clean-up."],
          ["`⌘K`", "Filters the list you’re on. From Usage it filters Overview’s workspaces."],
          ["`↑` `↓`", "Moves through the rows on Overview, Usage and Clean-up."],
          ["`↩`", "Opens the row on Overview and Usage. On a permission prompt, allows it once."],
          ["`⌫`", "On a permission prompt, denies it. On Clean-up, asks to move what’s ticked, or the row you’re on, to the Trash."],
          ["`⌘O`", "Opens the permission prompt’s session."],
          ["`←` `→`", "On Usage, changes the range: today, 7 days or 14."],
          ["Space", "On Clean-up, ticks the row."],
        ] } },
        { text: "Scripts and other apps can jump too, by opening `dashbar://jump` (in Terminal, `open dashbar://jump`). It does what your shortcut does, even with no shortcut set, and only brings an app forward: it never answers a prompt or hands anything back." },
      ],
    },
    {
      id: "accounts",
      heading: "More than one account",
      blocks: [
        { text: "If you run Claude Code with [`CLAUDE_CONFIG_DIR`](https://code.claude.com/docs/en/authentication#log-in-with-multiple-accounts) (say `~/.claude-work` beside `~/.claude`) or Codex with `CODEX_HOME`, add each folder in Settings, under Accounts. Dashbar suggests `~/.claude-*` and `~/.codex-*` folders with logs, looking only at the top of your home folder." },
        { text: "It reads every account’s sessions and usage and names them by account once there’s more than one. Each Claude account has its own Add to Status Line in Integrations, so its plan limits come from its own status line." },
      ],
    },
    {
      id: "show",
      heading: "Hiding a tool",
      blocks: [
        { text: "Every tool other than Claude Code has a **Show in Dashbar** switch at the top of its section in Integrations (Gemini CLI and Antigravity share one). Off hides it everywhere: workspaces, Usage, History, limits, notifications, the island, the menu bar, widgets and the `dashbar` command. Dashbar stops reading its files at all. Anything you added to it stays installed, and switching it back on brings everything back." },
      ],
    },
    {
      id: "remove",
      heading: "Uninstalling cleanly",
      blocks: [
        { text: UNINSTALL },
        { text: `What Dashbar reads and keeps on your Mac, folder by folder, is in the [privacy policy](/privacy). The source is [on GitHub](${REPO}).` },
      ],
    },
  ],
};

/** The docs' pages: /docs is the overview, and each of these is /docs/<slug>, made of the sections it names. Every
 * section is on exactly one page (checked below), so the Markdown copy, which has them all, stays complete. */
export const DOCS_PAGES = [
  { slug: "cli", title: "The dashbar command", summary: "Plan limits and agents in tmux, your shell prompt, Starship or Claude Code’s status line, for scripts, and for your agents as a command or an MCP server.",
    sections: ["cli"] },
  { slug: "integrations", title: "Integrations", summary: "What each Add button in Settings changes, what it saves and how Remove puts it back: Claude plan limits, permission prompts, Antigravity CLI, OpenCode and GitHub Copilot.",
    sections: ["integrations", "claude-limits", "permissions", "codex", "antigravity", "opencode", "copilot"] },
  { slug: "going-back", title: "Going back to a session", summary: "What a click opens in each app, from a terminal to Orca, T3 Code and the Claude app, and what Dashbar reads to do it.",
    sections: ["go-back"] },
  { slug: "window", title: "The window, widgets and shortcuts", summary: "Dashbar as a window with a page per workspace, its seven desktop widgets, and the keyboard shortcuts.",
    sections: ["window", "widgets", "shortcuts"] },
  { slug: "settings", title: "Accounts, hiding tools and uninstalling", summary: "More than one Claude Code or Codex account, switching a tool off, and removing Dashbar cleanly.",
    sections: ["accounts", "show", "remove"] },
];

{
  const placed = DOCS_PAGES.flatMap((p) => p.sections);
  const ids = DOCS.sections.map((s) => s.id);
  const missing = ids.filter((id) => !placed.includes(id));
  const unknown = placed.filter((id) => !ids.includes(id));
  if (missing.length || unknown.length || new Set(placed).size !== placed.length)
    throw new Error(`docs.js: every section on exactly one page (missing ${missing}, unknown ${unknown})`);
}

export const docsPage = (slug) => DOCS_PAGES.find((p) => p.slug === slug);
export const docsPath = (slug) => (slug ? `/docs/${slug}` : "/docs");
export const pageSections = (page) => page.sections.map((id) => DOCS.sections.find((s) => s.id === id));
/** The page a section is on, for links to it from elsewhere. */
export const pageOfSection = (id) => DOCS_PAGES.find((p) => p.sections.includes(id));

/** The table of contents: [id, heading, parent]. */
export const docsToc = () => DOCS.sections.map((s) => [s.id, s.heading, s.parent]);

const esc = (t) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

/** A page's body as HTML, for its file before the page's script runs: the overview without a slug. */
export function docsHtml(slug) {
  const page = slug ? docsPage(slug) : null;
  if (!page) return [
    `<h1>${esc(DOCS.title)}</h1>`,
    `<p class="policy-lede">${richHtml(DOCS.lede)}</p>`,
    `<ul>${DOCS_PAGES.map((p) => `<li><a href="${docsPath(p.slug)}">${esc(p.title)}</a>: ${esc(p.summary)}</li>`).join("")}</ul>`,
  ].join("\n");
  return [
    `<p><a href="/docs">‹ All docs</a></p>`,
    `<h1>${esc(page.title)}</h1>`,
    ...pageSections(page).map((s) => [
      s.heading === page.title ? `<section id="${s.id}">` : `<section id="${s.id}"><h2>${esc(s.heading)}</h2>`,
      ...s.blocks.map((b) => b.h3 ? `<h3>${esc(b.h3)}</h3>`
        : b.code ? `<pre><code>${esc(b.code)}</code></pre>`
        : b.facts ? `<dl class="docs-facts">${b.facts.map(([k, v]) => `<dt>${esc(k)}</dt><dd>${richHtml(v)}</dd>`).join("")}</dl>`
        : b.table ? `<div class="docs-table"><table><thead><tr>${b.table.head.map((h) => `<th>${esc(h)}</th>`).join("")}</tr></thead><tbody>${b.table.rows.map((r) => `<tr>${r.map((c) => `<td>${richHtml(c)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`
        : b.list ? `<ul>${b.list.map((item) => `<li>${richHtml(item)}</li>`).join("")}</ul>`
        : `<p>${richHtml(b.text)}</p>`),
      `</section>`,
    ].join("")),
  ].join("\n");
}

/** Absolute links, so the Markdown copy works outside the site. */
const absolute = (text) => text.replace(/\]\(\//g, "](https://usedashbar.com/");

/** The page as Markdown, for /docs.md and /llms-full.txt. `level` is the heading level of the title. */
export function docsMd(level = 1) {
  const h = (n) => "#".repeat(level + n - 1);
  return [
    `${h(1)} Dashbar ${DOCS.title.toLowerCase()}`,
    absolute(DOCS.lede),
    ...DOCS.sections.flatMap((s) => [
      `${h(2)} ${s.heading}`,
      ...s.blocks.map((b) => b.h3 ? `${h(3)} ${b.h3}`
        : b.code ? `\`\`\`${b.lang ?? ""}\n${b.code}\n\`\`\``
        : b.facts ? b.facts.map(([k, v]) => `- **${k}:** ${absolute(v)}`).join("\n")
        : b.table ? [b.table.head, b.table.head.map(() => "---"), ...b.table.rows]
            .map((r) => `| ${r.map((c) => absolute(c).replace(/\|/g, "\\|")).join(" | ")} |`).join("\n")
        : b.list ? b.list.map((item) => `- ${absolute(item)}`).join("\n")
        : absolute(b.text)),
    ]),
  ].join("\n\n") + "\n";
}
