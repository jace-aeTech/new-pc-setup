# aeTech New PC Setup

Automated setup for new Windows PCs. The script applies selected Windows tweaks, removes configured manufacturer/OEM bloatware, adjusts a few defaults, and asks for confirmation before making changes. It does **not** install Windows updates.

## What the setup changes

The current configuration can:

- Apply the selected Chris Titus WinUtil tweaks from `preconfigscript.json` (the complex or update-sensitive ones, including File Explorer automatic folder discovery, Telemetry, Widgets, Windows AI and Edge debloat).
- Remove the configured Dell, Lenovo, Motorola (Smart Connect), and McAfee applications, including Lenovo Smart Note. The script uses the app's quiet uninstall command when one is registered, and otherwise adds a known vendor silent switch or the uninstaller's standard silent switch (Inno Setup or NSIS). Apps with no known safe silent switch are listed as warnings for manual removal.
- Remove matching Microsoft Store app packages.
- Disable selected startup entries.
- Disable Activity History and Windows Consumer Features.
- Adjust selected Start menu and search settings, including hiding the Start menu Recommended section and turning off Bing/Cortana results in Windows search.
- Turn on automatic time and time zone (including switching "Set time automatically" off and on, as in Settings, unless the PC uses a domain time source) and request a time synchronization.
- Set Google as Edge's recommended default search provider.
- Enable the bookmarks/favorites bar in Chrome and Edge.
- Adjust plugged-in sleep/lid behavior and disable hibernation/Fast Startup.
- Enable Microsoft Update for other Microsoft products.
- At the end, before the restart prompt, ask whether to install BulkCrapUninstaller and install it silently with `winget` if you answer yes.

Some settings are controlled by variables near the top of `new-pc-setup.ps1`. Review those values before deploying to a batch of PCs. In particular, review the IPv6 setting and power defaults for the environment in which the PC will be used.

## Files

| File | What it is |
| --- | --- |
| `new-pc-setup.ps1` | Main setup script and configuration toggles |
| `preconfigscript.json` | List of WinUtil tweaks applied by the script |
| `Run-Setup.bat` | Double-click launcher for running the script from a USB drive or folder |
| `winutil.ps1` | Optional local copy of WinUtil; if present beside the script, it is used instead of downloading the latest version |

## Internet requirements

An internet connection is required for the normal setup flow because WinUtil is downloaded from `https://christitus.com/win` when a local `winutil.ps1` is not supplied. If `preconfigscript.json` is not beside the script, the configuration file is read from this repository.

For more repeatable deployments, place a reviewed/tested `winutil.ps1` beside `new-pc-setup.ps1` and keep it updated deliberately. The script executes WinUtil code, so only use a copy from a source you trust and have reviewed. The GitHub-hosted one-line launcher also downloads and executes the repository script; inspect the script before running it on production/customer systems.

## Option 1: Run from PowerShell (needs internet)

Open PowerShell on the new PC and run:

```powershell
irm https://jace-aeTech.github.io/new-pc-setup/new-pc-setup.ps1 | iex
```

You do not need to open PowerShell as administrator. The script requests administrator rights itself. If the UAC prompt is declined, setup exits without applying changes.

## Option 2: Run from a USB drive

1. On any PC, click the green **Code** button on this page, choose **Download ZIP**, and extract it.
2. Copy `new-pc-setup.ps1`, `preconfigscript.json`, and `Run-Setup.bat` onto the USB drive in the same folder.
3. Optionally add a reviewed `winutil.ps1` to that same folder to avoid downloading WinUtil at runtime.
4. Plug the drive into the new PC and double-click **`Run-Setup.bat`**.

If Windows shows a "Windows protected your PC" warning, review the source and publisher before choosing **More info** and **Run anyway**.

The setup script uses the local `preconfigscript.json` and `winutil.ps1` when present. If the JSON file is missing, it falls back to the copy hosted on GitHub. If the local WinUtil script is missing, it downloads WinUtil. Therefore, the USB workflow still needs internet unless both supporting files are supplied locally.

## Logs

The script attempts to create a timestamped transcript log under:

```text
C:\ProgramData\aeTech\NewPCSetup\Logs
```

The log records the setup session, including warnings and command output. If logging cannot be started, setup continues and displays a warning. Review the log when troubleshooting a setting or removal that did not complete.

## Troubleshooting

- **UAC prompt was cancelled:** Run the launcher again and approve the administrator prompt. No setup changes are made when elevation is cancelled.
- **WinUtil could not download:** Check internet access and whether `https://christitus.com/win` is reachable. Alternatively, place a reviewed `winutil.ps1` beside the setup script.
- **A tweak or power setting failed:** Review the warning in the PowerShell window and the timestamped log. Some settings vary by Windows edition, build, hardware, or device policy.
- **An application was not removed:** Some OEM applications do not provide a silent uninstaller, may be protected, or may have a different display name. Review the removal summary and remove remaining applications manually if appropriate.
- **Time did not synchronize immediately:** Automatic time is enabled and a sync is requested, but the PC still needs a reachable configured time source. Check network connectivity and the Windows Time service.
- **Need to run manually:** Open an elevated PowerShell window, change to the folder containing the script, and run `.\new-pc-setup.ps1`.

## Keeping the USB drive current

When files change on GitHub, download a fresh ZIP and copy the updated files over the ones on the USB drive. If you keep a local `winutil.ps1`, update it separately when you intentionally approve a newer WinUtil version.

## Notes

- Run the script before anyone opens or configures Edge and Chrome for the first time. Browser defaults may not override choices already made in an existing profile.
- The script applies a mixture of machine-wide and current-user settings. Run it from the Windows account that will use the PC for settings stored under `HKCU`.
- Some changes require Explorer to restart or Windows to reboot before they are fully reflected.
- At the end, before the restart prompt, the script asks whether to install BulkCrapUninstaller. It then prints a summary listing every warning from the run (including WinUtil's) and the log file location, and last asks whether to restart.
- If the Start menu's Recommended section is still visible on Windows 11 Pro, set `$StartRecommendedUseEducationFlag = $true` near the top of `new-pc-setup.ps1`. That also sets the Education flag, which can change other Windows behavior, so it is off by default.
- Do not add passwords, customer information, or NinjaOne links to this repository. It is public.
