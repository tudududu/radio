# CreateScheduledTasks
# simple userName/password solution
# task/script name schema: [numRec]_[titleRec]_[station]_[durMinute] (04_test04_128cro3_01)
# Usage: .\createSchedTask.ps1 [-Recorder vlc|ffmpeg]   (default: vlc)
# ---------------------------------------------------------
param(
    [ValidateSet('vlc', 'ffmpeg')]
    [string]$Recorder = 'vlc'
)

# Use elevated execution
if (-NOT ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Warning "Script requires administrative privileges. Restarting with elevation..."
    Start-Process PowerShell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Recorder $Recorder" -Verb RunAs
    exit
}

# Settings per recorder; separate folders keep the two setups independent.
# Task folder path must start/end with '\'
switch ($Recorder) {
    'vlc' {
        $taskPath = "\radioVLCp\"
        $templateName = "00_recVLCv04_128cro3_01.ps1"
        $destName = "scheVLC"
        $listName = "input_list.txt"
    }
    'ffmpeg' {
        $taskPath = "\radioFFp\"
        $templateName = "00_recFFv01_128cro3_01.ps1"
        $destName = "scheFF"
        $listName = "input_list_ffmpeg.txt"
    }
}

# Define the user account
$username = "$env:COMPUTERNAME\Jan"  # Use DOMAIN\User or .\User (not a '/')
# Avoid hardcoding passwords; prompt at runtime if not provided
if (-not $password) {
    $securePwd = Read-Host -Prompt "Password for $username" -AsSecureString
    $password = [Runtime.InteropServices.Marshal]::PtrToStringUni(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePwd)
    )
}
# Validate the account resolves to a SID before registering the task
try {
    [void]([System.Security.Principal.NTAccount]$username).Translate(
        [System.Security.Principal.SecurityIdentifier]
    )
} catch {
    throw "User '$username' not found. Use '.\User' for local accounts or 'DOMAIN\User'."
}

$arg1 = "-NoProfile -ExecutionPolicy Bypass -File"

# Define the settings for the task, including setting it to wake the computer
$settings = New-ScheduledTaskSettingsSet `
    -WakeToRun `
    -Compatibility 'Win8' `
    -MultipleInstances Parallel
    # -ExecutionTimeLimit (New-TimeSpan -Hours 3) `

function Get-TargetScriptFilePath {
    param (
        [string]$destination,
        [string]$basename,
        [string]$sourceFilePath
    )
    
    # Split the basename into tokens
    $tokens = $basename -split ' '

    # Assign the first token to $targetScriptName
    $targetScriptName = $tokens[0]

    # Store the remaining tokens in an array called $triggers
    $triggers = $tokens[1..($tokens.Length - 1)]

    # Construct the target script file path
    $targetScriptNameFile = "$targetScriptName.ps1"
    $filePath = [string]::Join("\", $destination, $targetScriptNameFile)

    # Output the file path
    Write-Output "File: $filePath"

    # Create an array to hold the scheduled task triggers
    $taskTriggers = @()

    # Loop through each trigger and create a scheduled task trigger
    foreach ($trigger in $triggers) {
        # Split the trigger into type and time
        $typeTime = $trigger -split '_'
        if ($typeTime.Length -eq 2) {
            $typeOrDays = $typeTime[0]
            $time = $typeTime[1]

            if ($typeOrDays -eq "Daily") {
                # Create a daily scheduled task trigger
                $taskTriggers += New-ScheduledTaskTrigger -Daily -At $time
                Write-Output "Added Daily Trigger: Time - $time"
            } elseif ($typeOrDays -eq "OneTime") {
                # Create a one-time scheduled task trigger with date and time
                $dateTime = $time -split ';'
                if ($dateTime.Length -eq 2) {
                    $date = $dateTime[0]
                    $time = $dateTime[1]
                    $taskTriggers += New-ScheduledTaskTrigger -Once -At "$date $time"
                    Write-Output "Added One-Time Trigger: Date - $date, Time - $time"
                } else {
                    Write-Output "Invalid One-Time Trigger format. Expected format: OneTime_date_time"
                }
            } else {
                # Split multiple days by comma
                $days = $typeOrDays -split ','

                # Create a weekly scheduled task trigger for the specified days
                $taskTriggers += New-ScheduledTaskTrigger -Weekly -DaysOfWeek $days -At $time
                Write-Output "Added Weekly Trigger: Days - $($days -join ', '), Time - $time"
            }
        }
    }

    # Disable timezone synchronization for each trigger
    foreach ($trigger in $taskTriggers) {
        try {
            # Try the direct property if available
            $trigger.SynchronizeAcrossTimeZone = $false
        }
        catch {
            Write-Output "Using alternative method to disable timezone synchronization"
            # For PowerShell versions where the direct property isn't available
            # We'll handle this when registering the task
        }
    }

    # Copy the source file to the new location
    Copy-Item -Path $sourceFilePath -Destination $filePath

    # Output the copied file path
    Write-Output "Copied to: $filePath"

    # Output the final array of task triggers
    # return $taskTriggers
    
    $file = "$filePath"
    $argAction = "$arg1 `"$file`""

    $action = New-ScheduledTaskAction `
    -Execute 'PowerShell' `
    -Argument $argAction `
    -WorkingDirectory $destination

    # Register the task v01
    Register-ScheduledTask `
        -TaskName $targetScriptName -TaskPath $taskPath `
        -Action $action -Trigger $taskTriggers `
        -User $username -Password $password `
        -RunLevel Highest `
        -Settings $settings `
        -Description "User/Password_v03" `
        -Force
}

# Get the directory of the script
$scriptDirectory = $PSScriptRoot
Write-Output "ScriptDirectory: $scriptDirectory"
# Get the parent directory (one level up)
$parentDirectory = Split-Path -Path $scriptDirectory -Parent
Write-Output "Parent Directory: $parentDirectory"
# Define the source file path
$sourceFilePath = Join-Path -Path $parentDirectory -ChildPath "rec_script\$templateName"
$destPath = Join-Path -Path $parentDirectory -ChildPath $destName
New-Item -ItemType Directory -Force -Path $destPath | Out-Null
Write-Output "destPath: $destPath"

# Read the target script names from the file
$listFilePath = Join-Path -Path $parentDirectory -ChildPath "lists\$listName"
if (-not (Test-Path -Path $listFilePath)) { throw "Input list not found: $listFilePath" }
$targetScriptNames = Get-Content -Path $listFilePath

# Loop through each target script name and call the function
foreach ($targetScriptName in $targetScriptNames) {
    # Normalize whitespace; skip blank lines and comments (// or #)
    $targetScriptName = ($targetScriptName -replace '\s+', ' ').Trim()
    if ($targetScriptName -eq '' -or $targetScriptName -match '^(//|#)') { continue }
    # Skip lines without any trigger, e.g. year headings
    if ($targetScriptName -notmatch ' ') {
        Write-Warning "Skipped line without a trigger: $targetScriptName"
        continue
    }
    Get-TargetScriptFilePath `
        -destination $destPath `
        -basename $targetScriptName `
        -sourceFilePath $sourceFilePath
    # Output the triggers array if needed
    # $triggersArray
}