# new-pc-setup.ps1 - New PC Setup wrapper around Chris Titus WinUtil
# Run on a new PC (PowerShell):
#   irm https://jace-aetech.github.io/new-pc-setup/new-pc-setup.ps1 | iex

# ---------- Settings ----------
$Repo              = "https://jace-aeTech.github.io/new-pc-setup"
$EdgeGoogleDefault = $true   # Edge: Google as the default search engine (users can still change it)
$DisableIPv6       = $true   # turn IPv6 off on all network adapters
$BookmarkBar       = $true   # Chrome + Edge: show the bookmarks/favorites bar
$LockBookmarkBar   = $false  # $true = bar is forced on and users can't hide it; $false = it's a default they can change

# Local tweak toggles (migrated from preconfigscript.json)
$DisableActivityHistory        = $true
$DisableConsumerFeatures       = $true
$EnableTaskbarEndTask          = $true
$DisableWindowsWebSearch       = $true   # Bing / Cortana results in Windows search

# Start menu: hide the "Recommended" section. Some Windows 11 Pro builds only honor this together with
# the Education flag (the same one WinUtil's toggle sets). Leave $false unless Recommended is still showing.
$StartRecommendedUseEducationFlag = $false

# Logs are written under ProgramData so they remain available after the setup session.
$LogDirectory = Join-Path $env:ProgramData "aeTech\NewPCSetup\Logs"

# Bloat to remove. Wildcards (*) are allowed. Lenovo Vantage and Dell Command Update are NOT matched on purpose.
$RemoveApps = @(
    "Dell Optimizer*", "*SupportAssist*",                                  # Dell
    "Lenovo Now*", "Lenovo Vantage Now*", "Lenovo AI Now*", "Lenovo Arena*",  # Lenovo
    "Smart Connect", "Smart Note",                                         # Motorola / Lenovo
    "*McAfee*"                                                             # McAfee (all editions, WebAdvisor, etc.)
)
$RemoveAppx = @("*DellOptimizer*", "*SupportAssist*", "*LenovoNow*", "*SmartConnect*", "*ReadyForAssistant*", "*SmartNote*", "*McAfee*")   # Store-style (UWP) versions

# Startup apps to turn off. Each entry is matched against the startup entry's name and its command.
# (Same effect as switching it off in Task Manager > Startup apps.) Add more as needed.
$StartupToDisable = [ordered]@{
    "Microsoft Edge"                     = @("MicrosoftEdgeAutoLaunch*", "*msedge.exe*")
    "Mixed Reality Link"                 = @("*MixedReality*", "*Mixed Reality*")
    "Phone Link"                         = @("*YourPhone*", "*Phone Link*")
    "Realtek HD Audio Universal Service" = @("*RtkAudUService*", "*Realtek*Universal*")
    "Waves MaxAudio Service Application" = @("*WavesSvc*", "*Waves*MaxAudio*")
}

# ---------- aeTechnology banner + confirmation ----------
function Show-Banner {
    $art = @'
             _____         _                 _
  __ _  ___ |_   _|__  ___| |__  _ __   ___ | | ___   __ _ _   _
 / _` |/ _ \  | |/ _ \/ __| '_ \| '_ \ / _ \| |/ _ \ / _` | | | |
| (_| |  __/  | |  __/ (__| | | | | | | (_) | | (_) | (_| | |_| |
 \__,_|\___|  |_|\___|\___|_| |_|_| |_|\___/|_|\___/ \__, |\__, |
                                                     |___/ |___/
'@
    $split = 12
    Write-Host ""
    foreach ($line in ($art -split "`r?`n")) {
        $l = $line.PadRight($split)
        Write-Host $l.Substring(0, $split) -NoNewline -ForegroundColor Cyan   # "ae"
        Write-Host $l.Substring($split) -ForegroundColor Gray                 # "Technology"
    }
    Write-Host "                        .....built on trust." -ForegroundColor Cyan
    Write-Host ""
}
Show-Banner
if ($env:AETECH_CONFIRMED -ne '1') {
    Write-Host "This will run Windows tweaks, remove bloatware, and change settings on this PC." -ForegroundColor Yellow
    $answer = Read-Host "Run aeTech New PC Setup? (Y/N)"
    if ($answer -notmatch '^[Yy]') { Write-Host "Cancelled."; return }
}

# ---------- Elevate if needed ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    try {
        if ($PSCommandPath) {
            # Re-launch the exact script path. EncodedCommand avoids quoting problems in paths.
            $elevatedCommand = "`$env:AETECH_CONFIRMED = '1'; & '$($PSCommandPath.Replace("'", "''"))'"
        } else {
            # The irm | iex entry point has no script path, so fetch it again in the elevated process.
            $elevatedCommand = "`$env:AETECH_CONFIRMED = '1'; `$scriptText = Invoke-RestMethod -Uri '$Repo/new-pc-setup.ps1' -ErrorAction Stop; Invoke-Expression `$scriptText"
        }
        $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($elevatedCommand))
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList @("-NoProfile", "-NoExit", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encodedCommand) -ErrorAction Stop | Out-Null
    } catch {
        if ($_.Exception.NativeErrorCode -eq 1223) {
            Write-Warning "Administrator approval was cancelled. No changes were made."
        } else {
            Write-Error "Could not restart setup with administrator rights: $($_.Exception.Message)"
        }
    }
    return
}

