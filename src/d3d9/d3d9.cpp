// ============================================================================
// 伊格鲁车库-怀旧电子 · RE5 环境修复向导 V1.4
// D3D9 Display-Mode Proxy (d3d9.dll)
// ----------------------------------------------------------------------------
// 原理: MT Framework (RE5 黄金版) 引擎内部硬编码 256 个显示模式数组。
//       当 D3D9 汇报的显示模式数超过 256 (4K 高刷 + DSR/VSR 超采样 + EDID 冗余)
//       时, EnumAdapterModes 遍历越界写栈, 触发 0x0000007e 栈溢出崩溃。
// 方案: 拦截 Direct3DCreate9 / IDirect3D9::GetAdapterModeCount /
//       IDirect3D9::EnumAdapterModes, 将汇报给引擎的模式数强制裁切到 <= 200,
//       并优先保留桌面原生分辨率 + 主流白名单分辨率 (720P/1080P/2K/4K)。
// 编译: MSVC x86 (见 build.ps1), 目标 RE5 Gold (D3D9, 32 位进程)。
// ============================================================================

#define WIN32_LEAN_AND_MEAN
#define VC_EXTRALEAN
#include <windows.h>
#include <d3d9.h>
#include <cstdio>
#include <cstring>
#include <vector>
#include <set>
#include <algorithm>

#pragma comment(lib, "d3d9.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "shell32.lib")

// ---------------------------------------------------------------------------
// 版本资源 (用于 Get-PatchID 身份识别)
// ---------------------------------------------------------------------------
#pragma comment(linker, "/manifestdependency:\"type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")

// 用 #pragma 无法直接写 .rc 的资源表, 这里通过 resource-only 编译指令注入,
// 实际版本资源在 d3d9.rc 中定义 (见构建脚本自动生成)。


// ---------------------------------------------------------------------------
// 全局常量
// ---------------------------------------------------------------------------
static constexpr UINT  kMaxReportedModes = 200;          // 汇报给引擎的模式数上限
static constexpr UINT  kD3D9VtableMethods = 17;          // IDirect3D9 虚表槽位数 (0..16)
static constexpr UINT  kIdxGetAdapterModeCount = 11;     // IDirect3D9::GetAdapterModeCount
static constexpr UINT  kIdxEnumAdapterModes    = 12;     // IDirect3D9::EnumAdapterModes

// 白名单宽高比, 与桌面/主流分辨率匹配 (顺序即优先级)
struct RatioSpec { int w, h; };
static const RatioSpec kRatios[] = {
    { 16,  9 },   // 主流水影音
    { 16, 10 },   // 笔记本
    { 21,  9 },   // 超宽
    { 4,   3 },   // 老式方屏
    { 5,   4 },   // 老式方屏
    { 3,   2 },   // 老式方屏
    { 32,  9 },   // 超宽 32:9
};

// ---------------------------------------------------------------------------
// 真实 D3D9 转发 (由 d3d9.def 导出, 链接期自动生成真实转发符号)
// ---------------------------------------------------------------------------
typedef IDirect3D9* (WINAPI *Direct3DCreate9Fn)(UINT SDKVersion);
typedef HRESULT     (WINAPI *Direct3DCreate9ExFn)(UINT SDKVersion, IDirect3D9Ex **ppD3D);

// 真实 d3d9.dll 的函数指针 (在 DllMain 里通过 LoadLibrary 定位)
static Direct3DCreate9Fn   pRealDirect3DCreate9   = nullptr;
static Direct3DCreate9ExFn pRealDirect3DCreate9Ex = nullptr;

// 虚拟表相关
typedef int              (STDMETHODCALLTYPE *PFNGetAdapterModeCount)(IDirect3D9*, UINT, D3DFORMAT);
typedef HRESULT          (STDMETHODCALLTYPE *PFNEnumAdapterModes)   (IDirect3D9*, UINT, D3DFORMAT, UINT, D3DDISPLAYMODE*);
typedef IDirect3D9*      (STDMETHODCALLTYPE *PFNCreateD3D9)         (UINT);

// 原始被替换的虚表槽位 (用于无白名单匹配时回退, 保证行为正确性)
static PFNGetAdapterModeCount g_origGetAdapterModeCount = nullptr;
static PFNEnumAdapterModes    g_origEnumAdapterModes    = nullptr;
static PFNCreateD3D9          g_origCreateD3D9          = nullptr;
static IDirect3D9*            g_pRealD3D9               = nullptr;
static volatile LONG          g_initOnce               = 0;

// 去重后的模式缓存 (避免每帧重建)
static std::vector<D3DDISPLAYMODE> g_filteredModes;
static UINT                        g_cachedModeCount = 0;
static bool                        g_cacheValid      = false;

