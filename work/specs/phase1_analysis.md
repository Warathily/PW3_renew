# 任务：Kindle PW3 阶段 1 离线系统分析与运行时盘点

## 目标
根据项目文档 `G:\Kindle改造\PW3_备份结果与系统改造路线图.md`、`G:\Kindle改造\PW3_私有网站与系统交互设计.md` 和 `G:\Kindle改造\Kindle_PW3_硬件与底层开发手册.md`，在不连接 Kindle 真机、不修改任何原始备份文件的前提下，完成**阶段 1 离线分析**。

## 严格约束
1. **禁止修改任何原始备份**：`PW3_emmc_20261218/`、`PW3_USB_20261218_232637/`、`backup_documents/`、`backup_fonts/`、`packages/` 均视为只读。
2. **仅写入工作目录**：所有临时解压与产出文档必须放在 `G:\Kindle改造\work\phase1-analysis\` 下（可建 `extracted/` 存放抽样提取的系统文件）。不要修改 `G:\Kindle改造\work\server\`（另一位 Codex 负责）。
3. 事实必须有文件依据（精确到备份内路径与关键行号/符号/命令），禁止猜测；无法从离线文件确认的行为必须单列为“需真机 SSH 确认清单”。

## 具体分析内容
1. **原生系统与窗口/电源/刷新调用链**：
   - 从 `PW3_emmc_20261218/system-files.txt` 和 `system-files.tar`（按需单文件提取，不必全量解压 653MB）分析：
     - `usr/share/webkit-1.0/pillow/`、`opt/amazon/`：原生菜单、状态栏、应用的启动、切换与退出机制。
     - `usr/bin/awesome` 配置（如 `/etc/xdg/awesome/` 或相关 lua 配置）、`/etc/upstart/` 中 `framework` / `x` / `powerd` / `pillow` / `lipc` 相关脚本。
     - 前台窗口归属、休眠（`powerd` / `preventScreenSaver` / `readyToSuspend` / `suspending` / `resuming`）、唤醒及退出时需恢复的状态。
2. **KOReader & KUAL 实机适配分析**：
   - 查阅 `PW3_USB_20261218_232637/files/koreader/` 与 `PW3_USB_20261218_232637/files/extensions/`（KUAL 扩展目录）：
     - KUAL 菜单项配置格式（`menu.json`、`config.xml` 等）与启动脚本（`koreader.sh` / `koreader_kual.sh`）。
     - KOReader 如何接管屏幕与触控（如 `lipc-set-prop` / `kill -STOP` / `awesome` 窗口 / `EVIOCGRAB` 等），如何避免与原生界面同时抢占触控或写屏，以及正常退出与异常崩溃（`trap` / signal）如何恢复原系统。
     - `koreader/frontend/device/kindle/device.lua` 中 `KindlePaperWhite3:init()` 的完整适配参数（分辨率、输入设备节点、前光控制、电源管理类）。
     - `koreader/ffi/framebuffer_mxcfb.lua` 与 `koreader/frontend/device/kindle/powerd.lua` 的具体 `ioctl`（`MXCFB_SEND_UPDATE` 等）、波形模式常量（GC16/GL16/DU/A2 等）、像素格式、前光 sysfs/LIPC 接口与休眠交互逻辑。
3. **PW3 可用运行时与阶段 3 技术选型盘点**：
   - 盘点设备系统（`system-files.txt`）与 KOReader 目录中现成可用的运行时和工具：`koreader/luajit`、系统 `curl`/`openssl`/CA 证书、`liblipc.so`、`libc.so.6`（确认 GLIBC 版本与 soft-float ABI）、freetype/cairo/libpng/libjpeg、中文字体路径等。
   - 给出阶段 3“可退出轻量桌面客户端”的明确、可落地的技术栈建议（例如直接复用 KOReader 自带的 `luajit` + FFI 调 `/dev/fb0`、`/dev/input/event*`、LIPC 和 `curl`/mTLS，或 C 交叉编译），评估内存占用（目标常驻 ≤40 MiB、峰值 ≤64 MiB）与开发速度。

## 交付物与完成标准
1. `G:\Kindle改造\work\phase1-analysis\system_lifecycle_report.md`：
   - 含完整的 Mermaid 流程图：从 KUAL 启动 → 前台接管 → 正常运行（渲染/触控/前光） → 休眠与唤醒 → 正常退出与异常崩溃恢复。
   - 逐项标注文件依据、关键命令/ioctl/LIPC 调用。
   - 明确列出“需真机 SSH 确认清单”（附可直接执行的只读探测命令）。
2. `G:\Kindle改造\work\phase1-analysis\runtime_inventory.md`：
   - 可用运行时、库、字体、KUAL 入口规范与阶段 3 技术选型方案。
3. 完成后在最后回复中总结已生成文件路径、核心发现摘要和验收证据。
