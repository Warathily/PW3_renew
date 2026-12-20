# Kindle PW3 原生去亚马逊化方案（可逆 · 零变砖）

基于前后端逆向拆解成果（[KINDLE_FRONTEND_TEARDOWN.md](file:///G:/Kindle改造/work/design/KINDLE_FRONTEND_TEARDOWN.md) 与 [KINDLE_BACKEND_TEARDOWN.md](file:///G:/Kindle改造/work/design/KINDLE_BACKEND_TEARDOWN.md)），本方案保留 **100% Kindle 原厂硬件底层与原生阅读核心**（原厂阅读器、原生刷新波形、`Aa` 排版、原生书库与封面、原厂全屏息屏封面、USB 传书与 Wi-Fi），同时在每次开机 `framework_ready` 后自动剥离全部亚马逊独占后台与云端流量。

## 实装清单
1. **自动停止 14 项亚马逊独占后台进程**（`/etc/upstart/pw3-deamazon.conf` → `/mnt/us/pw3-deamazon/deamazon.sh`）：
   - 商城与云端：`stored`、`todo`、`tmd`、`archive`、`dmld`、`dpmd`
   - 遥测与上报：`fastmetrics`、`clickstream_logging`、`phd`、`rcm`、`perfd`、`stackdumpd`
   - 强制升级：`otav3`、`otaupd`
   - **严格保留启动依赖链与原生核心**：`demd`、`dynconfig`、`framework`、`kppmainapp`、`scanner`、`powerd`、`wifid`、`volumd`、`lipcd`、`pillow`、`statusbar`、`pw3os-ssh`。
2. **屏蔽 24 个亚马逊商城 / 广告 / 遥测 / Goodreads / Audible / OTA 域名**（`/etc/hosts`，原件已备份至 `/etc/hosts.pw3_orig`）。
3. **OTA 防静默升级锁**：创建只读目录 `/mnt/us/update.bin.tmp.partial`，永久防止亚马逊静默升级破坏越狱。
4. **本地体验增强**：
   - 关闭亚马逊「图书提及」（`book_mentions.preferences` -> `isEnabled=false`）。
   - 保持原厂「息屏显示当前书籍封面」开启（`BookCover.preference` -> `BookCoversEnabled=true`）。
   - 清理 `/var/local/adunits/*` 广告缓存。
   - 在原生自定义字体目录 `/mnt/us/fonts/` 装入 **霞鹜文楷**（`LXGWWenKai-Medium.ttf`），在原厂阅读器 `Aa → 字体` 中直接选用。

## 冷重启实测验收
- 14 项亚马逊独占服务：**全部 `stop/waiting`**
- 原生核心服务（`framework` / `kppmainapp` / `scanner` / `powerd` / `wifid` / `volumd` / `pw3os-ssh`）：**全部 `start/running`**
- 可用内存：**`293 MiB`**（较原厂基线 `248 MiB` 释放约 **+45 MiB**）

## 一键回滚与应急恢复
- **USB 逃生口**：插电脑在 U 盘根目录新建空文件 `DISABLE_DEAMAZON` 重启即可跳过清理。
- **完整还原**：SSH 执行 `/bin/sh /mnt/us/pw3-deamazon/deamazon.sh restore && reboot` 即 100% 恢复原厂状态。