// 简单去重 set (用于构建白名单)
struct ModeKey {
    UINT w, h;
    bool operator<(const ModeKey& o) const {
        return (w != o.w) ? (w < o.w) : (h < o.h);
    }
};

// ---------------------------------------------------------------------------
// 工具函数
// ---------------------------------------------------------------------------

// 把一个 D3DDISPLAYMODE 转换为去重 key
static ModeKey MakeKey(const D3DDISPLAYMODE& m) {
    ModeKey k;
    k.w = m.Width;
    k.h = m.Height;
    return k;
}

// 判断两个模式的分辨率是否属于同一档 (宽高完全一致, 忽略刷新率)
static bool SameResolution(const D3DDISPLAYMODE& a, const D3DDISPLAYMODE& b) {
    return (a.Width == b.Width) && (a.Height == b.Height);
}

// 判断刷新率是否为"高刷" (>100Hz, 只对 1080P 及以上有意义)
static bool IsHighRefresh(const D3DDISPLAYMODE& m) {
    return m.RefreshRate > 100;
}

// 判断宽高比是否命中白名单
static bool RatioWhitelisted(int w, int h) {
    for (const auto& r : kRatios) {
        if (r.w * h == r.h * w) return true;
    }
    return false;
}

// 缩放整数比例 (用于宽高比近似判断, 避免浮点误差)
static int gcd(int a, int b) {
    while (b) { int t = a % b; a = b; b = t; }
    return a;
}

// 判断是否为"主流分辨率白名单"中的某一档
// (720P / 1080P / 2K / 4K / 8K)
static bool IsMainstreamResolution(const D3DDISPLAYMODE& m) {
    struct Res { UINT w, h; };
    static const Res kRes[] = {
        { 1280, 720  }, // 720P
        { 1920, 1080 }, // 1080P
        { 2560, 1440 }, // 2K
        { 3840, 2160 }, // 4K
        { 7680, 4320 }, // 8K
        { 1366, 768  }, // 笔记本 HD
        { 1600, 900  }, // 16:9 HD+
        { 1440, 900  }, // 16:10
        { 1680, 1050 }, // 16:10
        { 2560, 1080 }, // 21:9 1080
        { 3440, 1440 }, // 21:9 2K
        { 5120, 1440 }, // 32:9 2K
    };
    for (const auto& r : kRes) {
        if (m.Width == r.w && m.Height == r.h) return true;
    }
    return false;
}

// 获取当前桌面原生分辨率
static void GetDesktopResolution(UINT& w, UINT& h) {
    w = h = 0;
    HDC hdc = GetDC(nullptr);
    if (hdc) {
        w = (UINT)GetDeviceCaps(hdc, HORZRES);
        h = (UINT)GetDeviceCaps(hdc, VERTRES);
        ReleaseDC(nullptr, hdc);
    }
}

// 配置解析: 简易 INI 读取, 支持 [DisplayModeFilter] 段
//   MaxModes = 200
//   ExtraRes = 2560x1440@144, 3440x1440@120
static void LoadConfigFromIni(const char* path, int& extraW, int& extraH, int& extraRate) {
    extraW = extraH = extraRate = 0;
    FILE* f = nullptr;
    if (fopen_s(&f, path, "r") != 0 || !f) return;

    char line[256];
    bool inSection = false;
    while (fgets(line, sizeof(line), f)) {
        // 去首尾空白
        char* s = line;
        while (*s == ' ' || *s == '\t') s++;
        char* e = s + strlen(s);
        while (e > s && (e[-1] == '\r' || e[-1] == '\n' || e[-1] == ' ' || e[-1] == '\t')) *--e = 0;

        if (*s == '[') {
            inSection = (_strnicmp(s, "[DisplayModeFilter]", 19) == 0);
            continue;
        }
        if (!inSection || *s == ';' || *s == '#') continue;

        // ExtraRes = 2560x1440@144
        if (_strnicmp(s, "ExtraRes", 8) == 0) {
            const char* eq = strchr(s, '=');
            if (eq) {
                const char* val = eq + 1;
                int w = 0, h = 0, r = 0;
                if (sscanf_s(val, "%dx%d@%d", &w, &h, &r) == 3) {
                    extraW = w; extraH = h; extraRate = r;
                }
            }
        }
    }
    fclose(f);
}

