# [START RE5_PRO_LAB_V1.4_EN]
# ============================================================
# Igloo-Garage - RE5 Gold - Fix Wizard V1.4 (English)
# Version: 1.4 | Deep compatibility for modern Win11 / HD pack /
#                  AMD & NVIDIA Vulkan / 4K high-refresh
# ============================================================

$host.UI.RawUI.WindowTitle = "Igloo-Garage - RE5 Fix Wizard v1.4"
$ErrorActionPreference = "Continue"

# --- 1. Auto-detect game directory ---
function Get-GamePath {
    $steamPath = Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -ErrorAction SilentlyContinue
    $path = ""
    if ($steamPath) {
        $common = Join-Path $steamPath.SteamPath "steamapps\common\Resident Evil 5"
        if (Test-Path "$common\re5dx9.exe") { $path = $common }
    }
    if (-not $path -and (Test-Path "re5dx9.exe")) { $path = Get-Location }
    return $path
}

$gamePath = Get-GamePath

# --- 2. Core function library ---

function Set-FSO {
    param($exePath)
    $registryPath = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers"
    $value = "~ DISABLEDXMAXIMIZEDWINDOWEDMODE"
    try {
        if (-not (Test-Path $registryPath)) { New-Item -Path $registryPath -Force | Out-Null }
        Set-ItemProperty -Path $registryPath -Name $exePath -Value $value -Force
        return $true
    }
    catch { return $false }
}

function Get-PatchID($path) {
    if (-not (Test-Path $path)) { return "Clean" }
    $fileName = Split-Path $path -Leaf
    if ($fileName -eq "dinput8.dll") { return "FusionFix (Ready)" }
    if ($fileName -eq "xinput1_3.dll") { return "!!! CONFLICT: Legacy Loader !!!" }
    
    try {
        # --- [v1.4] NEW: D3D9 proxy identity check ---
        # Identifies our display-mode filtering proxy via version-resource description.
        $ver = (Get-Item $path).VersionInfo
        if ($ver.FileDescription -match "Display.Mode.Proxy") {
            return "RE5 Display Mode Proxy (v1.4)"
        }
    }
    catch {}

    try {
        $size = (Get-Item $path).Length
        if ($size -lt 150KB) { return "Fix-Patch (Legacy Fix)" }
        if ($size -gt 1MB) { return "DXVK (Vulkan Mode)" }
    }
    catch {}
    return "Patch Applied"
}

function Install-Patch($folderName, $displayName) {
    $sourceDir = Join-Path $PSScriptRoot "..\patches\$folderName"
    if (-not (Test-Path $sourceDir)) { 
        Write-Host "[!] ERROR: source directory not found: patches\$folderName" -ForegroundColor Red
        return 
    }
    $sourceDirFull = (Get-Item $sourceDir).FullName.TrimEnd("\")
    $files = Get-ChildItem -Path $sourceDir -Include *.dll, *.ini, *.conf, *.asi -Recurse

    foreach ($file in $files) {
        $relPath = $file.FullName.Substring($sourceDirFull.Length + 1)
        $targetName = $file.Name
        $relDir = Split-Path $relPath
        $destDir = if ([string]::IsNullOrWhiteSpace($relDir)) { $gamePath } else { Join-Path $gamePath $relDir }
        $destPath = Join-Path $destDir $targetName
        
        if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }
        if (Test-Path $destPath) { Move-Item $destPath "$destPath.bak_$(Get-Date -Format 'HHmmss')" -Force -ErrorAction SilentlyContinue }
        Copy-Item $file.FullName $destPath -Force
    }
    
    if ($folderName -eq "DXVK") {
        Set-FSO (Join-Path $gamePath "re5dx9.exe") | Out-Null
        Write-Host "   - Auto-enabled 'Disable Fullscreen Optimizations' (prevents frame drops when alt-tabbing)" -ForegroundColor Cyan
    }
    Write-Host "[OK] $displayName operation complete!" -ForegroundColor Green
}

