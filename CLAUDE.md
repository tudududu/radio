# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

PowerShell scripts that record internet radio with VLC on Windows 11, driven by Windows Task Scheduler. A text list defines the recordings; each line becomes one scheduled task. There is no build, linter, or test suite. Scripts must work in Windows PowerShell 5.1 as well as 7+: both the self-elevation and the scheduled tasks launch `PowerShell` (5.1).

## Commands

```powershell
# Create/overwrite the tasks listed in release\list_06.txt.
# Run from release\ in an already elevated shell; prompts for the Windows password.
cd release
.\createSchedTask.ps1

# Inspect the created tasks
Get-ScheduledTask -TaskPath '\radioVLCp\'

# Remove ALL tasks of this project
Get-ScheduledTask -TaskPath '\radioVLCp\' | Unregister-ScheduledTask -Confirm:$false

# Syntax-check a script without running it
$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path .\createSchedTask.ps1), [ref]$null, [ref]$e); $e

# Try the recorder directly: as named, it records 128cro3 for 1 minute
.\00_recVLCv04_128cro3_01.ps1
```

`createSchedTask.ps1` changes the system's scheduled tasks and asks for a password interactively, so leave running it to the user unless asked.

## Architecture

1. `release/createSchedTask.ps1` reads `release/list_06.txt`. For each line it copies the recorder template to `scheVLC/<TaskId>.ps1` and registers a task `\radioVLCp\<TaskId>` (wake to run, parallel instances, highest run level) that runs the copy.
2. `release/00_recVLCv04_128cro3_01.ps1` is that template. It takes no parameters: **the recorder parses its own file name**, `[numRec]_[titleRec]_[station]_[durMinute]`, to get the station and duration. It starts VLC, sleeps for the duration, then kills the process. Recordings go to `%USERPROFILE%\Documents\rec\vlc\<titleRec>_<station>_<yyMMdd_HHmm>.<ext>`.

Consequences:

- A TaskId must have exactly four `_`-separated fields, so `titleRec` cannot contain `_`.
- The template's name is hardcoded in `createSchedTask.ps1` and is itself a valid TaskId. Renaming it means updating that path and keeping the naming scheme.
- Files in `scheVLC/` are generated copies. Edit the template, never the copies. Existing tasks keep their old copy until `createSchedTask.ps1` is rerun with their lines (or the template is copied over them).
- Stations are defined only in the template's `switch ($station)` (stream URL and file extension): `32cro3`, `128cro3`, `256cro3`, `256ddur`, `oxAAC`, `oxMP3`. An unknown station throws only when the recording runs, not when the task is created.
- The extension follows the station, but the VLC `mux=ogg` is hardcoded for all of them, including `.m4a` and `.mp3`.

## Lists

`release/list_06.txt` is the working input and may be empty. The sources are in `release/lists/`; copy the lines to be registered from there:

- `list_06_baseList.txt`: recurring programmes and the `00_adHoc_*` tasks
- `list_06_add.txt`: one-off recordings (e.g. Christmas specials), grouped by year

Line format: `<TaskId> <Trigger> [<Trigger> ...]`, separated by single spaces. Triggers (time is `HH:MM` or `HH:MM:SS`, local):

- `Daily_19:00`
- `Monday,Tuesday_06:01:00` (full English day names, no spaces)
- `OneTime_2026-12-24;14:00`

The parser does not skip blank lines, comments or headings. The files in `lists/` contain blank lines, year headings and a `//` line, so do not use them as `list_06.txt` unfiltered.

## Gotchas

- `list_06.txt` is opened relative to the current directory, not the script's. If the script elevates itself, the new process may start elsewhere and not find the list; hence the already elevated shell above.
- The account is hardcoded as `$env:COMPUTERNAME\Jan`. Use a backslash; a forward slash fails with 0x80070534.
- README.md is partly outdated: it calls the script `createSchedTask_08.ps1` (now `createSchedTask.ps1`), places `list_06_baseList.txt` directly in `release\` (now `release\lists\`), and implies blank lines are ignored.
- `bak/`, `doc/`, `log/` and `scheVLC/` are gitignored: old versions, saved chat notes, logs and generated output.
