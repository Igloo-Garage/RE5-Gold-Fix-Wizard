<div align="center">

# RE5-Gold-Fix-Wizard

**An all-in-one compatibility & repair tool for Resident Evil 5 (Gold Edition) on modern Windows.**

Fixes the startup crashes that Capcom's 2009 MT Framework engine never outgrew — no clean reinstall, no manual hex editing, no forum archaeology.

![Windows](https://img.shields.io/badge/Windows-7%20%7C%2010%20%7C%2011-0078D6?style=for-the-badge&logo=windows&logoColor=white)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![C++](https://img.shields.io/badge/D3D9%20Proxy-C%2B%2B-00599C?style=for-the-badge&logo=c%2B%2B&logoColor=white)
![Version](https://img.shields.io/badge/Version-1.4-2ea44f?style=for-the-badge)

</div>

---

## Why this exists

Resident Evil 5 was built on Capcom's MT Framework engine in 2009. It assumes a 4-core CPU, a handful of display modes, and DLLs that Windows shipped with a decade and a half ago. None of that is true on modern PCs — which is why the game, and especially the HD texture pack, crashes with `0x0000007e` for so many players.

This tool bundles every fix the community has had to explain one forum thread at a time into a single menu-driven wizard, and adds one **native D3D9 display-mode proxy** (v1.4) that nobody else has shipped.

## Features

![RE5 Fix Wizard interface](screenshots/RE5Fix_interface.png)

| # | Option | What it fixes |
|---|--------|---------------|
| 0 | Install/repair required runtimes | Missing DirectX / VC++ redists |
| 1 | Enable 4GB (LAA) memory flag | HD texture pack: green textures / VRAM crashes |
| 2 | Install DXVK (Vulkan) mode | Stutter, alt-tab frame drops |
| 3 | High-core CPU compatibility | Crashes on i7/i9 with 8+ cores |
| 4 | Install FusionFix | FOV, ultrawide, modern display fixes |
| 5 | Emergency reset (windowed + 60Hz) | ERR09 / black screen |
| 6 | Clean all patches | xinput1_3.dll conflicts, restore to clean state |
| 7 | Steam protocol shortcut | HD pack startup crash |
| 8 | Balanced graphics mode | Lower VRAM, lock 60 FPS |
| **9** | **Install RE5 Display Mode Proxy** *(v1.4)* | **4K high-refresh / DSR / VSR 0x0000007e crash** |
| **10** | **Uninstall RE5 Display Mode Proxy** *(v1.4)* | Reversible removal |

### The v1.4 fix that inspired this release

The MT Framework engine hardcodes a **256-entry display-mode array**. D3D9 reports modes from your driver — on a 4K 144Hz screen with NVIDIA DSR or AMD VSR enabled, or a TV with hundreds of EDID modes, the driver can report **more than 256**. The engine walks past the end of the array and blows the stack before the logo even shows. Same `0x0000007e`.

The included `d3d9.dll` proxy intercepts `Direct3DCreate9` and hooks the `IDirect3D9` vtable's `GetAdapterModeCount` / `EnumAdapterModes`, trims the mode list to a deduplicated whitelist (desktop native resolution first, then 720p / 1080p / 2K / 4K, high refresh rates preserved) and caps the reported count at **200**.

- Native D3D9 — **no Vulkan, no DXVK, no runtime dependencies**
- ~32 KB, applies silently at game start
- Every original DLL is backed up before patching; fully reversible via Option 10

## System requirements

- **Windows 7 / 10 / 11** (x86 & x64 both supported — the game itself is a 32-bit process)
- PowerShell 5.1 or later (built into Windows)
- Visual C++ Redistributable 2010 x86 *(Option 0 can install it for you)*

## Usage

### Windows 10 / 11

1. Unzip the release anywhere.
2. Right-click **`RE5_Fixer.bat`** → Run as administrator *(or just double-click — it self-elevates)*.
3. Follow the numbered menu. Start with **Option 1** (4GB patch), then **Option 9** if you're on a 4K/high-refresh display.

### Windows 7

1. Unzip the release.
2. Copy **`RE5_Fixer for win7.bat`** into the `win7_runtime_fixes` folder.
3. Double-click it. If the game won't start, install the runtimes in that folder (.NET 4.8 / WMF 5.1) first.

> The wizard auto-detects your game folder from the Steam registry (`steamapps\common\Resident Evil 5`) or the current directory.

## How it works

```
RE5_Fixer.bat  (launcher: UAC elevate → Windows Terminal → powershell)
        │
        ▼
RE5_Fix_Wizard.ps1  (menu + logic dispatch)
        │
        ├── Direct PE edit      → 4GB (LAA) flag in re5dx9.exe
        ├── INI / config edits  → RE5Fix.ini, config.ini
        ├── File management     → install / backup / clean patches
        └── build\d3d9.dll      → D3D9 display-mode proxy (v1.4)
```

Every modification is preceded by an automatic backup; no file is ever deleted without a backup first.

## Building the D3D9 proxy from source

Only needed if you want to rebuild the proxy DLL yourself.

**Prerequisites:** Visual Studio Build Tools with the `VC.Tools.x86.x64` component.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-d3d9.ps1
```

Output: `build\d3d9.dll` (x86 Release, ~32 KB).

Source lives in [`src/d3d9/`](src/d3d9/) — the vtable-hook pattern in `d3d9.cpp` is a clean reference for any D3D9 proxy project.

## Project structure

```
├── RE5_Fixer.bat                  # Win10/11 launcher
├── RE5_Fixer for win7.bat         # Win7 launcher
├── scripts/
│   ├── RE5_Fix_Wizard.ps1         # Main wizard (CN)
│   ├── RE5_Fix_Wizard_EN.ps1      # Main wizard (EN)
│   └── build-d3d9.ps1             # Proxy build script
├── src/d3d9/                      # Proxy source (C++, .def, .rc, .ini)
├── patches/                       # DXVK + FusionFix payloads
├── support/                       # Runtimes (VC++, DirectX, Vulkan RT)
├── build/                         # Compiled d3d9.dll
└── build-release.ps1              # Packaging (CN → release\ , EN → release_EN\)
```

## FAQ

**Q: I still get 0x0000007e after running every option.**
Install the runtimes with Option 0, then confirm your GPU driver includes the 32-bit Vulkan runtime (`C:\Windows\SysWOW64\vulkan-1.dll`). Lite Windows builds also need Media Features (`optionalfeatures`) for the intro movie.

**Q: Does this work with the Steam / disc / other versions?**
Targeted and verified on the Steam **Gold Edition**. Community fixes for other builds (QOL Fixes, etc.) are generally compatible via FusionFix.

**Q: I installed DXVK, then the proxy — now what?**
They are mutually exclusive by design (both use the `d3d9.dll` slot). Run Option 6 to clean, then pick one.

**Q: Will this get me banned anywhere?**
It only modifies local game files — no anti-cheat involved. RE5 has no multiplayer that enforces such things.

## Disclaimer

- Modifying `re5dx9.exe` and adding DLLs to the game directory may be flagged by some antivirus products. Backups are created automatically before every change.
- The tool is provided as-is, without warranty. Use at your own risk.

## License

This project is licensed under the [MIT License](LICENSE) — the D3D9 proxy source is free to study, reuse, and build on.

## Thanks

- **Lyall / RE5Fix** — FOV, ultrawide, and resolution-limit fixes used by this tool.
- The Resident Evil community — for fifteen years of keeping a great game playable.

---

*Built for the players who just want to play the game.*
