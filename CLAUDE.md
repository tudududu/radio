# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

PowerShell scripts that record internet radio with VLC (or, optionally, ffmpeg) on Windows 11, driven by Windows Task Scheduler. A text list defines the recordings; each line becomes one scheduled task. There is no build, linter, or test suite. Scripts must work in Windows PowerShell 5.1 as well as 7+: both the self-elevation and the scheduled tasks launch `PowerShell` (5.1).

## Commands

```powershell
# Create/overwrite the tasks listed in lists\input_list.txt.
# Self-elevates; prompts for the Windows password.
cd release
.\createSchedTask.ps1

# Same for the ffmpeg recorder, using lists\input_list_ffmpeg.txt
.\createSchedTask.ps1 -Recorder ffmpeg

# Inspect the created tasks
Get-ScheduledTask -TaskPath '\radioVLCp\'   # ffmpeg: '\radioFFp\'

# Remove ALL VLC tasks of this project
Get-ScheduledTask -TaskPath '\radioVLCp\' | Unregister-ScheduledTask -Confirm:$false

# Syntax-check a script without running it
$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path .\createSchedTask.ps1), [ref]$null, [ref]$e); $e

# Try the recorder directly: as named, it records 128cro3 for 1 minute
..\rec_script\00_recVLCv04_128cro3_01.ps1
```

`createSchedTask.ps1` changes the system's scheduled tasks and asks for a password interactively, so leave running it to the user unless asked.

## Architecture

1. `release/createSchedTask.ps1` reads `lists/input_list.txt`. For each line it copies the recorder template to `scheVLC/<TaskId>.ps1` and registers a task `\radioVLCp\<TaskId>` (wake to run, parallel instances, highest run level) that runs the copy.
2. `rec_script/00_recVLCv04_128cro3_01.ps1` is that template. It takes no parameters: **the recorder parses its own file name**, `[numRec]_[titleRec]_[station]_[durMinute]`, to get the station and duration. It starts VLC, sleeps for the duration, then kills the process. Recordings go to `%USERPROFILE%\Documents\rec\vlc\<titleRec>_<station>_<yyMMdd_HHmm>.<ext>`.
3. `-Recorder ffmpeg` switches the scheduler to a parallel, independent setup: template `rec_script/00_recFFv01_128cro3_01.ps1`, list `lists/input_list_ffmpeg.txt`, copies in `scheFF/`, tasks in `\radioFFp\`, recordings in `Documents\rec\ffmpeg`. The per-recorder settings are in the `switch ($Recorder)` block.

The ffmpeg recorder runs ffmpeg in a loop until a fixed end time. A dropped or stalled (15 s) stream continues in a new part file (`_p2`, `_p3`). At the end it sends `q` to ffmpeg's stdin so the file is closed properly. Exit codes: 0 complete, 1 nothing recorded or setup error, 2 interrupted. Logs are in `Documents\rec\ffmpeg\log`. Do not replace the loop with ffmpeg's `-reconnect`: in testing it broke the timestamps of Ogg files. `-t` is avoided because it counts audio, not clock time.

Consequences:

- A TaskId must have exactly four `_`-separated fields, so `titleRec` cannot contain `_`.
- The template's path is hardcoded in `createSchedTask.ps1`, and its file name is itself a valid TaskId. Moving or renaming it means updating that path and keeping the naming scheme.
- Files in `scheVLC/` are generated copies. Edit the template, never the copies. Existing tasks keep their old copy until `createSchedTask.ps1` is rerun with their lines (or the template is copied over them).
- Stations are defined in each template's `switch ($station)` (stream URL and file extension): `32cro3`, `128cro3`, `256cro3`, `256ddur`, `oxAAC`, `oxMP3`. Keep both in sync. An unknown station throws only when the recording runs, not when the task is created.
- VLC recorder: Ogg stations are remuxed (`:sout`, `mux=ogg`); AAC and MP3 are saved unmodified (`:demux=dump`). Do not route AAC through `:sout`: VLC's format detection sometimes fails and leaves an empty file. Also, VLC is killed rather than closed, so `mux=mp4` files lack their index and are unplayable.

## Lists

`lists/input_list.txt` is the working input. It is gitignored, so a fresh clone lacks it. The tracked sources are next to it; copy the lines to be registered from there:

- `input_list_base.txt`: recurring programmes and the `00_adHoc_*` tasks
- `input_list_base_add.txt`: one-off recordings (e.g. Christmas specials), grouped by year

Line format: `<TaskId> <Trigger> [<Trigger> ...]`, separated by single spaces. Triggers (time is `HH:MM` or `HH:MM:SS`, local):

- `Daily_19:00`
- `Monday,Tuesday_06:01:00` (full English day names, no spaces)
- `OneTime_2026-12-24;14:00`

Blank lines, comments (`//` or `#`) and lines without a trigger (e.g. year headings) are skipped.

## Gotchas

- The `32cro3` stream URL returned 404 on 2026-12-25; that station records empty files until the URL is replaced.
- The account is hardcoded as `$env:COMPUTERNAME\Jan`. Use a backslash; a forward slash fails with 0x80070534.
- Recordings made before 2026-12-25 with `.m4a`/`.mp3` names are Ogg inside. `tools/repairOggContainer.ps1 -Src <folder>` (needs ffmpeg) repairs them losslessly into a `fixed` subfolder.
- Besides the two input lists, `bak/`, `doc/`, `log/`, `scheVLC/` and `scheFF/` are gitignored: old versions, saved chat notes, logs and generated output.
