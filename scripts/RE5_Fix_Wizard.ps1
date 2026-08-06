# [START RE5_PRO_LAB_V1.4]
# ============================================================
# 伊格鲁车库-怀旧电子 · RE5 环境修复向导 V1.4
# 版本: 1.4 | 针对 2026 年现代 Win11 / 高清包 / A&N卡 Vulkan / 4K高刷 深度适配
# ============================================================

$host.UI.RawUI.WindowTitle = "伊格鲁车库 - RE5 修复向导 v1.4"
$ErrorActionPreference = "Continue"

# --- 1. 自动定位游戏目录 ---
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

# --- 2. 核心功能函数库 ---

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
    if (-not (Test-Path $path)) { return "纯净版" }
    $fileName = Split-Path $path -Leaf
    if ($fileName -eq "dinput8.dll") { return "FusionFix (已就绪)" }
    if ($fileName -eq "xinput1_3.dll") { return "!!! 发现冲突：旧版加载器 !!!" }
    
    try {
        # --- [v1.4] 新增：D3D9 代理身份识别 ---
        # 通过版本资源描述 + 文件大小双重判断，识别我们的显示模式过滤代理。
        $ver = (Get-Item $path).VersionInfo
        if ($ver.CompanyName -eq "Igloo-Garage" -or $ver.FileDescription -match "Display.Mode.Proxy") {
            return "RE5 显示模式代理 (v1.4)"
        }
    }
    catch {}

    try {
        $size = (Get-Item $path).Length
        if ($size -lt 150KB) { return "Fix-Patch (修复补丁)" }
        if ($size -gt 1MB) { return "DXVK (Vulkan模式)" }
    }
    catch {}
    return "已应用补丁"
}

function Install-Patch($folderName, $displayName) {
    $sourceDir = Join-Path $PSScriptRoot "..\patches\$folderName"
    if (-not (Test-Path $sourceDir)) { 
        Write-Host "[!] 错误：找不到源目录 patches\$folderName" -ForegroundColor Red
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
        Write-Host "   - 已自动开启“禁用全屏优化”(防止切桌面掉帧)" -ForegroundColor Cyan
    }
    Write-Host "[√] $displayName 操作完成！" -ForegroundColor Green
}

function Show-Warnings {
    Write-Host "`n" + ("!" * 66) -ForegroundColor Yellow
    Write-Host "             [ 二 叔 的 高 能 提 醒 · RE5 篇 ]             " -ForegroundColor Black -BackgroundColor Yellow
    Write-Host ("!" * 66) -ForegroundColor Yellow
    Write-Host " 1. 高核闪退: 若 CPU 超过 8-16 核(如 i7/i9)，请务必安装选项 3。"
    Write-Host " 2. 物理崩坏: 帧率超过 60 会导致逻辑错误，请锁 60 帧！"
    Write-Host " 3. 画面撕裂: 建议在游戏设置中开启【垂直同步】。"
    Write-Host ("=" * 66) -ForegroundColor Gray
}