# ---------- Logging and shared helpers ----------
$TranscriptStarted = $false
try {
    New-Item -Path $LogDirectory -ItemType Directory -Force -ErrorAction Stop | Out-Null
    $LogFile = Join-Path $LogDirectory ("aeTech-NewPCSetup-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Start-Transcript -Path $LogFile -Append -ErrorAction Stop | Out-Null
    $TranscriptStarted = $true
    Write-Host "Log file: $LogFile" -ForegroundColor DarkGray
} catch {
    Write-Warning "Could not start the setup log: $($_.Exception.Message)"
}

# Collect every warning (ours and WinUtil's) so a summary can be shown at the end.
$script:SetupWarnings = New-Object System.Collections.Generic.List[string]
function Write-Warning {
    param([Parameter(Position = 0)][string]$Message)
    $script:SetupWarnings.Add($Message)
    Microsoft.PowerShell.Utility\Write-Warning $Message
}

function Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }

function Set-Reg {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet("DWord", "String", "Binary", "QWord", "MultiString", "ExpandString")]
        [string]$Type = "DWord"
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
    }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
}

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string[]]$ArgumentList,
        [Parameter(Mandatory)][string]$Description
    )

    try {
        & $FilePath @ArgumentList
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0) {
            Write-Warning "$Description failed with exit code $exitCode."
            return $false
        }
        Write-Host "$Description completed."
        return $true
    } catch {
        Write-Warning "$Description could not run: $($_.Exception.Message)"
        return $false
    }
}

# ---------- 1. Chris Titus tweaks (from preconfigscript.json) ----------
Step "Windows tweaks"
# If this script is run from a folder or USB drive, files next to it are used when present:
#   preconfigscript.json  -> used instead of the GitHub copy
#   winutil.ps1           -> used instead of downloading WinUtil (optional; it won't auto-update)
$localJson    = if ($PSScriptRoot) { Join-Path $PSScriptRoot "preconfigscript.json" }
$localWinutil = if ($PSScriptRoot) { Join-Path $PSScriptRoot "winutil.ps1" }

try {
    if ($localWinutil -and (Test-Path $localWinutil)) {
        Write-Host "Using local winutil.ps1" -ForegroundColor Yellow
        $winutil = (Get-Content $localWinutil -Raw -Encoding UTF8 -ErrorAction Stop).TrimStart([char]0xFEFF)
    } else {
        Write-Host "Downloading WinUtil..." -ForegroundColor Yellow
        $winutil = Invoke-RestMethod -Uri "https://christitus.com/win" -ErrorAction Stop
    }
    if ([string]::IsNullOrWhiteSpace([string]$winutil)) {
        throw "WinUtil download or local script was empty."
    }

    # Hide WinUtil's own ASCII banner. If WinUtil changes the banner, it simply remains visible.
    $winutil = [regex]::Replace($winutil, '(?s)Write-Host @"\s*\r?\n\s*C{5,}T{5,}.*?\r?\n"@', '', 1)

    if ($localJson -and (Test-Path $localJson)) {
        Write-Host "Using local preconfigscript.json" -ForegroundColor Yellow
        $configSource = $localJson
    } else {
        $configSource = "$Repo/preconfigscript.json"
    }
    & ([ScriptBlock]::Create($winutil)) -Config $configSource
} catch {
    Write-Warning "WinUtil could not be loaded or executed: $($_.Exception.Message)"
    Write-Warning "Continuing with aeTech's local setup steps."
}

