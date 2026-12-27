# Repair old recordings (.m4a/.mp3) that VLC saved in an Ogg container (mux=ogg).
# Lossless: the audio is copied, not re-encoded. Originals are not changed;
# repaired files go to the "fixed" subfolder unless -Dst is given. Requires ffmpeg.
# Usage: .\repairOggContainer.ps1 -Src C:\path\to\recordings
# Result per file: OK = audio identical, CHECK = keep the original, SKIP = not Ogg inside
param([Parameter(Mandatory)][string]$Src, [string]$Dst = (Join-Path $Src 'fixed'))
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) { throw "ffmpeg not found in PATH" }
New-Item -ItemType Directory -Force $Dst | Out-Null
Get-ChildItem "$Src\*" -File -Include *.m4a, *.mp3 | ForEach-Object {
    # Only files that really are Ogg inside ("OggS")
    $s = [IO.File]::OpenRead($_.FullName); $h = New-Object byte[] 4; [void]$s.Read($h, 0, 4); $s.Close()
    if ([Text.Encoding]::ASCII.GetString($h) -ne 'OggS') { "SKIP  $($_.Name)"; return }
    $out = Join-Path $Dst $_.Name
    if ($_.Extension -eq '.mp3') {
        # VLC labelled the MP3 as MP2: extract the raw frames, then write a proper MP3
        $tmp = "$out.tmp"
        ffmpeg -v error -n -i $_.FullName -map 0:a -c copy -f mp2 $tmp
        ffmpeg -v error -n -f mp3 -i $tmp -c copy $out
        Remove-Item $tmp
    } else {
        ffmpeg -v error -n -i $_.FullName -map 0:a -c copy $out
    }
    # Compare the compressed audio data of the original and the repaired file
    $a = ffmpeg -v error -i $_.FullName -map 0:a -c copy -f md5 -
    $b = ffmpeg -v error -i $out -map 0:a -c copy -f md5 -
    if ($a -and $a -eq $b) { "OK    $($_.Name)" } else { "CHECK $($_.Name)" }
}
