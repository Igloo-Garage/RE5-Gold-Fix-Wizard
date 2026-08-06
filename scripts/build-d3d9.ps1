# ============================================================================
# 伊格鲁车库-怀旧电子 · RE5 环境修复向导 V1.4
# build-d3d9.ps1 - 构建 D3D9 Display-Mode Proxy (d3d9.dll)
# ----------------------------------------------------------------------------
# 用法:  powershell -ExecutionPolicy Bypass -File build-d3d9.ps1
# 输出:  build\d3d9.dll (x86 Release, 轻量代理)
# 依赖:  本机安装 Visual Studio Build Tools (VC.Tools.x86.x64 组件)
# ============================================================================

$ErrorActionPreference = "Stop"
$Root = Split-Path $PSScriptRoot -Parent
$SrcDir = Join-Path $Root "src\d3d9"
$OutDir = Join-Path $Root "build"
$DefFile = Join-Path $SrcDir "d3d9.def"

if (-not (Test-Path $SrcDir)) { throw "未找到源码目录: $SrcDir" }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

# --- 1. 用 vswhere 定位 VS 安装 ---
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "未找到 vswhere, 请确认已安装 Visual Studio Build Tools。" }

$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) { throw "未找到包含 x86/x64 C++ 工具链的 VS 安装。" }

# --- 2. 初始化 x86 编译环境 (通过 vcvars32.bat) ---
$vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvars32.bat"
if (-not (Test-Path $vcvars)) { throw "未找到 vcvars32.bat: $vcvars" }

# cmd /c 调用 vcvars 后运行 cl, 输出到 build 目录
$cl = @"
@echo off
call "$vcvars" >nul 2>&1
if errorlevel 1 exit /b 1
rc.exe /nologo /fo "$env:TEMP\d3d9_proxy.res" "$SrcDir\d3d9.rc" >nul
if errorlevel 1 exit /b 1
cl.exe /nologo /O2 /GS- /MD /LD ^
    "/I$SrcDir" ^
    /D WIN32 /D NDEBUG ^
    "$SrcDir\d3d9.cpp" ^
    "$env:TEMP\d3d9_proxy.res" ^
    /link /OUT:"$OutDir\d3d9.dll" ^
    /DEF:"$DefFile" ^
    /IMPLIB:"$OutDir\d3d9_proxy.lib" ^
    d3d9.lib user32.lib shell32.lib kernel32.lib gdi32.lib
exit /b %errorlevel%
"@

Write-Host "[*] 正在编译 D3D9 代理..." -ForegroundColor Cyan
$tmpBat = Join-Path $env:TEMP "build_re5_d3d9.bat"
$cl | Set-Content -Path $tmpBat -Encoding ASCII
& cmd.exe /c $tmpBat
$exit = $LASTEXITCODE
Remove-Item $tmpBat -ErrorAction SilentlyContinue

if ($exit -ne 0) { throw "编译失败 (exit code $exit)" }

$outDll = Join-Path $OutDir "d3d9.dll"
if (-not (Test-Path $outDll)) { throw "编译完成但未找到输出文件: $outDll" }

# --- 3. 打印结果 ---
$size = (Get-Item $outDll).Length
Write-Host ""
Write-Host "[√] 编译成功!" -ForegroundColor Green
Write-Host "    输出: $outDll" -ForegroundColor Gray
Write-Host "    大小: $([math]::Round($size/1KB, 1)) KB" -ForegroundColor Gray

# 签名验证
$bytes = [System.IO.File]::ReadAllBytes($outDll)
if ($bytes.Length -lt 0x80) { Write-Host "    [!] 警告: 文件过小, 可能编译异常。" -ForegroundColor Yellow }
else {
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    $machine = [BitConverter]::ToUInt16($bytes, $pe + 4)
    $machineStr = switch ($machine) {
        0x014c { "x86 (32位)" }
        0x8664 { "x64 (64位)" }
        default { "未知 (0x{0:X4})" -f $machine }
    }
    Write-Host "    架构: $machineStr" -ForegroundColor Gray
}

Write-Host ""
Write-Host ">>> 安装: 将 build\d3d9.dll 复制到游戏目录后, 在向导中选 [9] 安装即可。" -ForegroundColor Yellow
