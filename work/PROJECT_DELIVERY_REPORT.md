# Kindle PW3 系统改造与私有网站项目交付报告

> 交付日期：2026-12-19  
> 协作方式：Antigravity（主控协调、真机 SSH 联调与验收） + Orca 调度 3 个 Codex 会话并行完成离线分析、服务端与客户端核心实现  
> 备份安全：全程未修改任何原始备份（`PW3_emmc_20261218/`、`PW3_USB_20261218_232637/`、`backup_*`）与 Kindle 原厂开机流程。

---

## 一、六阶段完成总览

| 阶段 | 状态 | 核心交付物 | 验收证据 |
|---|---|---|---|
| **阶段 1：离线分析** | 已完成 | `work/phase1-analysis/system_lifecycle_report.md`、`runtime_inventory.md` | 完整梳理 KUAL → Awesome/Pillow → `/dev/fb0` → `EVIOCGRAB` → `powerd` 休眠唤醒与异常退出链，确认 `glibc 2.20` + `armel` + `LuaJIT 2.1` + `curl 7.86.0 / OpenSSL 1.0.2q` |
| **阶段 2：原机测量** | 已完成 | `work/phase2-baseline/baseline_report.md`、`probe_raw.txt` | 真机实测确认 `/dev/fb0` `stride=1088`（非 1072）、触控 `event1` (`cyttsp4_mt`)、KOReader 基线 `~33.2 MiB` RSS、设备时钟漂移（2023 年）与 LAN 延迟 `5.1 ms` |
| **阶段 3：可退出桌面** | 已完成并部署 | `work/client/` → 已部署至 Kindle `/mnt/us/pw3reader/` 与 `/mnt/us/extensions/pw3reader/` | KUAL 手动启动 + 单实例监督脚本 `pw3reader.sh`（正常退出与崩溃退出均逆序幂等恢复原生界面）+ LuaJIT/FFI 单绘制进程；真机 `13/13` 单元测试与 `--self-test` 全通过 |
| **阶段 4：私有网站与设备授权** | 已完成并运行 | `work/server/`（当前监听 `https://192.168.1.11:8443`） | 双向 TLS (mTLS) + 独立 CA + 设备审批/即时撤销断连 + 16 级灰度图预处理 + 段落锚点与离线冲突保留 + 手机端 Web UI；自动化 E2E 验收 `9/9` 全通过 |
| **阶段 5：离线优化与真机联调** | 已完成 | `work/client/pw3reader/src/` + 真机实测记录 | 真机 `--smoke-render` 实测 `VmRSS=5.36 MiB` / `VmHWM=5.36 MiB`（14 页排版 `75.17 ms`）；真机完成手机投送 → mTLS 拉取 → 进度上报 → 409 离线冲突保留双位置 → 冲突解决 → 手机查询同步全流程 |
| **阶段 6：启动策略评审** | 已评审 | 见下文第四节 | 严格遵循“整机恢复未实测前不修改开机流程”红线，保留原厂启动 + KUAL 手动入口 |

---

## 二、真机性能与内存对照（自研桌面 vs KOReader 基线）

| 指标 | 设计预算 | KOReader 真机基线 | 自研轻量桌面真机实测 | 结论 |
|---|---|---|---|---|
| 常驻内存 (`VmRSS`) | ≤ 40 MiB | `~33.2 MiB`（主进程 `27.46 MiB` + 2 子进程） | **`5.36 MiB`**（`5,492 kB`，含离屏帧缓冲与字形） | 优于预算 7 倍、约为 KOReader 的 1/6 |
| 峰值内存 (`VmHWM`) | ≤ 64 MiB | `32.16 MiB`（主进程） | **`5.36 MiB`**（`5,492 kB`） | 远低于 64 MiB 上限 |
| 本地分页耗时 | 流畅无卡顿 | — | **14 页耗时 `75.17 ms`**（约 `5.3 ms/页`） | 翻页与字号重排即时响应 |
| 缓存与剩余空间保护 | 缓存 ≤100 MiB，剩余 <512 MiB 停预取 | — | 已实现并单测通过；当前 `/mnt/us` 剩余 `2053.6 MiB` | 达标，且清理缓存永不删除未同步进度 |
| 屏幕与刷新适配 | 局刷控反显、合并连翻、定时全刷 | `MXCFB_SEND_UPDATE` | 动态读取 `1072×1448×8, stride=1088`，`DU`/`REAGL`/`GC16` 调度 + 单在途合并 | 达标 |