# ---------- 1b. Bloat removal ----------
Step "Bloat removal"
$uninstallKeys = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)
function Get-BloatMatches {
    Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | Where-Object {
        $displayName = $_.DisplayName
        $displayName -and ($RemoveApps | Where-Object { $displayName -like $_ })
    }
}

# Silent switches for listed apps whose uninstaller does not register a usable QuietUninstallString.
# A rule applies only when the app name and the uninstaller file name both match, and no quiet switch is present.
$SilentUninstallFallbacks = @(
    @{ App = "Dell Optimizer*"; Exe = "*DellOptimizer*.exe";    Arg = "-silent" }           # InstallShield Suite: -remove -runfromtemp -silent
    @{ App = "*SupportAssist*"; Exe = "*uninstall*.exe";        Arg = "/S" }                # Older builds: uninstaller.exe /arp /S
    @{ App = "Lenovo AI Now*";  Exe = "*AINow*Uninstall*.exe";  Arg = "SlientUninstall" }   # Lenovo misspelled its silent switch
    @{ App = "Smart Connect*";  Exe = "uninstall.exe";           Arg = "/S" }                # Motorola Ready For Assistant (NSIS)
)

function Get-UninstallCommandParts {
    param([Parameter(Mandatory)][string]$Command)
    $cmd = $Command.Trim()
    if ($cmd -match '^"([^"]+)"\s*(.*)$') {
        return @{ Exe = [Environment]::ExpandEnvironmentVariables($Matches[1]); Args = $Matches[2].Trim() }
    }
    if ($cmd -match '(?i)^(.+?\.exe)\s*(.*)$') {
        return @{ Exe = [Environment]::ExpandEnvironmentVariables($Matches[1].Trim()); Args = $Matches[2].Trim() }
    }
    return @{ Exe = [Environment]::ExpandEnvironmentVariables($cmd); Args = "" }
}

function Test-HasQuietSwitch {
    param([string]$Arguments)
    return [bool]($Arguments -match '(?i)(^|\s)(/s|/qn|/qb|/quiet|/silent|/verysilent|-s|-silent|-quiet|--silent|slientuninstall)(\s|$)')
}

# Detect the uninstaller framework from its file name and embedded text (read-only).
function Get-UninstallerType {
    param([Parameter(Mandatory)][string]$ExePath)
    if (($ExePath -split '[\\/]')[-1] -match '(?i)^unins\d+\.exe$') { return "Inno" }
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { return $null }
    try {
        $stream = [IO.File]::OpenRead($ExePath)
        try {
            $count = [int][Math]::Min($stream.Length, [int64]4MB)
            $count -= $count % 2
            $buffer = [byte[]]::new($count)
            [void]$stream.Read($buffer, 0, $count)
        } finally { $stream.Dispose() }
        $ascii = [Text.Encoding]::ASCII.GetString($buffer)
        $utf16 = [Text.Encoding]::Unicode.GetString($buffer)
        foreach ($text in @($ascii, $utf16)) {
            if ($text -match 'Inno Setup') { return "Inno" }
            if ($text -match 'Nullsoft') { return "NSIS" }
        }
    } catch { }
    return $null
}

