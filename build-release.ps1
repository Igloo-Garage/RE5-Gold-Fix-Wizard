# ============================================================================
# 伊格鲁车库-怀旧电子 · RE5 环境修复向导 V1.4
# build-release.ps1 - 一键生成发布包 (支持 中文/English 双语言)
# ----------------------------------------------------------------------------
# 用法:
#   powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1          # 中文 (默认)
#   powershell -NoProfile -ExecutionPolicy Bypass -File build-release.ps1 -Language EN   # English
# 输出:
#   CN: release\        EN: release_EN\
#
# 原理: 白名单机制, 只复制明确要发布的路径, 源码/构建产物一律不碰。
# ============================================================================

param(
    [ValidateSet("CN", "EN")]
    [string]$Language = "CN"
)

$ErrorActionPreference = "Stop"

# build-release.ps1 位于项目根目录, 根目录即脚本所在目录
$Root   = $PSScriptRoot
$OutDir = if ($Language -eq "EN") { Join-Path $Root "release_EN" } else { Join-Path $Root "release" }

# --- 0. 语言相关映射 ---
# 中文版源文件 (CN)
$scriptSrc_CN   = "scripts\RE5_Fix_Wizard.ps1"
$bat11Src_CN    = "RE5_Fixer.bat"
$bat7Src_CN     = "RE5_Fixer for win7.bat"

# 英文版源文件 (EN)
$scriptSrc_EN   = "scripts\RE5_Fix_Wizard_EN.ps1"
$bat11Src_EN    = "RE5_Fixer_EN.bat"
$bat7Src_EN     = "RE5_Fixer_for_win7_EN.bat"

if ($Language -eq "EN") {
    $scriptSrc = $scriptSrc_EN
    $bat11Src  = $bat11Src_EN
    $bat7Src   = $bat7Src_EN
} else {
    $scriptSrc = $scriptSrc_CN
    $bat11Src  = $bat11Src_CN
    $bat7Src   = $bat7Src_CN
}

# --- 1. 清空旧的发布目录 ---
if (Test-Path $OutDir) {
    Write-Host "[*] Clearing old release directory..." -ForegroundColor Cyan
    Remove-Item $OutDir -Recurse -Force
}
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

# --- 2. 白名单文件/目录 (相对根目录) ---
# 注: 脚本/BAT 使用按语言选择的源文件; 但发布包内统一命名为英文/中文对应文件名
$items = @(
    $bat11Src,
    $bat7Src,
    $scriptSrc,
    "patches\DXVK",
    "patches\FusionFix",
    "support",
    "build\d3d9.dll"
)

# win7 旧系统运行库补丁目录 (中文名, 动态匹配)
$win7Dir = Get-ChildItem $Root -Directory | Where-Object { $_.Name -match "win7" } | Select-Object -First 1

# --- 3. 逐个复制 ---
$okCount = 0
$missList = @()

foreach ($rel in $items) {
    $src = Join-Path $Root $rel
    if (-not (Test-Path $src)) {
        $missList += $rel
        Write-Host "   [!] MISSING: $rel" -ForegroundColor Red
        continue
    }

    # 英文版: 发布包内统一文件名
    if ($Language -eq "EN") {
        $destRel = switch ($rel) {
            $scriptSrc_EN { "scripts\RE5_Fix_Wizard_EN.ps1"; break }
            $bat11Src_EN  { "RE5_Fixer.bat"; break }
            $bat7Src_EN   { "RE5_Fixer for win7.bat"; break }
            default       { $rel }
        }
    } else {
        $destRel = $rel
    }
    $dest = Join-Path $OutDir $destRel

    if ((Get-Item $src).PSIsContainer) {
        $parent = Split-Path $dest -Parent
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
        Copy-Item $src $dest -Recurse -Force
        $okCount++
        Write-Host "   [OK] Copied directory: $destRel" -ForegroundColor Green
    }
    else {
        $parent = Split-Path $dest -Parent
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
        Copy-Item $src $dest -Force
        $okCount++
        Write-Host "   [OK] Copied file: $destRel" -ForegroundColor Green
    }
}

