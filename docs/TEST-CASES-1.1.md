# Hexpad 1.1.0 — Manual Test Cases

Build under test: `Hexpad-1.1.0.dmg` (installed, signed/notarized).
Command-line case uses the app binary: `/Applications/Hexpad.app/Contents/MacOS/Hexpad`.

Legend: **Pass** = described result happens. Anything else = note it.

---

## Auto-completion

**T1 — Word completion popup**
1. Settings → Editor: tick "Word completion" (min prefix 2).
2. Type `alpha beta alphabetical` in a blank tab.
3. On a new line type `alp`.
**Pass:** popup lists document words starting with `alp`; Tab/Return accepts the selected word; Esc dismisses; the popup never shows for a 1-char prefix.

**T2 — Per-language keyword/function lists**
1. Open a `.py` tab, type `def ` on a new line.
**Pass:** completion list shows Python candidates (keywords/functions) alongside document words.

**T3 — Parameter hints (call tips)**
1. In a `.py` tab type `print(`.
**Pass:** call tip popup shows the `print` signature; typing arguments keeps it up; Option+Up/Down cycles overloads if more than one; moving the caret out or Esc dismisses it.

---

## Auto-insert

**T4 — Quote/bracket pairs and context rules**
1. Settings → Editor: tick "Auto-close brackets and quotes".
2. Type `(`, `[`, `{`, `"` in a plain tab.
**Pass:** each inserts its closing partner with the caret between. Type the closing char yourself and it should not duplicate. Test inside a quoted string: quote auto-close should follow the context rules.

**T5 — Custom pairs**
1. Settings → Editor: put `«»` in Custom pair 1, tick the checkbox.
2. Type `«`.
**Pass:** `»` is inserted and the caret sits between.

**T6 — HTML/XML auto-close tag**
1. Settings → Editor: tick "Auto-close HTML/XML tags".
2. Open an `.html` tab, type `<div>`.
**Pass:** `</div>` is inserted. Typing `</` should auto-complete the matching close tag.

---

## User-defined language

**T7 — Define Your Language dialog**
1. Language → Define Your Language… → New.
2. Name `TestLang`, Extensions `tlg`, Comments line `// 12:34`, block `<!-- -->` / `-->`.
3. Save, close, reopen the dialog.
**Pass:** the dialog saves without error; after reopening the list shows `TestLang`; the Comments fields are intact; the file on disk contains the quoted comment (`&quot;// 12:34&quot;`).

**T8 — UDL usable as a document language**
1. Create `sample.tlg` with `hello` text.
2. Open it in Hexpad, or pick `TestLang` from the Language menu.
**Pass:** the Language menu lists the user language; status bar shows `TestLang`; UDL keywords/comments highlight.

**T9 — UDL import/export**
1. In the dialog use Export… to save TestLang to XML, then Import… that file.
**Pass:** round-trips to the same entry with no duplicate created.

---

## Themes & visuals

**T10 — Style Configurator**
1. Hexpad menu → Style Configurator….
2. Change a colour, Save As New… name `TestTheme`.
3. Settings → Appearance: pick `TestTheme`.
**Pass:** the new theme appears in the theme list, the editor repaints with it; Delete removes only that theme.

**T11 — Theme name collision (styles)**
1. Style Configurator → Save As New… `Manual/Theme`; then Save As New… `Manual-Theme`.
**Pass:** both are accepted as separate themes (no overwrite); the two files exist in `~/Library/Application Support/Hexpad/Themes`.

**T12 — Smart highlighting**
1. Settings → Editor: tick "Smart highlighting".
2. In a tab with repeated words, double-click a word.
**Pass:** every other occurrence of the word in view highlights; moving the selection clears it.

**T13 — Matching-tag highlighting**
1. Settings → Editor: tick "Highlight matching tags".
2. In an `.html` tab put the caret inside a tag.
**Pass:** the matching opening/closing tag highlights.

**T14 — Current-line / caret prefs**
1. Settings → Editor: change "Current line indicator" (None / Highlight Background / Frame), caret style (Line/Block) and caret width.
**Pass:** the editor changes immediately; reopen Settings and the values persist.

---

## Panels

**T15 — Function List**
1. Open a file with several functions/classes (e.g. a `.py` or `.java` file).
2. View → Function List.
**Pass:** the docked Function List panel shows the class/function hierarchy; clicking an entry jumps to that line; switching tabs updates it.

**T16 — functionList.xml user parser definitions**
1. Add a user parser definition for a custom language in `functionList.xml` (if the UI path is exposed, use it).
**Pass:** the Function List adopts the user-defined rules for that language.