$desktopRemoved = 0
$desktopFailed = 0
foreach ($app in @(Get-BloatMatches)) {
    Write-Host "Removing: $($app.DisplayName)"
    try {
        if ($app.UninstallString -match '(?i)msiexec') {
            $guid = [regex]::Match($app.UninstallString, '\{[0-9A-Fa-f-]+\}').Value
            if (-not $guid) {
                Write-Warning "  Could not identify the MSI product code for $($app.DisplayName)."
                $desktopFailed++
                continue
            }
            $process = Start-Process -FilePath "msiexec.exe" -ArgumentList @("/x", $guid, "/qn", "/norestart") -Wait -PassThru -ErrorAction Stop
        } else {
            # Use the vendor's quiet command when present; otherwise add a known or detected silent switch.
            $command = if ($app.QuietUninstallString) { $app.QuietUninstallString } else { $app.UninstallString }
            if (-not $command) {
                Write-Warning "  No uninstall command found - remove manually: $($app.DisplayName)"
                $desktopFailed++
                continue
            }
            $parts = Get-UninstallCommandParts $command
            if (-not (Test-HasQuietSwitch $parts.Args)) {
                $rule = $SilentUninstallFallbacks | Where-Object { $app.DisplayName -like $_.App -and ($parts.Exe -split '[\\/]')[-1] -like $_.Exe } | Select-Object -First 1
                $extra = if ($rule) { $rule.Arg } else {
                    switch (Get-UninstallerType $parts.Exe) {
                        "Inno" { "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART" }
                        "NSIS" { "/S" }
                    }
                }
                if ($extra) {
                    $command = ('"{0}" {1} {2}' -f $parts.Exe, $parts.Args, $extra).Replace("  ", " ").Trim()
                    Write-Host "  Using silent switch: $extra"
                } elseif (-not $app.QuietUninstallString) {
                    Write-Warning "  No safe silent uninstall switch found - remove manually: $($app.DisplayName)"
                    $desktopFailed++
                    continue
                }
            }
            $process = Start-Process -FilePath $env:ComSpec -ArgumentList @("/d", "/s", "/c", $command) -Wait -PassThru -ErrorAction Stop
        }

        if ($process.ExitCode -in @(0, 3010, 1641)) {
            Write-Host "  Uninstaller completed (exit code $($process.ExitCode))." -ForegroundColor Green
            $desktopRemoved++
        } elseif ($process.ExitCode -in @(1605, 1614)) {
            Write-Host "  Already removed: $($app.DisplayName)" -ForegroundColor DarkYellow
        } else {
            Write-Warning "  Uninstall failed: $($app.DisplayName) (exit code $($process.ExitCode))"
            $desktopFailed++
        }
    } catch {
        Write-Warning "  Failed to remove $($app.DisplayName): $($_.Exception.Message)"
        $desktopFailed++
    }
}

$appxRemoved = 0
$appxFailed = 0
foreach ($pattern in $RemoveAppx) {
    $packages = @(Get-AppxPackage -AllUsers -Name $pattern -ErrorAction SilentlyContinue)
    foreach ($package in $packages) {
        Write-Host "Removing Store app: $($package.Name)"
        try {
            Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
            $appxRemoved++
        } catch {
            Write-Warning "  Store app removal failed for $($package.Name): $($_.Exception.Message)"
            $appxFailed++
        }
    }
}
$left = @(Get-BloatMatches)
Write-Host "Desktop apps removed: $desktopRemoved; desktop removal issues: $desktopFailed; Store apps removed: $appxRemoved; Store app issues: $appxFailed"
if ($left.Count) { Write-Warning "Still installed (remove manually or investigate): $($left.DisplayName -join ', ')" }

# ---------- 2. Local tweaks migrated from preconfigscript.json + Start/Bing defaults ----------
Step "Local system, Explorer, and Start tweaks"
$restartExplorer = $false

if ($DisableActivityHistory) {
    try {
        $sysPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"
        Set-Reg $sysPolicy "EnableActivityFeed"     0
        Set-Reg $sysPolicy "PublishUserActivities"  0
        Set-Reg $sysPolicy "UploadUserActivities"   0
        Write-Host "Disabled Activity History"
    } catch { Write-Warning "Activity History tweak failed: $($_.Exception.Message)" }
}

if ($DisableConsumerFeatures) {
    try {
        Set-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent" "DisableWindowsConsumerFeatures" 1
        Write-Host "Disabled Consumer Features"
    } catch { Write-Warning "Consumer Features tweak failed: $($_.Exception.Message)" }
}

# (File Explorer automatic folder discovery is handled by WinUtil: WPFTweaksDisableExplorerAutoDiscovery in preconfigscript.json)

if ($EnableTaskbarEndTask) {
    try {
        Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" "TaskbarEndTask" 1
        $restartExplorer = $true
        Write-Host "Enabled End Task on taskbar right-click"
    } catch { Write-Warning "Taskbar End Task tweak failed: $($_.Exception.Message)" }
}