// ---------------------------------------------------------------------------
// 核心: 构建过滤后的模式表
// ---------------------------------------------------------------------------
// 策略:
//   1. 枚举真实适配器全部模式, 构建"分辨率去重"的候选集。
//   2. 优先保留: 桌面原生分辨率 > 主流白名单分辨率 (720P/1080P/2K/4K) > 其余。
//   3. 每个保留分辨率下, 优先保留高刷率, 其次保留 60Hz (回退保底)。
//   4. 最后强制裁切到 <= kMaxReportedModes (200)。
// 最终汇报给引擎的模式数 = min(去重后数量, 200), 且 >= 1 (避免 0 模式)。
static void BuildFilteredModes(IDirect3D9* d3d, UINT adapter) {
    g_filteredModes.clear();
    g_cachedModeCount = 0;
    g_cacheValid      = false;

    if (!d3d) return;

    const UINT realCount = d3d->GetAdapterModeCount(adapter, D3DFMT_X8R8G8B8);
    if (realCount == 0) return;

    // 收集真实模式
    std::vector<D3DDISPLAYMODE> all;
    all.reserve(realCount);
    for (UINT i = 0; i < realCount; i++) {
        D3DDISPLAYMODE m;
        if (SUCCEEDED(d3d->EnumAdapterModes(adapter, D3DFMT_X8R8G8B8, i, &m))) {
            all.push_back(m);
        }
    }

    if (all.empty()) return;

    // 桌面原生分辨率
    UINT deskW = 0, deskH = 0;
    GetDesktopResolution(deskW, deskH);

    // 收集所有唯一分辨率
    std::vector<D3DDISPLAYMODE> uniqueRes;
    {
        std::set<ModeKey> seen;
        for (const auto& m : all) {
            ModeKey k = MakeKey(m);
            if (seen.insert(k).second) uniqueRes.push_back(m);
        }
    }

    // 对每个唯一分辨率, 选取最佳刷新率:
    //   先找高刷 (>100), 其次找 60Hz, 再其次任意
    std::vector<D3DDISPLAYMODE> picked;
    picked.reserve(uniqueRes.size());
    for (const auto& res : uniqueRes) {
        // 收集该分辨率下所有刷新率
        std::vector<D3DDISPLAYMODE> sameRes;
        for (const auto& m : all) {
            if (SameResolution(m, res)) sameRes.push_back(m);
        }
        if (sameRes.empty()) continue;

        // 优先高刷
        const auto* best = &sameRes[0];
        for (const auto& m : sameRes) {
            if (IsHighRefresh(m)) {
                if (m.RefreshRate > best->RefreshRate) best = &m;
            }
        }
        // 若无高刷, 优先 60Hz
        if (!IsHighRefresh(*best)) {
            for (const auto& m : sameRes) {
                if (m.RefreshRate == 60) { best = &m; break; }
            }
        }
        picked.push_back(*best);
    }

    // 排序: 桌面分辨率 > 主流白名单 > 其余 (按宽高倒序, 保证大分辨率优先)
    auto weightOf = [&](const D3DDISPLAYMODE& m) -> int {
        if (m.Width == deskW && m.Height == deskH) return 10000; // 桌面原生
        if (IsMainstreamResolution(m)) return 5000;              // 主流白名单
        if (RatioWhitelisted(m.Width, m.Height)) return 1000;    // 白名单宽高比
        return 0;
    };
    std::stable_sort(picked.begin(), picked.end(),
        [&](const D3DDISPLAYMODE& a, const D3DDISPLAYMODE& b) {
            int wa = weightOf(a), wb = weightOf(b);
            if (wa != wb) return wa > wb;
            return (a.Width * a.Height) > (b.Width * b.Height);
        });

    // 强制裁切到 <= 200
    if (picked.size() > kMaxReportedModes) {
        picked.resize(kMaxReportedModes);
    }

    // 至少保底 1 个模式 (避免 0 模式导致引擎异常)
    if (picked.empty() && !all.empty()) {
        picked.push_back(all[0]);
    }

    g_filteredModes.assign(picked.begin(), picked.end());
    g_cachedModeCount = (UINT)g_filteredModes.size();
    g_cacheValid      = true;
}

// ---------------------------------------------------------------------------
// 被替换的虚表方法
// ---------------------------------------------------------------------------

static int STDMETHODCALLTYPE Hook_GetAdapterModeCount(IDirect3D9* self, UINT adapter, D3DFORMAT format) {
    // 只对 X8R8G8B8/A8R8G8B8 这类主流格式过滤; 其余直接转发原始计数
    if (format != D3DFMT_X8R8G8B8 && format != D3DFMT_A8R8G8B8) {
        return g_origGetAdapterModeCount(self, adapter, format);
    }

    if (!g_cacheValid) BuildFilteredModes(g_pRealD3D9 ? g_pRealD3D9 : self, adapter);

    return (int)g_cachedModeCount;
}