**T17 — Project Panels**
1. File → Open Project Workspace… pick a folder (creates/loads a `.wkspc` workspace).
2. File → Save Project Workspace….
**Pass:** the workspace panel lists the folder contents; the `.wkspc` file round-trips; closing and reopening restores the same workspace.

**T18 — Document List**
1. Open several tabs, then View → Document List.
**Pass:** the panel lists all open documents; clicking an entry focuses its tab; the list updates when tabs close.

---

## Sessions & language detection

**T19 — Session save/load with split groups**
1. Open two tabs, Toggle Split View, place one doc in each group.
2. File → Save Session…; close both; File → Load Session….
**Pass:** both split groups and tabs come back, with the active document right.

**T20 — Missing-file placeholders**
1. Save a session referencing `/tmp/a.txt` and `/tmp/b.txt`; quit.
2. Delete `/tmp/b.txt`; reopen Hexpad / Load Session.
**Pass:** the missing tab shows a missing-file placeholder instead of a blank doc or crash; reloading after restoring the file works.

**T21 — Per-window sessions**
1. File → New Window, open a doc in the second window, quit, relaunch.
**Pass:** the extra window's tabs are restored too.

**T22 — Language detection**
1. Type `#!/bin/bash` as the first line in a blank tab, then Save As… `x.sh`.
**Pass:** Language becomes Shell; Save As re-detects language from the new extension; special filenames (e.g. `.bashrc`/`Makefile` style) and shebangs detect correctly.

**T23 — Languages batch 6**
1. Open files with extensions `.d`, `.f`, `.lisp`, `.scm`, `.v`, `.vhd` (or pick the languages from the Language menu).
**Pass:** each has syntax highlighting and appears in the Language menu.

---

## Backup & CLI

**T24 — Backup on save**
1. Settings → Advanced: tick "Back up previous file on save".
2. Save `notes.txt` with content v1; edit to v2 and save again.
**Pass:** `notes.txt.bak` sits next to the file with v1. If a directory exists at `notes.txt.bak`, the save still succeeds and the directory is untouched.

**T25 — Periodic backup of unsaved edits**
1. Settings → Advanced: tick "Periodic backup of unsaved edits" (set interval).
2. Edit a file without saving; wait one interval.
**Pass:** a periodic snapshot appears under `~/Library/Application Support/Hexpad/Backups`; it disappears after a save.

**T26 — Command-line options**
In Terminal:
```
/Applications/Hexpad.app/Contents/MacOS/Hexpad -h
/Applications/Hexpad.app/Contents/MacOS/Hexpad -l 5 -c 3 /tmp/test.txt
/Applications/Hexpad.app/Contents/MacOS/Hexpad -ro /tmp/test.txt
/Applications/Hexpad.app/Contents/MacOS/Hexpad -nosession
/Applications/Hexpad.app/Contents/MacOS/Hexpad -openSession ~/path/session.json
```
**Pass:** `-h` prints usage; `-l`/`-c` put the caret at that line/column; `-ro` opens read-only; `-nosession` skips session restore/save; `-openSession` loads the given session.

---

## Regression / fixed defects (spot-check)

**T27 — Preferences window fit & scroll**
1. Hexpad menu → Settings….
**Pass:** the window fits the screen; Editor pane scrolls; "Show tab bar" is reachable after scrolling.

**T28 — Session pref gate**
1. Settings → Advanced: untick "Save tab session on quit"; quit, relaunch.
**Pass:** no session restore happens (no stale tabs from an old session.json).

**T29 — Save through symlink**
1. From Terminal: `echo old > /tmp/target.txt; ln -sf /tmp/target.txt /tmp/link.txt`.
2. Open `/tmp/link.txt` in Hexpad, type `new`, save.
**Pass:** `/tmp/target.txt` contains `new`; `/tmp/link.txt` is still a symlink.

**T30 — Preferences round-trip**
1. Settings → Editor: tick "Word wrap long lines"; close; reopen.
**Pass:** the checkbox stays on; `preferences.json` recorded it.

---


**T31 — Open With shows a single Hexpad entry**
1. In Finder, right-click any `.txt` file → Open With.
**Pass:** the list shows exactly one Hexpad entry (no `Hexpad 1.1.0` duplicates). If there are duplicates, run `Tools/open-with-regression.sh --fix` in the repo.

---

Pass/fail notes go next to each number. Anything off, tell Clara which number and what happened.
