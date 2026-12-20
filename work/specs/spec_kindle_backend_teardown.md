# 任务书：Kindle PW3 (5.16.2.1.1) 后端服务与阅读器底层架构拆解

## 目标
请作为后端架构师，基于已采集到本地的 Kindle PW3 系统配置快照（`G:\Kindle改造\work\teardown_snapshot\backend\`）与前期基线报告（`G:\Kindle改造\work\phase1-analysis\system_lifecycle_report.md`、`G:\Kindle改造\work\phase2-baseline\baseline_report.md`），系统拆解 Kindle 原厂后端架构，输出一份完整、可直接指导自研 PW3 OS v2.0 后端设计的架构报告至：

`G:\Kindle改造\work\design\KINDLE_BACKEND_TEARDOWN.md`

## 严格边界与安全要求
1. **只读分析**：只读取 `G:\Kindle改造\work\teardown_snapshot\backend\` 和 `work\phase1-analysis\`、`work\phase2-baseline\` 下的文本与配置，不修改任何设备文件或代码文件，不进行任何 DRM 破解或漏洞挖掘。
2. **全程自主完成**：不要向用户提问，遇到信息不足时在报告中诚实标注「快照未覆盖」。

## 报告必须包含的 5 个章节
1. **Kindle 后端整体分层架构图（Mermaid）**：
   - 硬件抽象与内核层（EPDC `/dev/fb0`、触摸 `/dev/input/event1`、前光、电池、`powerd`、`wifid`、`volumd`）
   - IPC 总线层（`lipcd` / D-Bus / `cmd` 网络管理）
   - 内容与数据索引层（`cc.db` Content Catalog 表结构、阅读进度/标注/合集/书目元数据存储方式、扫描与索引机制）
   - 应用框架与渲染管线层（`framework` / `cvm` / `KPP` / `booklet` / `mesquite` 进程生命周期）
2. **全量后台服务分级清单（核心交付）**：
   - 将 `teardown_snapshot/backend/` 中全部 Upstart 服务（`.conf`）与 `system_inventory.txt` 中的后端组件，逐一归类并标注：
     - 🔴 **Amazon 独占 / 云端 / 广告 / 遥测 / 商城 / DRM（彻底舍弃）**：如 `clickstream_logging`、`fastmetrics`、`demd`、`dpmd`、`dynconfig`、`stored`、`adviewer`、`whispersync`、`todo`/`phd` 等，说明每个组件原本做什么、为什么可以安全舍弃。
     - 🟢 **硬件与底层 OS 必要服务（保留复用）**：如 `powerd`、`wifid`、`cmd`、`volumd`、`lipcd`、`dbus`、`display`、`fuelgauge`、`battery` 等，说明其职责及 PW3 OS 如何通过 LIPC/sysfs 与之对接。
     - 🔵 **本地阅读器核心后端能力（在 PW3 OS 中自研/轻量化重构）**：如统一书目索引库（类 `cc.db` 轻量 SQLite/JSON 索引、书名/作者/封面/进度/合集/筛选排序）、多格式文档渲染调度（TXT/EPUB/PDF/MOBI/AZW3 统一抽象层）、异步后台任务队列（封面提取、转码缓存、mTLS 增量同步）、电源/休眠封面状态机。
3. **Kindle 数据模型（`cc.db` 启示）与 PW3 OS v2.0 后端数据设计**：
   - 分析 `system_inventory.txt` 中 `cc.db` 的核心设计亮点（如为什么 Kindle 打开百本书库秒开、封面缩略图如何缓存、合集/阅读状态/最近阅读如何排序、标注/书签如何关联书籍）。
   - 给出 PW3 OS v2.0 极简、低内存（<15 MiB）的本地书目数据库与封面缩略图缓存设计方案。
4. **对比当前 PW3 OS 后端短板**：
   - 结合 `work/client/pw3reader/src/` 现有实现，指出 5 个最影响体验的后端问题（例如：每次打开书库重新 `find` 扫描无持久元数据索引、无真实封面缩略图提取、TXT/PDF/MOBI 缺乏统一文档接口、无后台异步封面/索引预热、mTLS 首秒同步时机等）。
5. **给总指挥的 v2.0 后端重构路线图（按优先级 P0/P1/P2）**。