static HRESULT STDMETHODCALLTYPE Hook_EnumAdapterModes(IDirect3D9* self, UINT adapter, D3DFORMAT format, UINT mode, D3DDISPLAYMODE* pMode) {
    if (format != D3DFMT_X8R8G8B8 && format != D3DFMT_A8R8G8B8) {
        return g_origEnumAdapterModes(self, adapter, format, mode, pMode);
    }

    if (!g_cacheValid) BuildFilteredModes(g_pRealD3D9 ? g_pRealD3D9 : self, adapter);

    if (mode < g_cachedModeCount) {
        *pMode = g_filteredModes[mode];
        return D3D_OK;
    }
    return D3DERR_INVALIDCALL;
}

// ---------------------------------------------------------------------------
// Direct3DCreate9 拦截
// ---------------------------------------------------------------------------

// 替换真实 IDirect3D9 实例的虚表 (仅 0..16 槽位中的 GetAdapterModeCount/EnumAdapterModes)
static void HookVtable(IDirect3D9* pD3D) {
    if (!pD3D) return;

    void** vtbl = *(void***)pD3D;

    // 记录原始实现 (用第一个实例记, 后续实例复用)
    if (!g_origGetAdapterModeCount) g_origGetAdapterModeCount = (PFNGetAdapterModeCount)vtbl[kIdxGetAdapterModeCount];
    if (!g_origEnumAdapterModes)    g_origEnumAdapterModes    = (PFNEnumAdapterModes)vtbl[kIdxEnumAdapterModes];
    if (!g_pRealD3D9)               g_pRealD3D9               = pD3D;

    // 解除 vtable 只读保护
    DWORD oldProtect = 0;
    if (!VirtualProtect(&vtbl[kIdxGetAdapterModeCount], sizeof(void*) * 2, PAGE_READWRITE, &oldProtect)) {
        return;
    }

    // 替换两个槽位
    vtbl[kIdxGetAdapterModeCount] = (void*)Hook_GetAdapterModeCount;
    vtbl[kIdxEnumAdapterModes]    = (void*)Hook_EnumAdapterModes;

    // 恢复只读
    VirtualProtect(&vtbl[kIdxGetAdapterModeCount], sizeof(void*) * 2, oldProtect, &oldProtect);
}

// 创建真实 D3D9 并替换 vtable (导出为 Direct3DCreate9, 见 d3d9.def)
extern "C" IDirect3D9* WINAPI Direct3DCreate9(UINT SDKVersion) {
    if (!pRealDirect3DCreate9) return nullptr;
    IDirect3D9* pReal = pRealDirect3DCreate9(SDKVersion);
    if (pReal) HookVtable(pReal);
    return pReal;
}

extern "C" HRESULT WINAPI Direct3DCreate9Ex(UINT SDKVersion, IDirect3D9Ex** ppD3D) {
    if (!pRealDirect3DCreate9Ex) return D3DERR_INVALIDCALL;
    HRESULT hr = pRealDirect3DCreate9Ex(SDKVersion, ppD3D);
    if (SUCCEEDED(hr) && ppD3D && *ppD3D) {
        HookVtable(*ppD3D);
    }
    return hr;
}

// ---------------------------------------------------------------------------
// DLL 入口
// ---------------------------------------------------------------------------

BOOL WINAPI DllMain(HINSTANCE hModule, DWORD ul_reason_for_call, LPVOID lpReserved) {
    if (ul_reason_for_call == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hModule);

        // 定位真实 d3d9.dll
        char systemDir[MAX_PATH];
        GetSystemDirectoryA(systemDir, MAX_PATH);
        char realPath[MAX_PATH];
        snprintf(realPath, MAX_PATH, "%s\\d3d9.dll", systemDir);

        HMODULE hReal = LoadLibraryA(realPath);
        if (hReal) {
            pRealDirect3DCreate9   = (Direct3DCreate9Fn)  GetProcAddress(hReal, "Direct3DCreate9");
            pRealDirect3DCreate9Ex = (Direct3DCreate9ExFn)GetProcAddress(hReal, "Direct3DCreate9Ex");
        }

        // 尝试读取同目录 ini 配置 (仅日志, 失败静默)
        char iniPath[MAX_PATH];
        GetModuleFileNameA(hModule, iniPath, MAX_PATH);
        char* slash = strrchr(iniPath, '\\');
        if (slash) {
            strcpy_s(slash + 1, MAX_PATH - (slash - iniPath + 1), "d3d9.ini");
            int ew = 0, eh = 0, er = 0;
            LoadConfigFromIni(iniPath, ew, eh, er);
        }
    }
    return TRUE;
}
