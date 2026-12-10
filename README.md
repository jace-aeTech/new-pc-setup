# aeTech New PC Setup

Setup script for new Windows PCs. It applies a set of Windows tweaks, removes bloatware, and sets a few defaults. It asks for confirmation before it starts. It does not install updates.

## Files

| File | What it is |
| --- | --- |
| `new-pc-setup.ps1` | The main setup script |
| `preconfigscript.json` | The list of Windows tweaks the script applies |
| `Run-Setup.bat` | Double-click launcher for running the script from a USB drive or a folder |

## Option 1: Run from PowerShell (needs internet)

Open PowerShell on the new PC and run:

```powershell
irm https://raw.githubusercontent.com/jace-aeTech/newpc-setup/main/new-pc-setup.ps1 | iex
```

You don't need to open PowerShell as admin. The script asks for admin rights itself.

## Option 2: Run from a USB drive

1. On any PC, click the green **Code** button on this page, then **Download ZIP**, and extract it.
2. Copy `new-pc-setup.ps1`, `preconfigscript.json` and `Run-Setup.bat` onto the USB drive, all in the same folder.
3. Plug the drive into the new PC and double-click **`Run-Setup.bat`**.

If Windows shows a "Windows protected your PC" warning, click **More info**, then **Run anyway**.

The setup script uses the `preconfigscript.json` on the drive if it's there, and falls back to the copy on GitHub if it isn't. It still needs internet for the tweaks.

## Keeping the USB drive current

When the files change on GitHub, download a fresh ZIP and copy the three files over the ones on the drive.

## Notes

- Run the script before anyone opens or sets up Edge and Chrome for the first time. The browser defaults it sets won't override changes already made.
- Don't add passwords, customer information or NinjaOne links to this repo. It is public.