---

## 三、安全与访问控制实机核查结果

1. **私钥隔离**：Kindle 客户端私钥与证书位于 ext3 分区 `/var/local/pw3-reader/`（`client.key` 权限 `-rw-------`），`/mnt/us/pw3reader/` 与 `/mnt/us/extensions/pw3reader/` 下核查确认**零 `.key` / `.p12` 文件**。
2. **双向 TLS 实测**：Kindle 系统 `/usr/bin/curl`（`7.86.0 / OpenSSL 1.0.2q`）在清空 `LD_LIBRARY_PATH` 隔离 KOReader 库后，成功以 TLS 1.2 + 客户端证书完成与 `https://192.168.1.11:8443` 的双向认证；**设备时钟已校准至 2026-12-18 UTC**。
3. **角色隔离与拒绝泄露**：Kindle 证书访问 `/api/admin/devices` 实测返回 `HTTP 403 {"error":"forbidden"}`，无任何数据泄露；服务端自动化测试已覆盖未登记、已撤销（含强制断开活跃连接）、过期、越权、重复投送幂等与 409 冲突解决。

---

## 四、阶段 6 启动策略评审结论

按路线图要求：“恢复路径未实测前，继续保留 KUAL 手动入口和原厂启动流程”。
- **本次未改动任何 `/etc/upstart/`、`/etc/init.d/` 或根分区开机脚本**，整机原生启动与恢复能力完全不受影响。
- 桌面入口通过独立 KUAL 扩展 **`PW3 Reader → Start PW3 Reader`** 手动启动；`pw3reader.sh` 采用单实例锁、启动前状态快照、异常崩溃不循环重启、幂等逆序恢复机制（恢复 `awesome` → 回写 `/dev/fb0` → 启用 Pillow → 恢复前光 → 返回原生 Home）。
- 后续若需改造为开机自启，必须先在工作副本验证独立救援入口与整机回写恢复路径后再评审实施。

---

## 五、立即可用的操作指南

1. **在 Kindle 上启动自研轻量桌面**：
   - 先退出当前 KOReader 回到原生书架 → 打开 **KUAL** → 选择 **`PW3 Reader`** → **`Start PW3 Reader`**。
   - 首页已有一篇通过私有网站投送的联调文章《Kindle PW3 自研轻量桌面联调首篇》，点击封面即可打开阅读；左右翻页，点屏幕中央调出菜单（字号、前光、同步、返回首页、退出回原生）。
2. **在手机上使用私有网站**：
   - 服务端已运行在 `https://192.168.1.11:8443/`（若重启电脑，在 `work/server` 运行 `node server.js 192.168.1.11` 即可）。
   - 将 `work/server/private/ca.pem`（信任根）和 `work/server/private/clients/phone.p12`（导入密码：`pw3-local-init-2026`，建议后续重新签发个人密码）导入手机即可打开管理页投送文章与查看 Kindle 进度。
3. **联调结束后建议恢复 Kindle 日常安全与休眠设置**：
   - 恢复自动休眠：`ssh -p 2222 root@192.168.1.41 "lipc-set-prop com.lab126.powerd preventScreenSaver 0"`
   - 在 KOReader SSH 菜单中关闭“不使用密码登录”、恢复“仅使用密钥登录”（本机公钥已写入），平时不用时可关闭 SSH 服务器。
