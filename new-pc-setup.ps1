# new-pc-setup.ps1 - New PC Setup wrapper around Chris Titus WinUtil
# Run on a new PC (PowerShell):
#   irm https://jace-aetech.github.io/newpc-setup/new-pc-setup.ps1 | iex

# ---------- Settings ----------
$Repo              = "https://jace-aetech.github.io/newpc-setup"
$EdgeGoogleDefault = $true   # Edge: Google as the default search engine (users can still change it)
$DisableIPv6       = $true   # turn IPv6 off on all network adapters
$BookmarkBar       = $true   # Chrome + Edge: show the bookmarks/favorites bar
$LockBookmarkBar   = $false  # $true = bar is forced on and users can't hide it; $false = it's a default they can change

# Local tweak toggles (migrated from preconfigscript.json)
$DisableActivityHistory        = $true
$DisableConsumerFeatures       = $true
$DisableExplorerAutoDiscovery  = $true
$EnableTaskbarEndTask          = $true
$DisableStoreSearch            = $true

# Bloat to remove. Wildcards (*) are allowed. Lenovo Vantage and Dell Command Update are NOT matched on purpose.
$RemoveApps = @(
    "Dell Optimizer*", "*SupportAssist*",                                  # Dell
    "Lenovo Now*", "Lenovo Vantage Now*", "Lenovo AI Now*", "Lenovo Arena*",  # Lenovo
    "*McAfee*"                                                             # McAfee (all editions, WebAdvisor, etc.)
)
$RemoveAppx = @("*DellOptimizer*", "*SupportAssist*", "*LenovoNow*", "*McAfee*")   # Store-style (UWP) versions

# Startup apps to turn off. Each entry is matched against the startup entry's name and its command.
# (Same effect as switching it off in Task Manager > Startup apps.) Add more as needed.
$StartupToDisable = [ordered]@{
    "Microsoft Edge"                     = @("MicrosoftEdgeAutoLaunch*", "*msedge.exe*")
    "Mixed Reality Link"                 = @("*MixedReality*", "*Mixed Reality*")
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
    if ($PSCommandPath) {
        # Running from a file (for example a USB drive): relaunch that same file
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"`$env:AETECH_CONFIRMED='1'; & '$PSCommandPath'`""
    } else {
        # Running from the one-line irm command: download the script again in the admin window
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"`$env:AETECH_CONFIRMED='1'; irm '$Repo/new-pc-setup.ps1' | iex`""
    }
    return
}

function Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Set-Reg($Path, $Name, $Value, $Type = "DWord") {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $Type
}

# ---------- 1. Chris Titus tweaks (from preconfigscript.json) ----------
Step "Windows tweaks"
# If this script is run from a folder or USB drive, files next to it are used when present:
#   preconfigscript.json  -> used instead of the GitHub copy
#   winutil.ps1           -> used instead of downloading WinUtil (optional; it won't auto-update)
$localJson    = if ($PSScriptRoot) { Join-Path $PSScriptRoot "preconfigscript.json" }
$localWinutil = if ($PSScriptRoot) { Join-Path $PSScriptRoot "winutil.ps1" }

if ($localWinutil -and (Test-Path $localWinutil)) {
    Write-Host "Using local winutil.ps1" -ForegroundColor Yellow
    $winutil = (Get-Content $localWinutil -Raw -Encoding UTF8).TrimStart([char]0xFEFF)
} else {
    $winutil = irm "https://christitus.com/win"
}
# Hide WinUtil's own ASCII banner. If WinUtil ever changes the banner so this no longer matches,
# nothing is removed and the script simply runs with the banner showing.
$winutil = [regex]::Replace($winutil, '(?s)Write-Host @"\s*\r?\n\s*C{5,}T{5,}.*?\r?\n"@', '', 1)

if ($localJson -and (Test-Path $localJson)) {
    Write-Host "Using local preconfigscript.json" -ForegroundColor Yellow
    $configSource = $localJson
} else {
    $configSource = "$Repo/preconfigscript.json"
}
& ([ScriptBlock]::Create($winutil)) -Config $configSource