# --- 4. win7 运行库补丁目录 (EN 版重命名为英文) ---
if ($win7Dir) {
    if ($Language -eq "EN") {
        $win7Dest = Join-Path $OutDir "win7_runtime_fixes"
    } else {
        $win7Dest = Join-Path $OutDir $win7Dir.Name
    }
    Copy-Item $win7Dir.FullName $win7Dest -Recurse -Force
    $okCount++
    Write-Host "   [OK] Copied directory: $($win7Dir.Name)" -ForegroundColor Green
} else {
    $missList += "win7 runtime fixes folder"
    Write-Host "   [!] MISSING: win7 runtime fixes folder" -ForegroundColor Red
}

# --- 5. 说明 txt ---
if ($Language -eq "EN") {
    # 英文版: 生成英文使用说明 (不用中文文件名)
    $readmeEn = Join-Path $OutDir "README.txt"
    @"
RE5 Fix Wizard v1.4 (English)
====================================================

USAGE FOR Windows 7 USERS:
  1. Put the "RE5_Fixer for win7.bat" file into the
     extracted "win7_runtime_fixes" folder.
  2. Double-click it to run the wizard.
  3. If the game cannot start, install the runtimes
     inside win7_runtime_fixes (.NET 4.8 / WMF 5.1) first.

USAGE FOR Windows 10/11 USERS:
  1. Extract the whole package anywhere.
  2. Double-click "RE5_Fixer.bat".
  3. Follow the on-screen menu.

WHAT'S NEW IN v1.4:
  - Option 9: Install the RE5 Display Mode Proxy (d3d9.dll)
    which trims the D3D9 display-mode list to <=200 and
    fixes the 0x0000007e crash on 4K high-refresh screens,
    DSR/VSR supersampling and TVs with many EDID modes.

For questions: https://steamcommunity.com/sharedfiles/filedetails/?id=1533171339
"@ | Set-Content -Path $readmeEn -Encoding UTF8
    Write-Host "   [OK] Generated README.txt" -ForegroundColor Green
}
else {
    # 中文版: 复制根目录说明 txt
    $txtFile = Get-ChildItem $Root -Filter "*.txt" -File | Select-Object -First 1
    if ($txtFile) {
        Copy-Item $txtFile.FullName (Join-Path $OutDir $txtFile.Name) -Force
        Write-Host "   [OK] Copied file: $($txtFile.Name)" -ForegroundColor Green
    }
}

# --- 6. 结果汇总 ---
Write-Host "`n" + ("=" * 60) -ForegroundColor Gray
if ($missList.Count -gt 0) {
    Write-Host "   [!] Missing resources, skipped:" -ForegroundColor Yellow
    $missList | ForEach-Object { Write-Host "       - $_" -ForegroundColor Yellow }
}
else {
    Write-Host "   [OK] Packaging successful! $okCount items copied." -ForegroundColor Green
}

# 校验发布包内不包含源码/构建脚本
$leak = Get-ChildItem $OutDir -Recurse -Force | Where-Object { $_.Name -match "\.(cpp|def|rc|obj)$" -or $_.Name -match "^build-d3d9" }
if ($leak) {
    Write-Host "   [!] WARNING: source/build artifacts found in the release!" -ForegroundColor Red
    $leak | ForEach-Object { Write-Host "       - $($_.FullName)" -ForegroundColor Red }
} else {
    Write-Host "   [OK] Validation passed: no source/build artifacts leaked." -ForegroundColor Green
}

Write-Host ("=" * 60) -ForegroundColor Gray
Write-Host ""
Write-Host ">>> Release directory: $OutDir" -ForegroundColor Yellow
Write-Host ">>> Before publishing: 1) build\d3d9.dll is the latest build; 2) run syntax check on the wizard script." -ForegroundColor Gray