try {
    # Hide Start recommendations (the Education flag is optional, see $StartRecommendedUseEducationFlag).
    Set-Reg "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Start" "HideRecommendedSection" 1
    Set-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer" "HideRecommendedSection" 1
    if ($StartRecommendedUseEducationFlag) {
        Set-Reg "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Education" "IsEducationEnvironment" 1
    }
    if ($DisableWindowsWebSearch) {
        # HKCU = the account running this script. Run it from the account that will be used on the PC.
        Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" "BingSearchEnabled" 0
        Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" "CortanaConsent"    0
    }
    $restartExplorer = $true
} catch { Write-Warning "Start menu / search settings failed: $($_.Exception.Message)" }

if ($restartExplorer) {
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue   # Explorer restarts itself
}

# ---------- 3. Time and time zone: automatic ----------
Step "Automatic time and time zone"
try {
    $consent = "Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location"
    # Location access is required for automatic time-zone detection.
    Set-Reg "HKLM:\$consent" "Value" "Allow" "String"
    Set-Reg "HKCU:\$consent" "Value" "Allow" "String"

    Set-Service -Name lfsvc -StartupType Manual -ErrorAction Stop
    if ((Get-Service -Name lfsvc -ErrorAction Stop).Status -ne 'Running') {
        Start-Service -Name lfsvc -ErrorAction Stop
    }

    # Start=3 means the automatic time-zone service is demand-start.
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\tzautoupdate" "Start" 3

    # Make sure Windows Time is running.
    Set-Service -Name w32time -StartupType Automatic -ErrorAction Stop
    if ((Get-Service -Name w32time -ErrorAction Stop).Status -ne 'Running') {
        Start-Service -Name w32time -ErrorAction Stop
    }

    # "Set time automatically": switch it off and back on, the same as toggling it in Settings.
    # Skipped when the PC uses a domain time source (NT5DS), which must be left alone.
    $w32 = "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters"
    $syncType = (Get-ItemProperty -Path $w32 -Name Type -ErrorAction SilentlyContinue).Type
    if ($syncType -in @("NTP", "NoSync", $null)) {
        Set-Reg $w32 "Type" "NoSync" "String"
        Restart-Service -Name w32time -ErrorAction Stop
        Set-Reg $w32 "Type" "NTP" "String"
        Restart-Service -Name w32time -ErrorAction Stop
    } else {
        Write-Host "Windows Time source is '$syncType' (likely domain-joined); leaving it unchanged."
    }

    # Restart the automatic time-zone service and give it a moment before syncing.
    Stop-Service -Name tzautoupdate -Force -ErrorAction SilentlyContinue
    Start-Service -Name tzautoupdate -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 8

    if (-not (Invoke-NativeCommand -FilePath "w32tm.exe" -ArgumentList @("/resync", "/force") -Description "Request Windows time synchronization")) {
        Write-Warning "Automatic time is enabled, but Windows did not confirm an immediate synchronization. Check network access and the configured time source."
    }
} catch { Write-Warning "Automatic time/time zone setup failed: $($_.Exception.Message)" }

# ---------- 4. Edge: Google default search (not locked) ----------
if ($EdgeGoogleDefault) {
    Step "Edge default search engine: Google"
    try {
        $edge    = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"
        $edgeRec = "HKLM:\SOFTWARE\Policies\Microsoft\Edge\Recommended"   # "recommended" = default that users can change
        # Clear the locked (mandatory) versions in case they were set earlier
        foreach ($n in "ManagedSearchEngines","DefaultSearchProviderEnabled","DefaultSearchProviderName","DefaultSearchProviderSearchURL","DefaultSearchProviderSuggestURL") {
            Remove-ItemProperty -Path $edge -Name $n -ErrorAction SilentlyContinue
        }
        Set-Reg $edgeRec "DefaultSearchProviderEnabled"    1
        Set-Reg $edgeRec "DefaultSearchProviderName"       "Google" "String"
        Set-Reg $edgeRec "DefaultSearchProviderSearchURL"  "https://www.google.com/search?q={searchTerms}" "String"
        Set-Reg $edgeRec "DefaultSearchProviderSuggestURL" "https://www.google.com/complete/search?output=chrome&q={searchTerms}" "String"
    } catch { Write-Warning "Edge search engine failed: $($_.Exception.Message)" }
}

