# ffmpeg radio recorder (counterpart of 00_recVLCv04_128cro3_01.ps1)
# Station and duration are taken from this script's own file name:
#   [numRec]_[titleRec]_[station]_[durMinute].ps1
#
# Records until a fixed end time. If the stream drops or stalls, ffmpeg is restarted
# and the recording continues in a new part: name.ogg, name_p2.ogg, name_p3.ogg ...
# (ffmpeg's own -reconnect is not used: it corrupts the timestamps of Ogg recordings.)
#
# Output: %USERPROFILE%\Documents\rec\ffmpeg, logs in its "log" subfolder
# Exit code: 0 = complete, 1 = nothing recorded or setup error, 2 = interrupted (gaps or several parts)

$ErrorActionPreference = 'Stop'
$startTime = Get-Date

# --- Output folders and log ---
$recDir = Join-Path $env:USERPROFILE "Documents\rec\ffmpeg"
$logDir = Join-Path $recDir "log"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

$baseName = [System.IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
$logFile = Join-Path $logDir ("{0}_{1:yyMMdd_HHmm}.log" -f $baseName, $startTime)

function Write-Log {
    param([string]$text)
    $line = "{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $text
    Write-Host $line
    Add-Content -Path $logFile -Value $line -Encoding UTF8
}

$ffmpeg = $null
$recordedParts = 0
$interrupted = $false

try {
    # --- Parse the file name ---
    $tokens = $baseName -split '_'
    if ($tokens.Length -ne 4) { throw "File name must be [numRec]_[titleRec]_[station]_[durMinute]: $baseName" }
    $titleRec = $tokens[1]
    $station = $tokens[2]
    $durMinute = [int]$tokens[3]

    # --- Stations (keep in sync with the VLC recorder) ---
    switch ($station) {
        "32cro3"  { $stream = "http://icecast2.play.cz:8000/cro3-32aac";         $fileExtension = "aac" }
        "128cro3" { $stream = "http://amp1.cesnet.cz:8000/cro3.ogg";             $fileExtension = "ogg" }
        "256cro3" { $stream = "http://amp1.cesnet.cz:8000/cro3-256.ogg";         $fileExtension = "ogg" }
        "256ddur" { $stream = "http://amp1.cesnet.cz:8000/cro-d-dur-256.ogg";    $fileExtension = "ogg" }
        "oxAAC"   { $stream = "https://stream.oxigenio.fm/oxigenio_aac";         $fileExtension = "aac" }
        "oxMP3"   { $stream = "https://stream.oxigenio.fm/oxigenio_mp3";         $fileExtension = "mp3" }
        default   { throw "Unknown station '$station'" }
    }

    # ffmpeg is looked up at run time: its WinGet folder name changes with every version
    $command = Get-Command ffmpeg -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) { throw "ffmpeg not found in PATH" }

    # Keep Windows awake while this script runs (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)
    Add-Type -Namespace Radio -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
    [void][Radio.Power]::SetThreadExecutionState([uint32]2147483649)

    $recBase = "{0}_{1}_{2:yyMMdd_HHmm}" -f $titleRec, $station, $startTime
    # Count from here, not from script start, so the recording gets its full length
    $endTime = (Get-Date).AddMinutes($durMinute)
    Write-Log "Recording $stream until $($endTime.ToString('HH:mm:ss')) with $($command.Source)"

    $part = 1
    $retryDelay = 1
    while ((Get-Date) -lt $endTime) {
        # Next free file name; never overwrite an existing recording
        do {
            $suffix = if ($part -gt 1) { "_p$part" } else { "" }
            $recFile = Join-Path $recDir "$recBase$suffix.$fileExtension"
            $part++
        } while (Test-Path -LiteralPath $recFile)

        # -rw_timeout (microseconds): give up on a stalled connection after 15 s
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $command.Source
        $psi.Arguments = "-hide_banner -nostats -loglevel warning -n -rw_timeout 15000000 -i `"$stream`" -map 0:a:0 -c copy -flush_packets 1 `"$recFile`""
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardError = $true
        $ffmpeg = [System.Diagnostics.Process]::Start($psi)
        $messages = $ffmpeg.StandardError.ReadToEndAsync()

        # Wait for the end time, or for ffmpeg to stop early
        $waitMs = [Math]::Max(0, [int]($endTime - (Get-Date)).TotalMilliseconds)
        $endedEarly = $ffmpeg.WaitForExit($waitMs)
        if (-not $endedEarly) {
            # "q" makes ffmpeg close the file properly; kill it only if that fails
            try { $ffmpeg.StandardInput.Write("q"); $ffmpeg.StandardInput.Flush() } catch { }
            if (-not $ffmpeg.WaitForExit(10000)) {
                Write-Log "ffmpeg did not stop on request, killing it"
                $ffmpeg.Kill()
            }
        }
        $ffmpeg.WaitForExit()
        $text = $messages.Result.Trim()
        if ($text) { Write-Log "ffmpeg: $text" }

        $size = 0
        if (Test-Path -LiteralPath $recFile) { $size = (Get-Item -LiteralPath $recFile).Length }
        if ($size -gt 0) {
            $recordedParts++
            $retryDelay = 1
            Write-Log "Saved $recFile ($size bytes)"
        } else {
            # Nothing received: drop the empty file and reuse its name
            if (Test-Path -LiteralPath $recFile) { Remove-Item -LiteralPath $recFile }
            $part--
        }

        if ($endedEarly) {
            $interrupted = $true
            $left = ($endTime - (Get-Date)).TotalSeconds
            if ($left -le 0) { break }
            Write-Log "Stream ended early (ffmpeg exit code $($ffmpeg.ExitCode)), retrying in $retryDelay s"
            Start-Sleep -Seconds ([Math]::Min($retryDelay, [Math]::Ceiling($left)))
            if ($size -eq 0) { $retryDelay = [Math]::Min($retryDelay * 2, 30) }
        }
    }
} catch {
    Write-Log "ERROR: $_"
    exit 1
} finally {
    # Do not leave ffmpeg running if this script is interrupted
    if ($ffmpeg -and -not $ffmpeg.HasExited) { $ffmpeg.Kill() }
}

if ($recordedParts -eq 0) { Write-Log "FAILED: nothing recorded"; exit 1 }
if ($interrupted) { Write-Log "INTERRUPTED: saved in $recordedParts part(s)"; exit 2 }
Write-Log "Complete"
exit 0
