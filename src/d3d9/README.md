# RE5 Display Mode Proxy (d3d9.dll)

伊格鲁车库-怀旧电子 · RE5 环境修复向导 v1.4 的显示模式过滤组件。

## 解决的问题

MT Framework（RE5 黄金版）引擎内部硬编码了 **256 个显示模式数组**。当 D3D9 汇报的
显示模式数超过 256（典型场景：**4K 高刷屏 + N 卡 DSR / A 卡 VSR 超采样 + 电视 EDID
冗余模式**），`EnumAdapterModes` 遍历越界写栈，触发 **0x0000007e** 栈溢出崩溃。

## 原理

拦截以下调用点，把汇报给引擎的模式数**强制裁切到 ≤ 200**：

| 拦截点 | 作用 |
|---|---|
| `Direct3DCreate9` / `Direct3DCreate9Ex` | 创建 `IDirect3D9` 实例后替换其 vtable |
| `IDirect3D9::GetAdapterModeCount` | 返回过滤后的模式数（≤ 200） |
| `IDirect3D9::EnumAdapterModes` | 返回过滤后的模式（白名单优先） |

过滤策略（自动，无需配置）：

1. 读取当前**桌面原生分辨率**，最高优先级。
2. 保留**主流白名单分辨率**：720P / 1080P / 2K / 4K / 8K / 16:9 笔记本 / 21:9 超宽。
3. 同一分辨率下**优先保留高刷率**（>100Hz），其次 60Hz 保底。
4. 最终强制封顶 **200 个模式**。

## 兼容性

- **与 DXVK 互斥**：两者都占用游戏目录 `d3d9.dll` 槽位，不能共存。向导已做冲突检测。
- **与 FusionFix 兼容**：FusionFix 以 `dinput8.dll` 加载，与代理 `d3d9.dll` 可共存。
  但 FusionFix 的 `[Remove Resolution Limits]` 与代理的「模式裁切」目标相反，
  建议二选一启用（向导选项 9 已内置提示）。

## 编译（需本机安装 MSVC Build Tools）

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-d3d9.ps1
```

产物输出到 `build\d3d9.dll`（x86 Release，约 12KB）。

## 安装

- 在向导中选 **选项 9** 一键安装（自动备份原 d3d9.dll）。
- 选 **选项 10** 一键卸载（仅删除本工具身份的文件，防误删）。
- 或手动复制 `build\d3d9.dll` 与 `src\d3d9\d3d9.ini` 到游戏目录。

## 可选配置

复制 `src\d3d9\d3d9.ini` 到游戏目录，修改 `[DisplayModeFilter]` 段：

```ini
[DisplayModeFilter]
; 额外强制加入的分辨率+刷新率（即使 D3D9 未汇报）
ExtraRes = 2560x1440@144
```

不配置时走全自动白名单策略。

## 项目结构

```
src/d3d9/
├── d3d9.cpp    # 核心代理逻辑（vtable hook + 白名单过滤）
├── d3d9.def    # 导出表（未拦截符号转发真实 d3d9.dll）
├── d3d9.rc     # 版本资源（供向导识别身份）
└── d3d9.ini    # 可选配置模板
```