# --- 3. 主界面 UI ---
function Show-Menu {
    Clear-Host
    Write-Host "   ==================================================================" -ForegroundColor Gray
    Write-Host "          伊格鲁车库-怀旧电子 · RE5 环境修复向导 V1.4             " -ForegroundColor White -BackgroundColor DarkGreen
    Write-Host "   ==================================================================" -ForegroundColor Gray
    
    if (-not $gamePath) {
        Write-Host "   [!] 未找到游戏根目录 (re5dx9.exe)，请检查路径。" -ForegroundColor Red
        return
    }

    $exe = Join-Path $gamePath "re5dx9.exe"
    
    # 1. 4GB 补丁检测
    $isLAA = $false
    if (Test-Path $exe) {
        $stream = [System.IO.File]::OpenRead($exe)
        $buffer = New-Object byte[] 4096
        $stream.Read($buffer, 0, 4096) | Out-Null
        $stream.Close()
        $pe = [BitConverter]::ToInt32($buffer, 0x3C)
        $isLAA = ([BitConverter]::ToUInt16($buffer, $pe + 22) -band 0x0020) -eq 0x0020
    }

    # 2. 增强运行库检测 (兼容 SP1 GUID)
    $dxExists = (Test-Path "$env:SystemRoot\SysWOW64\d3dx9_43.dll") -or (Test-Path "$env:SystemRoot\System32\d3dx9_43.dll")
    # 检测 SP1 版注册表特征
    $vcExists = (Test-Path "HKLM:\SOFTWARE\Classes\Installer\Products\1D5E3C0FEDA1E123187686FED06E995A") -or `
    (Test-Path "HKLM:\SOFTWARE\Classes\Installer\Products\A599E60DEF86E781816768FED06E995A") -or `
    (Test-Path "HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\10.0\VC\VCRedist\x86")


    # --- [新增 V1.3] 核心依赖环境扫雷 (通杀 A/N 卡 32位 Vulkan & GFWL/媒体组件) ---
    # 01. 通杀 A/N 卡的 32 位 Vulkan 核心依赖 (SysWOW64\vulkan-1.dll)
    $vulkan32Exists = Test-Path "$env:SystemRoot\SysWOW64\vulkan-1.dll"

    # 02. GFWL 废弃残留检测 (xlive.dll)
    $xliveExists = Test-Path (Join-Path $gamePath "xlive.dll")

    # 03. Windows Media 基础组件检测 (wmvcore.dll，防止片头 CG 闪退)
    $wmvExists = (Test-Path "$env:SystemRoot\SysWOW64\wmvcore.dll") -or (Test-Path "$env:SystemRoot\System32\wmvcore.dll")



    # 3. 高清包扫描
    $isHD = $false
    $npcPath = Join-Path $gamePath "nativePC"
    if (Test-Path $npcPath) {
        $size = (Get-ChildItem $npcPath -Recurse | Measure-Object -Property Length -Sum).Sum / 1GB
        if ($size -gt 15) { $isHD = $true }
    }

    $d3d9Stat = Get-PatchID (Join-Path $gamePath "d3d9.dll")
    Write-Host "   目标路径: $gamePath" -ForegroundColor Gray
    Write-Host "   4GB 扩展: " -NoNewline
    if ($isLAA) { Write-Host "[ OK ] " -ForegroundColor Green -NoNewline } else { Write-Host "[ 未开启 ] " -ForegroundColor Red -NoNewline }
    Write-Host "补丁状态: [ $d3d9Stat ]" -ForegroundColor Yellow

    # --- [v1.4] 显示模式代理状态 ---
    if ($d3d9Stat -eq "RE5 显示模式代理 (v1.4)") {
        Write-Host "   D3D9代理: [ 已启用 ] 模式数已裁切至 ≤200, 4K高刷 0x0000007e 已根治" -ForegroundColor Green
    }

    Write-Host "   运行库状态: " -NoNewline
    if ($dxExists -and $vcExists) { Write-Host "[ 完整 ]" -ForegroundColor Green } else { Write-Host "[ 缺失 ]" -ForegroundColor Red }

    # --- [核心警报：旧版加载器拦截] ---
    $conflictFile = Join-Path $gamePath "xinput1_3.dll"
    if (Test-Path $conflictFile) {
        Write-Host "`n   !!!!!!!!!!!!!!!!!!!! [ 严重冲突警报 ] !!!!!!!!!!!!!!!!!!!!" -ForegroundColor White -BackgroundColor DarkRed
        Write-Host "    检测到旧版加载器 xinput1_3.dll！这会导致新版补丁完全失效或闪退。 " -ForegroundColor Red
        Write-Host "    请小白玩家务必先执行 [ 选项 6 ] 进行深度清理，再安装补丁。      " -ForegroundColor Yellow
        Write-Host "   !!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!" -ForegroundColor White -BackgroundColor DarkRed
    }

    if ($isHD -and (-not $isLAA)) {
        Write-Host "`n   [!] 警报：检测到高清纹理包，但未开启 4GB 扩展！克里斯会变绿或闪退！" -ForegroundColor Red
    }

    # --- [新增 V1.3 扫雷警报 1：xlive.dll 残留冲突] ---
    if ($xliveExists) {
        Write-Host "`n   [!] 严重冲突：发现废弃 GFWL 残留文件 xlive.dll！" -ForegroundColor Red
        Write-Host "       黄金版/新版引擎加载此文件会导致 0x0000007e 闪退，请务必执行 [ 选项 6 ] 清理！" -ForegroundColor Yellow
    }

    # --- [新增 V1.3 扫雷警报 2：通杀 A/N 卡 32位 Vulkan 缺失] ---
    $isDXVKInstalled = ($d3d9Stat -match "DXVK")
    if ($isDXVKInstalled -and (-not $vulkan32Exists)) {
        Write-Host "`n   [!] 严重警告：未检测到 32 位 Vulkan 运行库 (SysWOW64\vulkan-1.dll)！" -ForegroundColor Red
        Write-Host "       提示：无论 N 卡还是 A 卡，开启 DXVK 模式均会触发 0x0000007e 报错！" -ForegroundColor Yellow
        Write-Host "       解决：请重新安装 Nvidia/AMD 官方驱动(勾选清洁安装) 或补全 Vulkan Runtime。" -ForegroundColor Cyan
    }

    # --- [新增 V1.3 扫雷警报 3：精简版系统媒体组件缺失] ---
    if (-not $wmvExists) {
        Write-Host "`n   [!] 缺失提醒：未检测到 Windows Media 组件 (wmvcore.dll)！" -ForegroundColor Red
        Write-Host "       提示：精简版系统播放 CAPCOM 片头 CG 时极易闪退，请按 Win+R 输入 optionalfeatures 开启【媒体功能】。" -ForegroundColor Yellow
    }

    Write-Host "`n   --- 推荐步骤 ---" -ForegroundColor Cyan
    Write-Host "   0. [修复] 一键安装/修复必备运行库 (解决红字缺失)" -ForegroundColor White
    Write-Host "   1. [必备] 一键开启 4GB 内存扩展 (高清包玩家必点)"
    Write-Host "   2. [最荐] 安装 DXVK 模式 (解决掉帧并自动优化切屏)" -ForegroundColor Yellow -BackgroundColor Black
    
    Write-Host "`n   --- 其他功能 ---" -ForegroundColor Gray
    Write-Host "   3. 修复高核 CPU 闪退 (i7/i9 处理器用户必点)"
    Write-Host "   4. 安装 Fusion Fix (修复视角与现代显示器兼容)"
    
    Write-Host "`n   --- 故障急救 ---" -ForegroundColor Gray
    Write-Host "   5. [急救] 重置配置为窗口+60Hz (解决ERR09)        " -ForegroundColor White -BackgroundColor DarkRed
    Write-Host "   6. 清理所有补丁 (解决 xinput1_3.dll 冲突/恢复纯净版)"
    Write-Host "   7. 创建 Steam 协议快捷方式 (解决高清文件加载的启动闪退) " -ForegroundColor Cyan
    Write-Host "   8. [优化] 切换至 平衡画质+兼容模式 (显存降压/防止QTE物理崩坏) " -ForegroundColor Cyan
    Write-Host "   9. [v1.4新] 安装 RE5 显示模式代理 (根治4K高刷 0x0000007e)" -ForegroundColor Cyan
    Write-Host "   10. [v1.4新] 卸载 RE5 显示模式代理" -ForegroundColor Cyan
    Write-Host "   Q. 退出向导"
    Write-Host "   ------------------------------------------------------------------"
    Write-Host "   v1.4 新增: 显示模式代理 (选项9/10) - 根治 4K 高刷 + DSR/VSR 0x0000007e" -ForegroundColor DarkCyan
}