# ---------- 4a. Bookmarks bar: Chrome + Edge ----------
if ($BookmarkBar) {
    Step "Bookmarks bar on (Chrome + Edge)"
    try {
        $suffix = if ($LockBookmarkBar) { "" } else { "\Recommended" }
        Set-Reg ("HKLM:\SOFTWARE\Policies\Google\Chrome" + $suffix)   "BookmarkBarEnabled"  1
        Set-Reg ("HKLM:\SOFTWARE\Policies\Microsoft\Edge" + $suffix)  "FavoritesBarEnabled" 1
    } catch { Write-Warning "Bookmarks bar failed: $($_.Exception.Message)" }
}

# ---------- 4b. Power: plugged-in sleep and lid close (battery unchanged) ----------
Step "Power: no sleep, and closing the lid does nothing, while plugged in"
Invoke-NativeCommand -FilePath "powercfg.exe" -ArgumentList @("/change", "standby-timeout-ac", "0") -Description "Disable AC sleep timeout" | Out-Null
# Lid close action while plugged in: 0 = do nothing (battery setting is left alone).
Invoke-NativeCommand -FilePath "powercfg.exe" -ArgumentList @("/setacvalueindex", "SCHEME_CURRENT", "SUB_BUTTONS", "LIDACTION", "0") -Description "Set AC lid-close action" | Out-Null
Invoke-NativeCommand -FilePath "powercfg.exe" -ArgumentList @("/setactive", "SCHEME_CURRENT") -Description "Apply active power plan" | Out-Null

# ---------- 4b1. Hibernation and Fast Startup off ----------
Step "Hibernation and Fast Startup off"
if (Invoke-NativeCommand -FilePath "powercfg.exe" -ArgumentList @("/hibernate", "off") -Description "Disable hibernation") {
    try {
        Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" "HiberbootEnabled" 0
    } catch {
        Write-Warning "Could not disable Fast Startup registry setting: $($_.Exception.Message)"
    }
}

# ---------- 4b2. IPv6 off ----------
if ($DisableIPv6) {
    Step "Turn off IPv6"
    try {
        # Takes effect after a restart, and also covers adapters added later (USB, VPN, etc.)
        Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" "DisabledComponents" 255
        # Takes effect right away on the adapters that exist now
        Disable-NetAdapterBinding -Name "*" -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue
    } catch { Write-Warning "IPv6 failed: $($_.Exception.Message)" }
}

# ---------- 4b3. "Receive updates for other Microsoft products" ON ----------
Step "Receive updates for other Microsoft products: on"
try {
    $sm = New-Object -ComObject Microsoft.Update.ServiceManager
    $null = $sm.AddService2("7971f918-a847-4430-9279-4a52d1efe18d", 7, "")   # Microsoft Update
    Set-Reg "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" "AllowMUUpdateService" 1
} catch { Write-Warning "Microsoft Update setting failed: $($_.Exception.Message)" }