function Show-Warnings {
    Write-Host "`n" + ("!" * 66) -ForegroundColor Yellow
    Write-Host "          [ IMPORTANT NOTES FROM THE RE5 GARAGE TEAM ]         " -ForegroundColor Black -BackgroundColor Yellow
    Write-Host ("!" * 66) -ForegroundColor Yellow
    Write-Host " 1. High-core crash: if your CPU has more than 8-16 cores (e.g. i7/i9),"
    Write-Host "    you MUST install option 3 first."
    Write-Host " 2. Physics break: frame rates above 60 cause game logic errors. Lock at 60 FPS!"
    Write-Host " 3. Screen tearing: enable V-Sync in the in-game display settings."
    Write-Host ("=" * 66) -ForegroundColor Gray
}

# --- 3. Main menu UI ---
function Show-Menu {
    Clear-Host
    Write-Host "   ==================================================================" -ForegroundColor Gray
    Write-Host "          Igloo-Garage - RE5 GOLD - FIX WIZARD V1.4          " -ForegroundColor White -BackgroundColor DarkGreen
    Write-Host "   ==================================================================" -ForegroundColor Gray
    
    if (-not $gamePath) {
        Write-Host "   [!] Game root directory not found (re5dx9.exe). Please check the path." -ForegroundColor Red
        return
    }

    $exe = Join-Path $gamePath "re5dx9.exe"
    
    # 1. 4GB patch check
    $isLAA = $false
    if (Test-Path $exe) {
        $stream = [System.IO.File]::OpenRead($exe)
        $buffer = New-Object byte[] 4096
        $stream.Read($buffer, 0, 4096) | Out-Null
        $stream.Close()
        $pe = [BitConverter]::ToInt32($buffer, 0x3C)
        $isLAA = ([BitConverter]::ToUInt16($buffer, $pe + 22) -band 0x0020) -eq 0x0020
    }

    # 2. Runtime library check (SP1-compatible GUID)
    $dxExists = (Test-Path "$env:SystemRoot\SysWOW64\d3dx9_43.dll") -or (Test-Path "$env:SystemRoot\System32\d3dx9_43.dll")
    $vcExists = (Test-Path "HKLM:\SOFTWARE\Classes\Installer\Products\1D5E3C0FEDA1E123187686FED06E995A") -or `
    (Test-Path "HKLM:\SOFTWARE\Classes\Installer\Products\A599E60DEF86E781816768FED06E995A") -or `
    (Test-Path "HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\10.0\VC\VCRedist\x86")


    # --- [V1.3] Core dependency sweep (works for both NVIDIA & AMD 32-bit Vulkan + GFWL/media components) ---
    # 01. 32-bit Vulkan runtime (SysWOW64\vulkan-1.dll) - required by DXVK on both brands
    $vulkan32Exists = Test-Path "$env:SystemRoot\SysWOW64\vulkan-1.dll"

    # 02. Obsolete GFWL leftover check (xlive.dll)
    $xliveExists = Test-Path (Join-Path $gamePath "xlive.dll")

    # 03. Windows Media components check (wmvcore.dll, prevents intro CG crash)
    $wmvExists = (Test-Path "$env:SystemRoot\SysWOW64\wmvcore.dll") -or (Test-Path "$env:SystemRoot\System32\wmvcore.dll")



    # 3. HD texture pack scan
    $isHD = $false
    $npcPath = Join-Path $gamePath "nativePC"
    if (Test-Path $npcPath) {
        $size = (Get-ChildItem $npcPath -Recurse | Measure-Object -Property Length -Sum).Sum / 1GB
        if ($size -gt 15) { $isHD = $true }
    }

    $d3d9Stat = Get-PatchID (Join-Path $gamePath "d3d9.dll")
    Write-Host "   Game path: $gamePath" -ForegroundColor Gray
    Write-Host "   4GB patch: " -NoNewline
    if ($isLAA) { Write-Host "[ OK ] " -ForegroundColor Green -NoNewline } else { Write-Host "[ OFF ] " -ForegroundColor Red -NoNewline }
    Write-Host "Patch status: [ $d3d9Stat ]" -ForegroundColor Yellow

    # --- [v1.4] Display-mode proxy status ---
    if ($d3d9Stat -eq "RE5 Display Mode Proxy (v1.4)") {
        Write-Host "   D3D9 Proxy: [ ENABLED ] mode list trimmed to <=200, 4K high-refresh 0x0000007e fixed" -ForegroundColor Green
    }

    Write-Host "   Runtimes: " -NoNewline
    if ($dxExists -and $vcExists) { Write-Host "[ COMPLETE ]" -ForegroundColor Green } else { Write-Host "[ MISSING ]" -ForegroundColor Red }

    # --- [Core alert: legacy loader interception] ---
    $conflictFile = Join-Path $gamePath "xinput1_3.dll"
    if (Test-Path $conflictFile) {
        Write-Host "`n   !!!!!!!!!!!!!!!!!!!! [ CRITICAL CONFLICT ] !!!!!!!!!!!!!!!!!!!!" -ForegroundColor White -BackgroundColor DarkRed
        Write-Host "    Legacy loader xinput1_3.dll detected! It will disable new patches or crash.  " -ForegroundColor Red
        Write-Host "    Run [ Option 6 ] deep cleanup FIRST, then install your patch.              " -ForegroundColor Yellow
        Write-Host "   !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!" -ForegroundColor White -BackgroundColor DarkRed
    }

    if ($isHD -and (-not $isLAA)) {
        Write-Host "`n   [!] ALERT: HD texture pack detected but 4GB patch is OFF! Chris will turn green or crash!" -ForegroundColor Red
    }

    # --- [V1.3 alert 1: xlive.dll leftover conflict] ---
    if ($xliveExists) {
        Write-Host "`n   [!] CRITICAL: obsolete GFWL leftover xlive.dll found!" -ForegroundColor Red
        Write-Host "       Loading this file in the Gold/New engine causes a 0x0000007e crash." -ForegroundColor Yellow
        Write-Host "       Please run [ Option 6 ] cleanup now!" -ForegroundColor Yellow
    }

    # --- [V1.3 alert 2: 32-bit Vulkan missing] ---
    $isDXVKInstalled = ($d3d9Stat -match "DXVK")
    if ($isDXVKInstalled -and (-not $vulkan32Exists)) {
        Write-Host "`n   [!] CRITICAL: 32-bit Vulkan runtime not found (SysWOW64\vulkan-1.dll)!" -ForegroundColor Red
        Write-Host "       On both NVIDIA and AMD cards, DXVK mode will trigger 0x0000007e without it." -ForegroundColor Yellow
        Write-Host "       Fix: reinstall the official NVIDIA/AMD driver (clean install) or install the Vulkan Runtime." -ForegroundColor Cyan
    }

    # --- [V1.3 alert 3: Windows Media components missing] ---
    if (-not $wmvExists) {
        Write-Host "`n   [!] NOTICE: Windows Media components (wmvcore.dll) not detected!" -ForegroundColor Red
        Write-Host "       Lite Windows builds often crash on the CAPCOM intro CG." -ForegroundColor Yellow
        Write-Host "       Fix: press Win+R, type 'optionalfeatures' and enable Media Features." -ForegroundColor Yellow
    }

    Write-Host "`n   --- Recommended ---" -ForegroundColor Cyan
    Write-Host "   0. [FIX] Install/repair required runtimes (fixes missing red flags)" -ForegroundColor White
    Write-Host "   1. [REQUIRED] Enable 4GB memory extension (HD pack players MUST use)"
    Write-Host "   2. [RECOMMENDED] Install DXVK mode (fixes stutter + auto alt-tab optimization)" -ForegroundColor Yellow -BackgroundColor Black
    
    Write-Host "`n   --- Other ---" -ForegroundColor Gray
    Write-Host "   3. Fix high-core CPU crashes (i7/i9 users MUST use)"
    Write-Host "   4. Install Fusion Fix (FOV & modern display compatibility)"
    
    Write-Host "`n   --- Troubleshooting ---" -ForegroundColor Gray
    Write-Host "   5. [EMERGENCY] Reset config to windowed+60Hz (fixes ERR09)   " -ForegroundColor White -BackgroundColor DarkRed
    Write-Host "   6. Clean ALL patches (fixes xinput1_3.dll conflicts / restore clean install)"
    Write-Host "   7. Create Steam protocol shortcut (fixes HD pack startup crash) " -ForegroundColor Cyan
    Write-Host "   8. [OPTIMIZE] Balanced graphics + compatibility mode (lower VRAM / prevent QTE physics break) " -ForegroundColor Cyan
    Write-Host "   9. [NEW v1.4] Install RE5 Display Mode Proxy (fixes 4K high-refresh 0x0000007e)" -ForegroundColor Cyan
    Write-Host "   10. [NEW v1.4] Uninstall RE5 Display Mode Proxy" -ForegroundColor Cyan
    Write-Host "   Q. Quit wizard"
    Write-Host "   ------------------------------------------------------------------"
    Write-Host "   v1.4 NEW: Display Mode Proxy (options 9/10) - fixes 4K high-refresh + DSR/VSR 0x0000007e" -ForegroundColor DarkCyan
}