# ---------- 1b. Bloat removal ----------
Step "Bloat removal"
$uninstallKeys = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                 "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
function Get-BloatMatches {
    Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | Where-Object {
        $n = $_.DisplayName
        $n -and ($RemoveApps | Where-Object { $n -like $_ })
    }
}
foreach ($app in Get-BloatMatches) {
    Write-Host "Removing: $($app.DisplayName)"
    try {
        if ($app.UninstallString -match '(?i)msiexec') {
            $guid = [regex]::Match($app.UninstallString, '\{[0-9A-Fa-f-]+\}').Value
            Start-Process msiexec -ArgumentList "/x $guid /qn /norestart" -Wait
        } elseif ($app.QuietUninstallString) {
            Start-Process cmd -ArgumentList "/c $($app.QuietUninstallString)" -Wait
        } else {
            Write-Warning "  No silent uninstaller found - remove manually: $($app.DisplayName)"
        }
    } catch { Write-Warning "  Failed: $($_.Exception.Message)" }
}
foreach ($pattern in $RemoveAppx) {
    Get-AppxPackage -AllUsers -Name $pattern -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Host "Removing Store app: $($_.Name)"
        Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue
    }
}
$left = @(Get-BloatMatches)
if ($left.Count) { Write-Warning "Still installed (remove manually): $($left.DisplayName -join ', ')" }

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

if ($DisableExplorerAutoDiscovery) {
    try {
        $shellRoot = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell"
        foreach ($sub in @("Bags", "BagMRU")) {
            $bagPath = Join-Path $shellRoot $sub
            if (Test-Path $bagPath) { Remove-Item -Path $bagPath -Recurse -Force -ErrorAction SilentlyContinue }
        }
        Set-Reg $shellRoot "NoAutoUpdate" 1
        $restartExplorer = $true
        Write-Host "Disabled File Explorer automatic folder discovery"
    } catch { Write-Warning "Explorer AutoDiscovery tweak failed: $($_.Exception.Message)" }
}

if ($EnableTaskbarEndTask) {
    try {
        Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings" "TaskbarEndTask" 1
        $restartExplorer = $true
        Write-Host "Enabled End Task on taskbar right-click"
    } catch { Write-Warning "Taskbar End Task tweak failed: $($_.Exception.Message)" }
}

try {
    Set-Reg "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Start"     "HideRecommendedSection" 1
    Set-Reg "HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Education" "IsEducationEnvironment"  1
    Set-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer"              "HideRecommendedSection" 1
    if ($DisableStoreSearch) {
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
    # Location access ON (needed for the automatic time zone), system-wide and for this user
    Set-Reg "HKLM:\$consent" "Value" "Allow" "String"
    Set-Reg "HKCU:\$consent" "Value" "Allow" "String"
    Set-Service lfsvc -StartupType Manual -ErrorAction SilentlyContinue
    Start-Service lfsvc -ErrorAction SilentlyContinue

    # "Set time zone automatically" ON
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\tzautoupdate" "Start" 3     # 3 = on demand = automatic time zone ON

    # "Set time automatically" - switched off and back on, the same as toggling it in Settings
    Set-Service w32time -StartupType Automatic -ErrorAction SilentlyContinue
    $w32 = "HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters"
    Set-Reg $w32 "Type" "NoSync" "String"
    Restart-Service w32time -ErrorAction SilentlyContinue
    Set-Reg $w32 "Type" "NTP" "String"
    Restart-Service w32time -ErrorAction SilentlyContinue

    # Restart the automatic time zone service, give it a moment, then force a sync
    Stop-Service tzautoupdate -Force -ErrorAction SilentlyContinue
    Start-Service tzautoupdate -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 8
    w32tm /resync /force | Out-Null
} catch { Write-Warning "Automatic time/time zone failed: $($_.Exception.Message)" }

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
powercfg /change standby-timeout-ac 0
# Lid close action while plugged in: 0 = do nothing (battery setting is left alone)
powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0
powercfg /setactive SCHEME_CURRENT

# ---------- 4b1. Hibernation and Fast Startup off ----------
Step "Hibernation and Fast Startup off"
powercfg /hibernate off
Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" "HiberbootEnabled" 0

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
                        Set-ItemProperty -Path $task.PSPath -Name "State" -Value 1 -ErrorAction SilentlyContinue   # 1 = disabled by user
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

$r = Read-Host "Restart now? (y/N)"
if ($r -eq "y") { Restart-Computer -Force }