# ---------- 4c. Turn off startup apps ----------
Step "Turn off startup apps"
try {
    $disabledBytes = [byte[]](3,0,0,0,0,0,0,0,0,0,0,0)   # "disabled" marker used by Task Manager
    $cv = "Software\Microsoft\Windows\CurrentVersion"
    $runKeys = @(
        @{ Path = "HKCU:\$cv\Run";                                  Approved = @("HKCU:\$cv\Explorer\StartupApproved\Run") },
        @{ Path = "HKLM:\$cv\Run";                                  Approved = @("HKCU:\$cv\Explorer\StartupApproved\Run", "HKLM:\$cv\Explorer\StartupApproved\Run") },
        @{ Path = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"; Approved = @("HKCU:\$cv\Explorer\StartupApproved\Run32", "HKLM:\$cv\Explorer\StartupApproved\Run32") }
    )
    $found = @{}
    foreach ($rk in $runKeys) {
        if (-not (Test-Path $rk.Path)) { continue }
        $item = Get-ItemProperty $rk.Path
        foreach ($prop in ($item.PSObject.Properties | Where-Object { $_.Name -notlike "PS*" })) {
            foreach ($app in $StartupToDisable.Keys) {
                $hit = $StartupToDisable[$app] | Where-Object { $prop.Name -like $_ -or "$($prop.Value)" -like $_ }
                if ($hit) {
                    foreach ($ap in $rk.Approved) {
                        Set-Reg $ap $prop.Name $disabledBytes "Binary"
                    }
                    $found[$app] = $true
                    Write-Host "Turned off startup: $app  ($($prop.Name))"
                }
            }
        }
    }
    # Store (UWP) apps that start with Windows, such as Mixed Reality Link
    $sad = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData"
    if (Test-Path $sad) {
        foreach ($pkg in Get-ChildItem $sad -ErrorAction SilentlyContinue) {
            foreach ($app in $StartupToDisable.Keys) {
                if ($StartupToDisable[$app] | Where-Object { $pkg.PSChildName -like $_ }) {
                    foreach ($task in Get-ChildItem $pkg.PSPath -ErrorAction SilentlyContinue) {
                        # Only change subkeys that already hold a startup State; skip data subkeys.
                        $state = (Get-ItemProperty -LiteralPath $task.PSPath -Name "State" -ErrorAction SilentlyContinue).State
                        if ($null -eq $state) { continue }
                        Set-ItemProperty -LiteralPath $task.PSPath -Name "State" -Value 1 -ErrorAction SilentlyContinue   # 1 = disabled by user
                        $found[$app] = $true
                        Write-Host "Turned off startup: $app  ($($pkg.PSChildName))"
                    }
                }
            }
        }
    }
    foreach ($app in $StartupToDisable.Keys) {
        if (-not $found[$app]) { Write-Host "Not found in startup (already off or named differently): $app" -ForegroundColor DarkYellow }
    }
} catch { Write-Warning "Startup apps failed: $($_.Exception.Message)" }

# ---------- 5. Review ----------
Step "Review"
Write-Host "Time zone: $((Get-TimeZone).Id)   Time now: $(Get-Date -Format 'h:mm tt')  - confirm both look right" -ForegroundColor Yellow

Write-Host "`nPC name: $env:COMPUTERNAME" -ForegroundColor Yellow

# ---------- Optional: BulkCrapUninstaller (before the restart prompt) ----------
$bcuAnswer = Read-Host "Install BulkCrapUninstaller (bulk app uninstaller)? (y/N)"
if ($bcuAnswer -match '^[Yy]') {
    Step "Install BulkCrapUninstaller"
    $bcuInstalled = Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Bulk Crap Uninstaller*" }
    if ($bcuInstalled) {
        Write-Host "BulkCrapUninstaller is already installed." -ForegroundColor Green
    } elseif (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        Write-Warning "BulkCrapUninstaller was not installed because winget is not available. Install it manually from https://bcuninstaller.com/"
    } elseif (-not (Invoke-NativeCommand -FilePath "winget.exe" -ArgumentList @("install", "--id", "Klocman.BulkCrapUninstaller", "--exact", "--silent", "--accept-package-agreements", "--accept-source-agreements") -Description "Install BulkCrapUninstaller")) {
        Write-Host "BulkCrapUninstaller was not installed. Install it manually from https://bcuninstaller.com/." -ForegroundColor Yellow
    }
}

# ---------- Summary ----------
Step "Summary"
if ($script:SetupWarnings.Count -eq 0) {
    Write-Host "Setup finished with no warnings." -ForegroundColor Green
} else {
    Write-Host "Setup finished with $($script:SetupWarnings.Count) warning(s) to review:" -ForegroundColor Yellow
    foreach ($w in $script:SetupWarnings) { Write-Host "  - $w" -ForegroundColor Yellow }
}
Write-Host "A restart is recommended (IPv6, Fast Startup, power, policy and Explorer changes finish after a reboot)."
if ($TranscriptStarted) { Write-Host "Log file: $LogFile" -ForegroundColor DarkGray }

$r = Read-Host "Restart now? (y/N)"
if ($r -match '^[Yy]$') {
    if ($TranscriptStarted) {
        try { Stop-Transcript | Out-Null } catch { }
    }
    Restart-Computer -Force
} else {
    if ($TranscriptStarted) {
        try {
            Stop-Transcript | Out-Null
            Write-Host "Setup log saved to: $LogFile" -ForegroundColor Green
        } catch { }
    }
}