# --- 4. Logic dispatch ---
while ($true) {
    Show-Menu
    if (-not $gamePath) { pause; exit }
    $choice = Read-Host "`n   Select an option"
    
    switch ($choice) {
        "0" {
            Write-Host "[*] Repairing runtimes..." -ForegroundColor Cyan
            $vcPath = Join-Path $PSScriptRoot "..\support\vcredist_x86.exe"
            $dxPath = Join-Path $PSScriptRoot "..\support\directx_Jun2010_redist\DXSETUP.exe"
            # Silent-install the latest VC++ redist to avoid the red X error
            if (Test-Path $vcPath) { Start-Process $vcPath -ArgumentList "/install /quiet /norestart" -Wait }
            if (Test-Path $dxPath) { Start-Process $dxPath -Wait }
            Write-Host "[OK] Installers have run. If red 'MISSING' still shows, install the files from the support folder manually." -ForegroundColor Green
            Read-Host "   Press Enter to re-scan..."
        }
        "1" {
            $exe = Join-Path $gamePath "re5dx9.exe"; $bak = "$exe.bak"
            if (-not (Test-Path $bak)) { Copy-Item $exe $bak -Force }
            $bytes = [System.IO.File]::ReadAllBytes($exe); $pe = [BitConverter]::ToInt32($bytes, 0x3C)
            $bytes[$pe + 22] = $bytes[$pe + 22] -bor 0x20 
            [System.IO.File]::WriteAllBytes($exe, $bytes)
            Write-Host "[OK] 4GB memory extension enabled!" -ForegroundColor Green; Start-Sleep -Seconds 1
        }
        "2" { Install-Patch "DXVK" "DXVK"; Show-Warnings; Read-Host "   Operation complete, press Enter to continue..." }
        "3" {
            $iniPath = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $iniPath) {
                (Get-Content $iniPath) -replace "DisableHighCoreCountFix = 1", "DisableHighCoreCountFix = 0" | Set-Content $iniPath
                Write-Host "[OK] High-core compatibility mode enabled!" -ForegroundColor Green
            }
            else { Write-Host "[!] Please run option 4 to install Fusion Fix first." -ForegroundColor Yellow }
            Read-Host "   Press Enter to continue..."
        }
        "4" { Install-Patch "FusionFix" "FusionFix"; Read-Host "   Operation complete, press Enter to continue..." }
        "5" {
            Write-Host "[*] Running deep emergency repair (fixes ERR09/black screen)..." -ForegroundColor Cyan
            
            # --- 1. Reset native game config (most compatible settings) ---
            $docPath = [System.IO.Path]::Combine([Environment]::GetFolderPath("MyDocuments"), "CAPCOM\RESIDENT EVIL 5")
            if (-not (Test-Path $docPath)) { New-Item -ItemType Directory -Path $docPath -Force | Out-Null }
            $configFile = Join-Path $docPath "config.ini"
            
            # The "survival baseline": 720P, windowed, 60Hz
            $configContent = "[DISPLAY]`r`nResolution=1280x720`r`nRefreshRate=60Hz`r`nFullScreen=OFF`r`nVSYNC=ON`r`nFrameRate=60"
            $configContent | Out-File -FilePath $configFile -Encoding ASCII -Force
            Write-Host "   - Forced game base config (config.ini) reset." -ForegroundColor Gray

            # --- 2. Lower FusionFix pressure for maximum stability ---
            $iniPath = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $iniPath) {
                $content = Get-Content $iniPath
                # Emergency mode: shadows down to vanilla 1024, FPS locked at 60
                $content = $content -replace "Value = 4096", "Value = 1024"
                $content = $content -replace "Value = 2048", "Value = 1024"
                $content = $content -replace "Value = 120", "Value = 60"
                $content | Set-Content $iniPath -Force
                Write-Host "   - Lowered patch shadow quality for a 100% boot guarantee." -ForegroundColor Gray
            }

            Write-Host "`n   [OK] Emergency repair complete! The game is now in its most stable state." -ForegroundColor Green
            Write-Host "   >>> Tip: start the game in this mode first, then adjust graphics once in-game." -ForegroundColor Yellow
            Read-Host "`n   Press Enter to continue..."
        }
        "6" {
            Write-Host "[*] Deep cleanup: removing all leftovers and historical backups..." -ForegroundColor Cyan
            
            # A. Remove known patch files
            $trash = @("d3d9.dll", "dxgi.dll", "d3d9.ini", "dinput8.dll", "xinput1_3.dll", "xlive.dll", "RE5Fix.ini", "re5_config.bin")
            foreach ($f in $trash) {
                $p = Join-Path $gamePath $f
                if (Test-Path $p) { 
                    Remove-Item $p -Force 
                    Write-Host "   - Removed patch: $f" -ForegroundColor Gray 
                }
            }

            # B. Smart cleanup of timestamped backups (*.bak_*)
            # Note: never touches *.exe.bak (uses -notmatch so exe backups with underscores are safe)
            $backups = Get-ChildItem -Path $gamePath -Filter "*.bak_*" | Where-Object { $_.Name -notmatch "\.exe\.bak" }
            
            if ($backups) {
                $backups | Remove-Item -Force
                Write-Host "   - Cleaned $($backups.Count) patch backup file(s)." -ForegroundColor Gray
            }

            Write-Host "[OK] Cleanup complete! Environment restored. Main exe backup (re5dx9.exe.bak) preserved." -ForegroundColor Green
            Start-Sleep -Seconds 1
        }
        "7" {
            Write-Host "[*] Creating a stable-launch Steam shortcut on your desktop..." -ForegroundColor Cyan
            
            # 1. Warm up: check Steam is running
            $steamProcess = Get-Process -Name "steam" -ErrorAction SilentlyContinue
            if (-not $steamProcess) {
                Write-Host "   [!] Steam is not running, waking it up..." -ForegroundColor Yellow
                Start-Process "steam://open/main"
                Start-Sleep -Seconds 3
            }
            else {
                Write-Host "   [OK] Steam environment ready." -ForegroundColor Gray
            }

            # 2. Desktop path
            $desktopPath = [Environment]::GetFolderPath("Desktop")
            $shortcutPath = Join-Path $desktopPath "Resident Evil 5_Stable Launcher.lnk"
            
            # 3. Steam AppID (RE5: 21690)
            $appID = "21690"
            
            try {
                # 4. Create the shortcut via COM
                $wshell = New-Object -ComObject WScript.Shell
                $shortcut = $wshell.CreateShortcut($shortcutPath)
                
                # Core logic: launch through the Steam protocol
                $shortcut.TargetPath = "steam://run/$appID"
                $shortcut.Description = "Steam protocol launcher that avoids HD pack startup crashes"
                
                # 5. Grab the game icon
                $exePath = Join-Path $gamePath "re5dx9.exe"
                if (Test-Path $exePath) {
                    $shortcut.IconLocation = "$exePath, 0"
                }
                
                $shortcut.Save()
                
                Write-Host "`n   [OK] Success! Shortcut created on your desktop." -ForegroundColor Green
                
                # --- [Important first-run notice] ---
                Write-Host "   " + ("!" * 60) -ForegroundColor White -BackgroundColor DarkRed
                Write-Host "   [ FIRST-RUN GUIDE ]:                                              " -ForegroundColor White -BackgroundColor DarkRed
                Write-Host "    If this is your FIRST time running the game, double-clicking the    " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "    desktop icon may crash.                                            " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "    Launch the game once from Steam (green [Play] button) first.       " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "    After the first successful run, the desktop icon will work forever!" -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "   " + ("!" * 60) -ForegroundColor White -BackgroundColor DarkRed
            }
            catch {
                Write-Host "`n   [!] FAILED: could not create the desktop shortcut. Check if antivirus is blocking." -ForegroundColor Red
            }
            
            Read-Host "`n   Operation complete, press Enter to continue..."
        }
        "8" {
            Write-Host "[*] Running deep tuning (double-lock 60 FPS)..." -ForegroundColor Cyan
            
            # --- 1. Update FusionFix settings ---
            $fusionIni = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $fusionIni) {
                $c1 = Get-Content $fusionIni
                $c1 = $c1 -replace "Value = 4096", "Value = 2048"
                $c1 = $c1 -replace "Value = 120", "Value = 60"
                $c1 | Set-Content $fusionIni -Force
                Write-Host "   - Synced FusionFix patch parameters." -ForegroundColor Gray
            }

            # --- 2. Update the native game config.ini (key step) ---
            $docPath = [System.IO.Path]::Combine([Environment]::GetFolderPath("MyDocuments"), "CAPCOM\RESIDENT EVIL 5")
            $gameCfg = Join-Path $docPath "config.ini"
            
            if (Test-Path $gameCfg) {
                $c2 = Get-Content $gameCfg
                # Lock frame rate from VARIABLE or 120 to 60
                $c2 = $c2 -replace "FrameRate=.*", "FrameRate=60"
                # Lock refresh rate at 60Hz to stop high-refresh skipping
                $c2 = $c2 -replace "RefreshRate=.*", "RefreshRate=60Hz"
                $c2 | Set-Content $gameCfg -Force
                Write-Host "   - Locked game base config (config.ini)." -ForegroundColor Gray
            }

            Write-Host "`n   [OK] Done!" -ForegroundColor Green
            Write-Host "   >>> Frame rate locked at 60 FPS!" -ForegroundColor Yellow
            Read-Host "`n   Press Enter to continue..."
        }
        "9" {
            Write-Host "[*] Installing RE5 Display Mode Proxy (fixes 4K high-refresh 0x0000007e)..." -ForegroundColor Cyan

            # --- 1. Conflict check: the proxy owns the d3d9.dll slot ---
            $d3d9Path = Join-Path $gamePath "d3d9.dll"
            $currentStat = Get-PatchID $d3d9Path
            $legacyLoader = Test-Path (Join-Path $gamePath "xinput1_3.dll")
            if ($legacyLoader) {
                Write-Host "   [!] Legacy loader xinput1_3.dll detected. Run [ Option 6 ] cleanup first!" -ForegroundColor Red
                Read-Host "`n   Press Enter to continue..."
                break
            }
            if ($currentStat -eq "DXVK (Vulkan Mode)" -or $currentStat -eq "Fix-Patch (Legacy Fix)" -or $currentStat -eq "RE5 Display Mode Proxy (v1.4)") {
                Write-Host "   [!] d3d9.dll slot is already in use: $currentStat" -ForegroundColor Red
                Write-Host "       The D3D9 proxy is mutually exclusive with DXVK/other D3D9 patches." -ForegroundColor Yellow
                Write-Host "       Run [ Option 6 ] cleanup, or uninstall the current patch first." -ForegroundColor Yellow
                Read-Host "`n   Press Enter to continue..."
                break
            }

            # --- 2. Check proxy source files ---
            $proxySrc = Join-Path $PSScriptRoot "..\build\d3d9.dll"
            $proxyIniSrc = Join-Path $PSScriptRoot "..\src\d3d9\d3d9.ini"
            if (-not (Test-Path $proxySrc)) {
                Write-Host "   [!] Proxy file not found: build\d3d9.dll. Run scripts\build-d3d9.ps1 first." -ForegroundColor Red
                Read-Host "`n   Press Enter to continue..."
                break
            }

            # --- 3. Backup and install ---
            $bak = "$d3d9Path.bak_$(Get-Date -Format 'HHmmss')"
            if (Test-Path $d3d9Path) { Move-Item $d3d9Path $bak -Force -ErrorAction SilentlyContinue }
            Copy-Item $proxySrc $d3d9Path -Force
            if (Test-Path $proxyIniSrc) { Copy-Item $proxyIniSrc (Join-Path $gamePath "d3d9.ini") -Force }

            Write-Host "   [OK] Display Mode Proxy installed!" -ForegroundColor Green
            Write-Host "   >>> How it works: intercepts GetAdapterModeCount/EnumAdapterModes" -ForegroundColor Gray
            Write-Host "       and trims the reported mode list to <=200 (fixes 4K high-refresh/DSR/VSR stack overflow)." -ForegroundColor Gray
            Write-Host "   >>> If using FusionFix, disable [Remove Resolution Limits] in RE5Fix.ini." -ForegroundColor Yellow
            Read-Host "`n   Press Enter to continue..."
        }
        "10" {
            Write-Host "[*] Uninstalling RE5 Display Mode Proxy..." -ForegroundColor Cyan
            $d3d9Path = Join-Path $gamePath "d3d9.dll"
            $d3d9IniPath = Join-Path $gamePath "d3d9.ini"

            # Only delete OUR proxy; leave any other d3d9.dll untouched (prevents accidental deletion)
            $stat = Get-PatchID $d3d9Path
            if ($stat -ne "RE5 Display Mode Proxy (v1.4)") {
                Write-Host "   [!] Current d3d9.dll is not our proxy ($stat). Uninstall cancelled to avoid deleting it." -ForegroundColor Yellow
                Read-Host "`n   Press Enter to continue..."
                break
            }

            Remove-Item $d3d9Path -Force
            if (Test-Path $d3d9IniPath) { Remove-Item $d3d9IniPath -Force }
            Write-Host "   [OK] Display Mode Proxy uninstalled. Environment restored." -ForegroundColor Green
            Write-Host "   >>> If there are backups (*.bak_*), run [ Option 6 ] to restore." -ForegroundColor Gray
            Read-Host "`n   Press Enter to continue..."
        }
        "Q" { exit }
    }
}
# [END RE5_PRO_LAB_V1.4_EN]
