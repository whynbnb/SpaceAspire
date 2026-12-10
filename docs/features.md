# Features

SpaceAspire is a native macOS disk space visualizer. Scanning is read-only; it only deletes items you explicitly choose to move to the Trash or delete permanently.

## Treemap

- Squarified treemap where tile area follows file or folder size.
- Localized bundle names and standard folders (for example Downloads → 下载) follow Finder; hovering reveals the real filesystem name.
- Files smaller than 64 KB are grouped into one **Small files** tile marked with a document icon; their bytes still count toward the folder total.
- A single click selects a folder or file and shows its details in the inspector without changing the current level. The inspector includes scan size, item and file counts, creation date, and modification date. Double-click a folder to open and re-tile it; double-click a file to open it with its default app.
- The Mark & Note editor is collapsed into a single summary row by default and expands when clicked. Inside it you can add marks and notes; the inspector can also open the folder, go back to the scan root, reveal it in Finder, rescan from it, pin it to the sidebar, move it to the Trash, delete it permanently, or copy its path. Delete actions are red. Move to Trash asks for confirmation by default and can be turned off in Settings → General → Deletion; permanent deletion always asks for confirmation and cannot be recovered.
- Right-click any tile to open, preview, reveal in Finder, copy the path, rescan from that folder, move it to the Trash, or delete it permanently. Trash confirmation can be disabled in Settings, while permanent deletion always requires confirmation.
- Hover for the full path, size, and child count.
- Live progress shows scanned file count and bytes, and a scan can be cancelled at any time. `⌘R` rescans.
- The breadcrumb row has a **Hide top N** control with −5 and +5 buttons to adjust how many of the largest items at the current level are hidden, plus a Reset button. Each folder remembers its own value for the current launch, so returning restores it; new folders and the next launch start at zero.
- Settings → Display has a live tile update switch and an animations switch (on by default). Turning animations off makes tile updates and interface transitions immediate.
- The breadcrumb row stays compact above the treemap; the inspector remains independent on the right.

## Marks and Notes

- Give any file or folder a mark color (red, orange, yellow, green, blue, purple, gray), display name, and note.
- A filled dot means the item itself is marked. A hollow dot means a marked item exists somewhere inside the folder.
- Tooltips show direct marks or the number and names of marks inside a folder.
- Open the separate Marks window from **More → Marks** (`⌘B`); search, jump to, pin, or remove marks there.
- Marks are stored as JSON and survive relaunches, even when the path no longer exists.
- Show in Finder, copy the path, or rescan from a marked folder directly.

## Ignored Folders

- Right-click a folder and choose **Ignore Folder**.
- Ignored folders keep their real size label but share a small fixed slice of the treemap area, sort toward the end, and stop drawing nested content.
- The **Ignored** checkbox at the far right of the breadcrumb row is on by default. Turn it off to restore real-size layout while keeping the ignore state.
- Ignored paths persist across launches.

## Custom Scan Groups

- Custom groups live under **Custom Groups** in the sidebar and can include or exclude matches.
- The editor is path-first: choose folders, files, or `.app` bundles with the native picker. New groups default to Include.
- Paths support `*`, `**`, and `?` wildcards.
- Advanced matching combines name patterns, Bundle ID patterns, or references to other groups with Any/All logic, plus per-condition and whole-group negation.
- Include groups can keep the original hierarchy or flatten matches to top-level tiles. The built-in Applications group flattens every `.app` so apps can be compared directly.
- Flattening also applies progressively during live scans.

### Per-group Display Settings

Each custom group has its own display sheet, opened from the group context menu or **More → Group Display Settings…**:

- Color palette
- Recursive nested folders
- Progressive tiles while scanning
- System Quick Look previews

Every option can either inherit the app-wide value from **Settings → Display** or override it for that group only. Overrides apply only while the group is selected. Flattened new groups default to recursive display off; other new groups inherit the global setting.

## Scanning and Exclusions

- **Exclude protected folders** and **Skip sensitive paths** are enabled by default.
- Exclusions are applied before reading any attributes, so protected media folders are never touched.
- Protected folders include Desktop, Documents, Downloads, iCloud Drive, and external volumes. Explicitly opening one of these roots scans that folder while keeping the remaining exclusions.
- Music, Photos libraries, and Apple media containers are excluded by default to avoid repeated authorization prompts.
- Sensitive paths include `/System`, `/private`, `/Library`, and similar system locations.
- Sidebar locations stay selectable when a folder is missing; the main pane shows a Folder Not Found state and clears the previous tree. Its breadcrumb stays visible so an existing parent can be opened, and the back button also goes up one level.
- Add custom excluded folders by typing a path or choosing one.
- **Temporary Scan (Include Sensitive Paths)** affects only that scan and does not change settings.
- The **Scan** header has two compact buttons: open a folder temporarily, or pin it under **Pinned Folders**. Pinned folders can only be unpinned and always use the app-wide display settings. **Settings → Sidebar** lists pinned folders so they can be added or removed there.
- **Settings → Sidebar** can hide the entire **App Data** section or individual entries, and can hide the **Custom Groups** section without deleting any groups.
- After changing scan settings, use **Apply and Rescan**.

## Cache and Incremental Refresh

- A completed scan writes a snapshot; cancelled or failed scans do not.
- On launch, the previous snapshot appears first, then refreshes in the background.
- On APFS volumes, FSEvents history lets SpaceAspire rescan only changed directories and reuse unchanged branches.
- When no changes are detected, the cache is reused directly. Missing or invalidated journal history, or a full scan older than a day, falls back to a full walk.
- Manual rescan (`⌘R`), settings refreshes that keep the same scan policy, and refresh-after-delete reuse the cached checkpoint and only rescan affected directories; clearing the cache or losing the journal history falls back to a full walk. Switching to another scan location or rule group shows that view's snapshot first and refreshes it in the background. A scan rooted in a protected folder such as Downloads keeps that root accessible, and if a folder is deleted while browsing, the view falls back to the nearest surviving parent instead of losing the whole tree.
- Cache snapshots are stored per scan root and exclusion policy. Rules and display-only settings do not share the wrong cache.
- The cache directory is bounded: the newest snapshot is always kept, and older snapshots are evicted beyond 24 files or 512 MB. Writes are serialized and coalesced so rapid rescans do not hold several trees in memory.
- Use **Settings → Cache** to enable or disable caching, choose a lifetime (never, 1 hour, 6 hours, 1 day, 7 days; default 1 day), and clear the cache.

## Display and Appearance

- Nine treemap palettes: Family, Rainbow, Soft, Monochrome, Warm, Cool, Sunset, Neon, and Earth.
- Family keeps nested tiles close to their parent hue and darkens with depth, which stays readable with recursion on.
- Recursive display draws child folders and files inside their parent tiles, up to four levels and a bounded number of nested tiles. Folder name, size, and mark state remain visible in a header at the top.
- On macOS 26 and later, the Settings window uses the native tab bar with Liquid Glass selection.
- Interface language: System, Chinese, or English. Changes apply immediately.
- Appearance: System, Light, or Dark. System follows macOS automatically.
- Resizable sidebar and inspector widths are saved; the inspector can be hidden with `⌘⌥R`.
- Window position and size are restored on launch.