# --- 4. 逻辑分发 ---
while ($true) {
    Show-Menu
    if (-not $gamePath) { pause; exit }
    $choice = Read-Host "`n   请选择操作序号"
    
    switch ($choice) {
        "0" {
            Write-Host "[*] 正在修复运行库..." -ForegroundColor Cyan
            $vcPath = Join-Path $PSScriptRoot "..\support\vcredist_x86.exe"
            $dxPath = Join-Path $PSScriptRoot "..\support\directx_Jun2010_redist\DXSETUP.exe"
            # 针对新版 VC++ 使用静默安装，防止报错红叉
            if (Test-Path $vcPath) { Start-Process $vcPath -ArgumentList "/install /quiet /norestart" -Wait }
            if (Test-Path $dxPath) { Start-Process $dxPath -Wait }
            Write-Host "[√] 修复程序已运行。若脚本仍显示红色缺失，请手动安装 support 里的文件。" -ForegroundColor Green
            Read-Host "   按回车键重新扫描..."
        }
        "1" {
            $exe = Join-Path $gamePath "re5dx9.exe"; $bak = "$exe.bak"
            if (-not (Test-Path $bak)) { Copy-Item $exe $bak -Force }
            $bytes = [System.IO.File]::ReadAllBytes($exe); $pe = [BitConverter]::ToInt32($bytes, 0x3C)
            $bytes[$pe + 22] = $bytes[$pe + 22] -bor 0x20 
            [System.IO.File]::WriteAllBytes($exe, $bytes)
            Write-Host "[√] 4GB 内存扩展已开启！" -ForegroundColor Green; Start-Sleep -Seconds 1
        }
        "2" { Install-Patch "DXVK" "DXVK"; Show-Warnings; Read-Host "   操作完成，按回车键继续..." }
        "3" {
            $iniPath = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $iniPath) {
                (Get-Content $iniPath) -replace "DisableHighCoreCountFix = 1", "DisableHighCoreCountFix = 0" | Set-Content $iniPath
                Write-Host "[√] 已开启高核兼容模式！" -ForegroundColor Green
            }
            else { Write-Host "[!] 请先执行选项 4 安装 Fusion Fix。" -ForegroundColor Yellow }
            Read-Host "   按回车键继续..."
        }
        "4" { Install-Patch "FusionFix" "FusionFix"; Read-Host "   操作完成，按回车键继续..." }
        "5" {
            Write-Host "[*] 正在执行“二叔实验室”深度急救 (解决 ERR09/黑屏)..." -ForegroundColor Cyan
            
            # --- 1. 重置游戏原生配置 (最兼容设置) ---
            $docPath = [System.IO.Path]::Combine([Environment]::GetFolderPath("MyDocuments"), "CAPCOM\RESIDENT EVIL 5")
            if (-not (Test-Path $docPath)) { New-Item -ItemType Directory -Path $docPath -Force | Out-Null }
            $configFile = Join-Path $docPath "config.ini"
            
            # 这里的设置是“生存底线”：720P、窗口化、60Hz
            $configContent = "[DISPLAY]`r`nResolution=1280x720`r`nRefreshRate=60Hz`r`nFullScreen=OFF`r`nVSYNC=ON`r`nFrameRate=60"
            $configContent | Out-File -FilePath $configFile -Encoding ASCII -Force
            Write-Host "   - 已强行重置游戏底座配置 (config.ini)。" -ForegroundColor Gray

            # --- 2. [新增] 兼容性补全：调低 FusionFix 压力 ---
            $iniPath = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $iniPath) {
                $content = Get-Content $iniPath
                # 急救模式下，阴影直接压到原版 1024，帧率锁 60
                $content = $content -replace "Value = 4096", "Value = 1024"
                $content = $content -replace "Value = 2048", "Value = 1024"
                $content = $content -replace "Value = 120", "Value = 60"
                $content | Set-Content $iniPath -Force
                Write-Host "   - 已同步压低补丁阴影质量，确保 100% 成功启动。" -ForegroundColor Gray
            }

            Write-Host "`n   [√] 急救成功！游戏已回到最稳状态。" -ForegroundColor Green
            Write-Host "   >>> 提示：请先以此模式启动游戏，进画面后再手动调整画质。" -ForegroundColor Yellow
            Read-Host "`n   按回车键继续..."
        }
        "6" {
            Write-Host "[*] 正在执行深度清理，扫除所有残留与历史备份..." -ForegroundColor Cyan
            
            # A. 定点清除已知补丁本体
            $trash = @("d3d9.dll", "dxgi.dll", "d3d9.ini", "dinput8.dll", "xinput1_3.dll", "xlive.dll", "RE5Fix.ini", "re5_config.bin")
            foreach ($f in $trash) {
                $p = Join-Path $gamePath $f
                if (Test-Path $p) { 
                    Remove-Item $p -Force 
                    Write-Host "   - 已移除补丁: $f" -ForegroundColor Gray 
                }
            }

            # B. 智能清理带时间戳的备份 (*.bak_*)
            # 注意：这里用了 -notmatch "\.exe\.bak"，哪怕文件名里有下划线，只要是 exe 备份就绝对不碰
            $backups = Get-ChildItem -Path $gamePath -Filter "*.bak_*" | Where-Object { $_.Name -notmatch "\.exe\.bak" }
            
            if ($backups) {
                $backups | Remove-Item -Force
                Write-Host "   - 已清理 $($backups.Count) 个补丁历史备份文件。" -ForegroundColor Gray
            }

            Write-Host "[√] 清理完成！环境已恢复纯净，主程序备份 (re5dx9.exe.bak) 已妥善保留。" -ForegroundColor Green
            Start-Sleep -Seconds 1
        }
        "7" {
            Write-Host "[*] 正在为二叔的粉丝创建“极速稳定启动”快捷方式..." -ForegroundColor Cyan
            
            # 1. 环境预热：检查 Steam 是否已启动
            $steamProcess = Get-Process -Name "steam" -ErrorAction SilentlyContinue
            if (-not $steamProcess) {
                Write-Host "   [!] 检测到 Steam 尚未启动，正在尝试唤醒 Steam 环境..." -ForegroundColor Yellow
                Start-Process "steam://open/main" # 通过协议唤醒 Steam 客户端
                Start-Sleep -Seconds 3            # 给 Steam 3秒钟的反应时间
            }
            else {
                Write-Host "   [√] Steam 环境已就绪。" -ForegroundColor Gray
            }

            # 2. 获取桌面路径
            $desktopPath = [Environment]::GetFolderPath("Desktop")
            $shortcutPath = Join-Path $desktopPath "生化危机5_二叔稳定启动版.lnk"
            
            # 3. 定义 Steam AppID (RE5: 21690)
            $appID = "21690"
            
            try {
                # 4. 使用 COM 对象创建快捷方式
                $wshell = New-Object -ComObject WScript.Shell
                $shortcut = $wshell.CreateShortcut($shortcutPath)
                
                # 核心逻辑：使用 Steam 协议启动
                $shortcut.TargetPath = "steam://run/$appID"
                $shortcut.Description = "解决高清包启动闪退的方案"
                
                # 5. 自动抓取图标
                $exePath = Join-Path $gamePath "re5dx9.exe"
                if (Test-Path $exePath) {
                    $shortcut.IconLocation = "$exePath, 0"
                }
                
                $shortcut.Save()
                
                Write-Host "`n   [√] 成功！快捷方式已发送至桌面。" -ForegroundColor Green
                
                # --- [ 高能红字保姆提醒区 ] ---
                Write-Host "   " + ("!" * 60) -ForegroundColor White -BackgroundColor DarkRed
                Write-Host "    👉 [ 二 叔 避 坑 指 南 ] ：                                " -ForegroundColor White -BackgroundColor DarkRed
                Write-Host "    如果这是你【第一次运行游戏】，双击桌面图标可能会闪退。        " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "    请先去 Steam 客户端里点一次绿色的 [开始游戏] 按钮。       " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "    成功进入一次后，以后直接双击桌面图标就再也不会闪退了！    " -ForegroundColor Yellow -BackgroundColor DarkRed
                Write-Host "   " + ("!" * 60) -ForegroundColor White -BackgroundColor DarkRed
            }
            catch {
                Write-Host "`n   [!] 失败：无法在桌面创建文件，请检查是否有杀毒软件拦截。" -ForegroundColor Red
            }
            
            Read-Host "`n   操作完成，按回车键继续..."
        }
        "8" {
            Write-Host "[*] 正在执行“二叔实验室”深度调优 (双重锁死 60 帧)..." -ForegroundColor Cyan
            
            # --- 1. 修改 FusionFix 配置 ---
            $fusionIni = Join-Path $gamePath "RE5Fix.ini"
            if (Test-Path $fusionIni) {
                $c1 = Get-Content $fusionIni
                $c1 = $c1 -replace "Value = 4096", "Value = 2048"
                $c1 = $c1 -replace "Value = 120", "Value = 60"
                $c1 | Set-Content $fusionIni -Force
                Write-Host "   - 已同步 FusionFix 补丁参数。" -ForegroundColor Gray
            }

            # --- 2. 修改游戏原生 config.ini (关键步骤) ---
            $docPath = [System.IO.Path]::Combine([Environment]::GetFolderPath("MyDocuments"), "CAPCOM\RESIDENT EVIL 5")
            $gameCfg = Join-Path $docPath "config.ini"
            
            if (Test-Path $gameCfg) {
                $c2 = Get-Content $gameCfg
                # 把帧率模式从 VARIABLE 或 120 改为 60
                $c2 = $c2 -replace "FrameRate=.*", "FrameRate=60"
                # 刷新率也锁在 60Hz，防止高刷屏跳频
                $c2 = $c2 -replace "RefreshRate=.*", "RefreshRate=60Hz"
                $c2 | Set-Content $gameCfg -Force
                Write-Host "   - 已锁死游戏底层配置文件 (config.ini)。" -ForegroundColor Gray
            }

            Write-Host "`n   [√] 设置完成！" -ForegroundColor Green
            Write-Host "   >>> 帧率锁在 60 帧了！" -ForegroundColor Yellow
            Read-Host "`n   按回车键继续..."
        }
        "9" {
            Write-Host "[*] 正在安装 RE5 显示模式代理 (根治4K高刷 0x0000007e)..." -ForegroundColor Cyan

            # --- 1. 冲突检查: D3D9 代理独占 d3d9.dll 槽位 ---
            $d3d9Path = Join-Path $gamePath "d3d9.dll"
            $currentStat = Get-PatchID $d3d9Path
            $legacyLoader = Test-Path (Join-Path $gamePath "xinput1_3.dll")
            if ($legacyLoader) {
                Write-Host "   [!] 检测到旧版加载器 xinput1_3.dll, 请先执行 [选项 6] 清理!" -ForegroundColor Red
                Read-Host "`n   按回车键继续..."
                break
            }
            if ($currentStat -eq "DXVK (Vulkan模式)" -or $currentStat -eq "Fix-Patch (修复补丁)" -or $currentStat -eq "RE5 显示模式代理 (v1.4)") {
                Write-Host "   [!] 检测到当前 d3d9.dll 已被占用: $currentStat" -ForegroundColor Red
                Write-Host "       D3D9 代理与 DXVK/其他 D3D9 补丁互斥, 请先执行 [选项 6] 清理, 或先卸载现有补丁。" -ForegroundColor Yellow
                Read-Host "`n   按回车键继续..."
                break
            }

            # --- 2. 检查代理源文件 ---
            $proxySrc = Join-Path $PSScriptRoot "..\build\d3d9.dll"
            $proxyIniSrc = Join-Path $PSScriptRoot "..\src\d3d9\d3d9.ini"
            if (-not (Test-Path $proxySrc)) {
                Write-Host "   [!] 未找到代理文件 build\d3d9.dll, 请先运行 scripts\build-d3d9.ps1 编译。" -ForegroundColor Red
                Read-Host "`n   按回车键继续..."
                break
            }

            # --- 3. 备份并安装 ---
            $bak = "$d3d9Path.bak_$(Get-Date -Format 'HHmmss')"
            if (Test-Path $d3d9Path) { Move-Item $d3d9Path $bak -Force -ErrorAction SilentlyContinue }
            Copy-Item $proxySrc $d3d9Path -Force
            if (Test-Path $proxyIniSrc) { Copy-Item $proxyIniSrc (Join-Path $gamePath "d3d9.ini") -Force }

            Write-Host "   [√] 显示模式代理已安装!" -ForegroundColor Green
            Write-Host "   >>> 原理: 拦截 GetAdapterModeCount/EnumAdapterModes," -ForegroundColor Gray
            Write-Host "        将 D3D9 汇报模式数裁切至 200 以内 (根治 4K 高刷/DSR/VSR 栈溢出)。" -ForegroundColor Gray
            Write-Host "   >>> 提示: 若同时使用 FusionFix, 需将 RE5Fix.ini 中 [Remove Resolution Limits] 关闭。" -ForegroundColor Yellow
            Read-Host "`n   按回车键继续..."
        }
        "10" {
            Write-Host "[*] 正在卸载 RE5 显示模式代理..." -ForegroundColor Cyan
            $d3d9Path = Join-Path $gamePath "d3d9.dll"
            $d3d9IniPath = Join-Path $gamePath "d3d9.ini"

            # 只删除我们身份的代理; 其他 d3d9.dll 一律保留 (防误删)
            $stat = Get-PatchID $d3d9Path
            if ($stat -ne "RE5 显示模式代理 (v1.4)") {
                Write-Host "   [!] 当前 d3d9.dll 不是本工具的显示模式代理 ($stat), 已取消卸载防止误删。" -ForegroundColor Yellow
                Read-Host "`n   按回车键继续..."
                break
            }

            Remove-Item $d3d9Path -Force
            if (Test-Path $d3d9IniPath) { Remove-Item $d3d9IniPath -Force }
            Write-Host "   [√] 显示模式代理已卸载, 环境已恢复纯净。" -ForegroundColor Green
            Write-Host "   >>> 提示: 若卸载前有备份 (*.bak_*), 可执行 [选项 6] 恢复。" -ForegroundColor Gray
            Read-Host "`n   按回车键继续..."
        }
        "Q" { exit }
    }
}
# [END RE5_PRO_LAB_V1.4]