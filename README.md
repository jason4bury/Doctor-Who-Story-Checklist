<p align="center">
  <img src="assets/Doctor-Who-Story-Checklist.png" alt="Doctor Who Story Checklist icon" width="128">
</p>

# Doctor Who Story Checklist

Tick off the Doctor Who stories you own, from the First Doctor to the Eleventh, and K9 and Company.

![Version](https://img.shields.io/badge/version-v1.00-blue) ![Platform](https://img.shields.io/badge/platform-Windows-0078D6) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1-5391FE) ![Licence](https://img.shields.io/badge/licence-MIT-green) ![Last commit](https://img.shields.io/github/last-commit/jason4bury/Doctor-Who-Story-Checklist)

## ✨ Features

Doctor Who Story Checklist is a PowerShell/WPF tool that lists every Doctor Who story shown on television from the First Doctor to the Eleventh, and the 1981 spin-off K9 and Company, so you can tick off the ones you own and see at a glance what's still to get.

- **Every story built in**: all 159 classic serials (1963 to 1989, with Shada), the 1996 TV film and the 104 modern episodes and specials from the Ninth, Tenth and Eleventh Doctors (2005 to 2013), in broadcast order, grouped by season and series, with a short summary of what happens (click it for a longer one), the Doctor, when it was first shown, how many parts and who wrote it.
- **K9 and Company too**: the 1981 spin-off with Sarah Jane and K9.
- **One click to tick**: the round tick at the start of a row (or Space) says you own it. Say what you own it on (VHS, DVD, Blu-ray, Digital or Audio) and keep notes. Everything is saved straight away.
- **Box sets**: 51 DVD and Blu-ray sets: every season of The Collection on Blu-ray, the classic DVD box sets (The Key to Time, The E-Space Trilogy and the rest) and compilations such as Regeneration and the 50th Anniversary Collector's Edition. Tick a set and every story in it is ticked too; each story shows which sets it's in.
- **Doctor by Doctor**: every Doctor (and K9 and Company) down the side, each with how many you own and a progress bar.
- **Missing episodes**: the 26 classic stories with episodes missing from the BBC archive have a badge saying how many are missing and whether they've been animated.
- **Tabs, find and sort**: Everything, Own, Still to get, Missing episodes and My stories; find (with Clear) looks in titles, writers, Doctors, seasons, the summaries and your notes; broadcast order or A to Z.
- **Add story** for anything not on the list, such as a documentary, an audio drama or an episode newer than this version.
- **Export and backups**: the whole list (or just what you own) as a spreadsheet, and your checklist as one zip you can restore.
- **Light, dark or the same as Windows**, slim scroll bars, Help (F1) and About.

## 🖼️ Screenshots

![Doctor Who Story Checklist main window](docs/screenshots/main-window.png)

![Box sets](docs/screenshots/box-sets.png)

## 📋 Requirements

- Windows 10 or 11.
- Windows PowerShell 5.1 (built into Windows) with .NET Framework 4.7.2 or later.

## 📦 Installation

1. Download `Doctor-Who-Story-Checklist-v1.00.zip` from the [latest release](../../releases/latest) and unzip it wherever you like to keep it.
2. Double-click **Doctor Who Story Checklist.cmd** in the unzipped folder. It makes a **Doctor Who Story Checklist** shortcut there and in the Start menu, and starts the tool. From then on, use the shortcut, the Start menu or a pinned taskbar button.

Nothing is installed and no Windows settings are changed. The shortcut runs the script with PowerShell's execution policy bypassed for that run only.

**From the repo:** clone it and double-click **Start Doctor Who Story Checklist.cmd**.

### Why no exe

Home tools used to ship as PS2EXE exes, and antivirus programs (ESET among them) kept flagging those exes as generic trojans by mistake. A plain script and a shortcut give the same one-click start without the false alarms, and you can read exactly what runs.

### Build a release

Double-click **Build.cmd** in the repo folder. It reads `build.json`, checks every script for syntax errors and that `$script:AppVersion` matches the newest `CHANGELOG.md` entry (if the version lives in a file of its own, add `"VersionFile": "src\\<file>.ps1"` to `build.json`; that file can call it `$script:<Name>Version`), runs PSScriptAnalyzer if it's installed, copies the release files into `..\Builds\Doctor Who Story Checklist v<version>\`, zips that folder for the GitHub release, refreshes `..\Builds\Doctor Who Story Checklist.lnk` (what the Home Launcher starts) and scans the result with ESET's command-line scanner if it's installed.

## 🚀 Usage

1. Start Doctor Who Story Checklist (the shortcut, the Start menu, or **Doctor Who Story Checklist.cmd**).
2. Pick a Doctor on the left, or stay on **Every story**.
3. Click the round tick on each story you own, or pick **Box sets** on the left and tick the sets you have. Pick a story to say what you own it on and to add notes.
4. **Still to get** shows what's missing from your collection. **Export...** saves it as a spreadsheet to take shopping.
5. **Backup...** now and then keeps a copy of your checklist.

## ⚙️ Configuration

**Where settings live:** everything Doctor Who Story Checklist stores is in `%APPDATA%\Doctor Who Story Checklist\`. It stays on your PC and is never inside the repo or the `Builds\` folder, so rebuilding or updating can't touch it. Nothing is sent anywhere.

- `checklist.json`: what you own, what on, your notes and the stories you added.
- `settings.json`: the missing-episode badges, the sort order, the look and where the window was.
- `Backups\`: what you had before a backup was put back.
- `Doctor Who Story Checklist.log`: anything that went wrong.

**Settings** has the missing-episode badges on or off and the look (Light, Dark or the same as Windows).

**The story list** is `assets\stories.json` and the box sets are `assets\sets.json`, made from Wikipedia's Doctor Who episode lists, its Doctor Who missing episodes article, its K-9 and Company article and its list of Doctor Who home video releases (titles, dates, parts, writers, short plot summaries and what's in each set), [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). *Doctor Who* is a BBC programme; this app isn't made by or linked with the BBC, and it has no BBC logos or artwork.

## 📝 Changelog

See [CHANGELOG.md](CHANGELOG.md).

## 📄 Licence

[MIT](LICENSE). Copyright (c) 2026 Jason Rhodes.

Created by Jason Rhodes, built with Claude (Anthropic).
