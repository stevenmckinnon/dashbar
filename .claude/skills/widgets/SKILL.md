---
name: widgets
description: "How Dashbar's desktop widgets are built, registered, refreshed and debugged. Use when changing Sources/DashbarWidgetUI, Sources/DashbarWidgets or WidgetBridge.swift, the site's copies of the widgets, or when a widget is blank, stale or missing from the gallery."
metadata:
  internal: true
---

# Widgets

- The kinds (`WidgetStatus.Kind`), each a static configuration: a configurable widget needs App Intents, whose metadata
  step only Xcode runs, so a choice of tool is a widget of its own instead. Small: `fun.dashbar.widget.limits` "Claude plan
  limits", `.codex` "Codex plan limits", `.antigravity` "Antigravity plan limits" (its two tightest, named by quota group),
  `.opencode` "OpenCode usage" (tokens today, estimated cost, top model), `.copilot` "GitHub Copilot usage" (tokens and
  premium requests today, no cost). Medium: `.overview` "Plan limits and agents", `.usage` "Tokens today" (each tool that
  shows and has tokens today, with the estimated cost where the Usage tab shows one). Every kind lists in the gallery for
  everyone (chronod caches descriptors per version, so hiding one by what the user has would go stale); a widget for a
  tool that's switched off, never used or idle today says so in words (`WidgetModel.message`), never a blank or a zero.
  A new kind goes in `Kind.all` too, or the app never reloads it.
- A tool switched off in Show in Dashbar is in none of the widget data: `CLIStatus.snapshot` leaves it out and names it in
  `hidden`, and `forWidget()` drops it again (tested in `WidgetToolTests`).
- A local build's extension has `DashbarLocalBuild` in its Info.plist (build.sh), so its widgets carry a "Local" pill and
  their gallery descriptions end "From the local build." Offline renders leave it out unless `DASHBAR_WIDGET_LOCAL=1`.
- Not now: a large widget listing workspaces. The widget data deliberately holds no project names, folders or sessions:
  a desktop widget is visible to anyone near the screen. Keep it that way unless that decision is revisited.
- The extension's executable must be linked with `-e _NSExtensionMain` (Package.swift, `DashbarWidgets` linkerSettings),
  as Xcode does for app extensions. Without it the `@main` WidgetBundle's own `main` runs, ExtensionFoundation traps in
  `_EXRunningExtension._shared` on every launch, and chronod logs "query failed - will try lazy reload later": the
  gallery shows nothing. Running the binary by hand always traps (nothing launched it), so that proves nothing.
- Crash reports: `~/Library/Logs/DiagnosticReports/DashbarWidgets-*.ips`.
- chronod (which loads and refreshes widgets) logs through the unified log. Use `/usr/bin/log`, since zsh has a `log`
  builtin: `/usr/bin/log show --last 5m --info --style compact --predicate 'process == "chronod" AND eventMessage CONTAINS "dashbar"'`.
  "Updating descriptors" and "query returned 7 widget descriptors" are good; "purging instead because we shouldn't cache it"
  appears for builds that aren't notarised.
- `pluginkit -mAvvv -p com.apple.widgetkit-extension | grep -i dashbar -A3` shows which copy is registered. A rebuild in
  `build/` can take the registration from the installed copy: `lsregister -u "build/Dashbar Local.app"` gives it back.
  Running the `build/` copy (a `--snapshot` render does) registers it again, and chronod then fails every reload with
  `bundleStubNotSupported … Bundle version did not match` and backs off for an hour. Unregister the `build/` copy,
  `lsregister -f "/Applications/Dashbar Local.app"`, then restart the app and `pkill -x DashbarWidgets`.
- The gallery and placed widgets keep the old code and descriptors until the version changes or the extension restarts:
  commit (a local build's CFBundleVersion is the commit count) or `pkill -x DashbarWidgets`, then reopen the gallery.
- The site's widgets are not pictures: they are built in HTML and CSS in `site/src/demos/Widgets.tsx` (`widgets.css`),
  mirroring `DashbarWidgetUI`'s views at their real point sizes, with the same demo numbers. When the widget views change
  (layout, type, spacing, colours or the demo data), update both, then render the site's widgets at exactly 164 × 164
  and 344 × 164 pt beside a fresh `--snapshot --demo --widget` render, light and dark, and fix what differs.
- Never touch the App Group container from a shell: macOS protects it (Operation not permitted). Render widgets with
  `--snapshot --demo --widget`, and check the app's writes with the tests.
