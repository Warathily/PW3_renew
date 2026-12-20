# Kindle PW3 阶段 2 真机基线测量报告

> 采集时间（电脑时间）：2026-12-19 00:34  
> 采集方式：通过 SSH (`root@192.168.1.41:2222`，已部署本机公钥并设置 `preventScreenSaver=1`) 只读探测，原始输出见 `probe_raw.txt`。

## 1. 核心硬件与系统实测参数

| 项目 | 实测值 | 对开发的关键影响 |
|---|---|---|
| 内核与固件 | `Linux 3.0.35-lab126 armv7l` / `Kindle 5.16.2.1.1` | 软浮点 `armel` ABI，禁止现代 Go 或高于 glibc 2.20 的二进制 |
| 内存总览（KOReader 运行时） | 总计 `502 MiB`，扣除缓存后可用 **`248 MiB`** | 原生 `cvm` 占 `128 MiB` RSS；不停止 framework 时仍有充裕空间运行轻量桌面 |
| KOReader 基线内存 | `reader.lua` 主进程 `VmRSS 27.46 MiB` / `VmHWM 32.16 MiB` + 两个子进程各 `~2.8 MiB`（合计 **~33.2 MiB RSS**） | 作为阶段 5 自研桌面内存对照基线（目标常驻 ≤40 MiB，峰值 ≤64 MiB） |
| 存储空间 | `/` 剩 `32.0 MiB`、`/var/local` (ext3) 剩 **`30.2 MiB`**、`/mnt/us` (FAT32) 剩 **`2.0 GiB`** | 客户端私钥必须存于 `/var/local/pw3-reader/` (`chmod 600`)，严禁放 `/mnt/us` |
| Framebuffer (`/dev/fb0`) | `virtual_size = 1088,6144`，`bits_per_pixel = 8`，**`stride = 1088`** | **关键发现**：每行步长是 `1088` 字节而非 `1072`，绘图必须严格按 `line_length` 计算偏移 |
| 触控输入 | `/dev/input/event1` (`cyttsp4_mt`)；电源键 `/dev/input/event0` (`max77696-onkey`) | 客户端需对 `event1` 执行 `EVIOCGRAB` 独占输入，退出时必须释放 |
| 前光与电源 | `flIntensity=7`、`brightness=49`、`battery=92%`、`charging=1`、`hall=1`、`powerd_state=active` | 验证了 LIPC 与 sysfs 节点均实时可读 |
| **设备系统时间（重大发现）** | **`Thu May 4 10:14:27 UTC 2023`**（落后电脑约 3.6 年） | **高危坑**：若不校准设备时间，2026 年签发的 mTLS 证书会因 `notBefore` 校验失败被拒绝；联调前需同步时间并在客户端文档明确提示 |
| TLS 与网络工具 | `curl 7.86.0` + **`OpenSSL 1.0.2q`** | 仅支持到 **TLS 1.2**（不支持 TLS 1.3），服务端已配置 `minVersion: 'TLSv1.2'` 兼容 |
| 局域网连通性 | Kindle (`192.168.1.41`) → 电脑 WLAN (`192.168.1.11`) ping **5.1 ms** | 家庭局域网直连延迟极低 |
| 可用运行时与字体 | `/mnt/us/koreader/luajit` (`LuaJIT 2.1.1783773675`)；`/usr/java/lib/fonts/STSongMedium.ttf` (13 MB)、`STHeitiMedium.ttf` (10.5 MB)、`/mnt/us/koreader/fonts/noto/NotoSansCJKsc-Regular.otf` (16.4 MB) | 零交叉编译即可用 LuaJIT + FFI + FreeType 渲染高质量中文 |

## 2. KOReader 运行时进程与服务状态基线
- `awesome`：`State: T (stopped)`（PID 2866，持有 `/dev/fb0`）
- `volumd`：`State: T (stopped)`（PID 2049）
- `Xorg`：`State: S (sleeping)`（持有 `/dev/fb0` 与 `/dev/input/event1`，但因 `awesome` 暂停且 KOReader `EVIOCGRAB` 独占 `event1`，无竞争冲突）
- `pillowd`、`cvm`、`powerd`、`lipcd`、`appmgrd` 均保持运行。
