# 任务：Kindle PW3 阶段 3 可退出轻量桌面客户端 + 阶段 5 离线与性能优化实现

## 目标
基于已完成的阶段 1 分析（`G:\Kindle改造\work\phase1-analysis\system_lifecycle_report.md`、`runtime_inventory.md`）、阶段 2 真机基线（`G:\Kindle改造\work\phase2-baseline\baseline_report.md`）以及阶段 4 服务端协议（`G:\Kindle改造\work\server\API.md`），在 `G:\Kindle改造\work\client\` 目录下开发完整的 **Kindle PW3 可退出轻量桌面客户端**，并通过离线逻辑测试。

## 严格约束
1. **仅写入 `G:\Kindle改造\work\client\`**。不要修改任何原始备份，也不要修改 `work/phase1-analysis/` 或 `work/server/`。
2. **绝不修改 Kindle 开机流程**：必须通过独立 KUAL 扩展手动启动。
3. **私钥与安全边界**：
   - 客户端私钥路径固定在 `/var/local/pw3-reader/client.key`（ext3，非 USB 盘），证书在 `/var/local/pw3-reader/client.pem`，CA 在 `/var/local/pw3-reader/ca.pem`。
   - 调用 `/usr/bin/curl` 时显式清空/隔离 `LD_LIBRARY_PATH`，避免混用 KOReader 的 libssl，强制校验服务端 CA 与证书，禁止 `-k` / `--insecure`！
4. **硬件与 ABI 实测事实（来自阶段 2 真机实测）**：
   - 屏幕物理分辨率 `1072 × 1448`，8-bit 灰度，`stride = 1088`（**必须**通过 `FBIOGET_FSCREENINFO` 动态读取 `line_length`，严禁写死 1072！）。
   - 触控节点 `/dev/input/event1`（`cyttsp4_mt`），必须通过 `ioctl(fd, 0x40044590, 1)` (`EVIOCGRAB`) 独占输入；若独占失败必须立刻退出并恢复原生界面。
   - 运行时：`/mnt/us/koreader/luajit`（LuaJIT 2.1，ARMv7 soft-float），可 FFI 加载 `/usr/lib/libfreetype.so.6`（或 `/mnt/us/koreader/libs/libfreetype.so.6`）和 `/usr/lib/libpng16.so.16`。
   - 字体：默认 `/usr/java/lib/fonts/STSongMedium.ttf`，回退 `/usr/java/lib/fonts/STHeitiMedium.ttf` 和 `/mnt/us/koreader/fonts/noto/NotoSansCJKsc-Regular.otf`。
   - 内存目标：常驻 ≤40 MiB，峰值 ≤64 MiB；本地缓存上限 100 MiB，`/mnt/us` 剩余 <512 MiB 停止预取。

## 需要交付的文件结构 (`G:\Kindle改造\work\client\`)
1. **KUAL 扩展入口**：
   - `extensions/pw3reader/config.xml`
   - `extensions/pw3reader/menu.json`（单启动项：`Start PW3 Reader`，调用 `/mnt/us/pw3reader/pw3reader.sh`）
2. **独立监督与安全退出脚本**：
   - `pw3reader/pw3reader.sh`（LF 换行，POSIX sh 兼容 BusyBox ash）：
     - 单实例锁 `/var/tmp/pw3reader.lock`（记录 PID，避免重复启动）
     - 记录并保存启动前状态：`flIntensity`、`/sys/class/backlight/max77696-bl/brightness`、`awesome` 原状态，备份 `/dev/fb0` 到 `/var/tmp/pw3reader-fb.dump`
     - 接管前禁用 Pillow (`lipc-set-prop com.lab126.pillow disableEnablePillow disable`) 并 `killall -STOP awesome`（不停止全局系统服务、不改防火墙、不改口令、不修改 `preventScreenSaver`）
     - 注册 `trap cleanup EXIT INT TERM HUP`，幂等恢复函数 `cleanup()`：
       - 若子进程仍在则先温和 `TERM` 再按需 `KILL`
       - 仅恢复本次改变过的项：`killall -CONT awesome` → 回写 `/dev/fb0` 并删 dump → 启用 Pillow (`enable`) → 恢复原 `flIntensity`/`brightness` → 请求原生 Home (`lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home`) → 删除锁文件
       - **异常退出时绝不死循环重启**，记录错误日志到 `/mnt/us/pw3reader/last_error.log` 后安全退回原系统。
     - 支持 `--self-test` 参数：只验证 LuaJIT、FFI、FreeType、fb0 只读信息、curl 版本后立即退出（供 SSH 自动化烟测）。
3. **LuaJIT 轻量桌面核心模块 (`pw3reader/src/`)**：
   - `config.lua`：读取 `/mnt/us/pw3reader/config.json`（服务端 `base_url` 如 `https://192.168.1.11:8443`、证书目录 `/var/local/pw3-reader`、字号、缓存上限等，提供合理默认值）。
   - `json.lua`：轻量可靠的纯 Lua JSON 编解码器（支持 UTF-8 中文、转义字符、数组/对象区分）。
   - `fb.lua`：
     - FFI 封装 `/dev/fb0` `open`/`ioctl(FBIOGET_FSCREENINFO, FBIOGET_VSCREENINFO)`/`mmap`/`munmap`
     - `MXCFB_SEND_UPDATE (0x4048462e)`、`MXCFB_WAIT_FOR_UPDATE_SUBMISSION (0x40044637)`、`MXCFB_WAIT_FOR_UPDATE_COMPLETE (0xc008462f)`
     - 波形常量：`DU=1`, `GC16=2`, `GC16_FAST=3`, `A2=4`, `GL16=5`, `REAGL=8`
     - 8-bit 灰度离屏缓冲 + 矩形填充、线条、反显（点击即时反显）、位图 blit、裁剪、刷新合并（单在途更新，每 8 次局刷自动插入一次 `GC16` 清残影，提供手动全刷）。
   - `font.lua`：
     - FFI 封装 `libfreetype.so.6`，UTF-8 解码为 Unicode 码点，LRU 字形缓存（上限如 512 个字形，防止内存增长），支持按像素宽度精确折行（中英文混排、标点处理）。
   - `input.lua`：
     - FFI 封装 `/dev/input/event1` 的 `open`/`EVIOCGRAB`/`poll`/`read`/`close`
     - 同时兼容 Type-B (`ABS_MT_POSITION_X=53`, `ABS_MT_POSITION_Y=54`, `ABS_MT_TRACKING_ID=57`) 与 Type-A / 单点 (`ABS_X=0`, `ABS_Y=1`, `BTN_TOUCH=330`)，将硬件触控坐标映射到逻辑屏幕坐标 `(0..1071, 0..1447)`，支持轻触（tap）与简单左右滑动识别，合并快速连点防抖。
   - `power.lua`：
     - 前光读写（`lipc-set-prop com.lab126.powerd flIntensity` + 0 档补写 `/sys/class/backlight/max77696-bl/brightness`）
     - 读取电池电量、充电状态、设备时间。
   - `store.lua`：
     - 本地持久化 `/mnt/us/pw3reader/data/`：书目缓存、正文缓存（按 `book_id` + `content_version` 分文件）、图片缓存、阅读进度与**待同步队列**（记录 `content_version`、`base_progress_version`、`paragraph_index`、`char_offset`）。
     - 实现缓存容量统计与 LRU 清理：总缓存上限 `100 MiB`，`/mnt/us` 剩余低于 `512 MiB` 停止预取；清理仅删除可重建的正文/图片缓存，**绝不删除未同步进度队列**。
   - `sync.lua`：
     - 封装对 `/usr/bin/curl` 的安全调用（清空 `LD_LIBRARY_PATH`，带 `--cacert`, `--cert`, `--key`, `--tlsv1.2`, `--connect-timeout 5`, `--max-time 15`），完整对接 `work/server/API.md`：
       - `fetch_books()` (`GET /api/books`)
       - `fetch_book_content(id)` (`GET /api/books/{id}`)
       - `push_progress(id, payload)` (`POST /api/books/{id}/progress`，正确处理 `200` 与 `409 conflict`)
       - `resolve_conflict(id, payload)` (`POST /api/books/{id}/resolve`)
       - 失败退避重试与 `401/403` 停止自动重试提示。
   - `pager.lua`：
     - 基于 `paragraphs[]` 和 `font.lua` 计算分页表，每页记录起始 `(paragraph_index, char_offset)`；支持根据任意 `(paragraph_index, char_offset)` 反查目标页码（字号变更后自动精准重定位）；支持下一页预排与方向变化取消旧预排。
   - `app.lua`：
     - 主事件循环（`poll` 非阻塞/定时轮询触控，处理合并连续翻页、点击立即反显）。
     - **首页（书架）**：顶部栏（标题、电量、同步状态/离线提示、`[同步]`、`[退出]`）、文章卡片列表（标题、作者、进度%、离线缓存标记、冲突标记），点击封面立即反显，已有缓存秒开，缺正文按需拉取并支持失败重试。
     - **文章阅读页**：正文排版渲染、底部细进度条与页码、左区上一页 / 右区下一页、中间轻触呼出极简菜单（字号 `小/中/大`、前光 `-`/`+` 及当前档位、全刷清残影、`同步`、`返回首页`、`退出回原生`）。
     - **离线冲突弹窗**：当服务端返回 `409 conflict` 时，清晰显示本机位置（第 X 段）与云端位置（第 Y 段），提供 `[保留本机]` / `[采用云端]` 两个按钮并调用 `resolve` 接口。
     - 支持命令行 `--smoke-render`（离屏渲染首页和文章页并打印内存/分页耗时后退出，不抢占真机屏幕）以便真机无人工点击也能做自动化冒烟测试！
4. **自动化单测与部署脚本**：
   - `tests/run_tests.lua`（或 Node/Python/Lua 测试脚本，在本机可用 `python` 或 `node` 或检查语法，且可在 Kindle 上直接用 `/mnt/us/koreader/luajit` 运行全部单测！）：覆盖 `json.lua`、分页与字号重定位锚点、离线进度队列与 409 冲突解决状态机、100 MiB / 512 MiB 缓存淘汰策略。
   - `deploy_pw3.ps1`：通过 SSH/SCP 将 `extensions/pw3reader/` 与 `pw3reader/` 同步到 Kindle `/mnt/us/`（自动确保 `.sh` 为 LF 换行并赋可执行权限）。
   - `README.md`：目录说明、安装部署步骤、KUAL 使用方式与故障恢复说明。

## 验收标准
1. 所有 `.lua` 与 `.sh` 文件语法检查通过、无 CRLF 破坏 shell 脚本。
2. 编写完整的离线逻辑单元测试（供本机和 Kindle `luajit` 运行）并验证通过。
3. 汇报交付文件清单、关键设计点、内存与安全边界检查结果。
