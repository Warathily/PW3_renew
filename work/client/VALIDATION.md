# PW3 OS 真机验证 · 2026-12-19

在 work/client 下运行 `python -B tests/device.py`，通过 SSH 标准输入和 package.preload 载入工作区源码。设备 BusyBox 的 sh -n、LuaJIT 单测、应用自检、curl -q -V 和离屏渲染均成功退出。未覆盖设备程序、配置或阅读数据。

~~~text
21 tests passed
--self-test
LuaJIT 2.1.1783773675 arm
1072 1448 8 1088
--smoke-render
local_txt=11
pages=14 pagination_cpu_ms=37.88
Lua_KiB=2607.4 buffer_bytes=1552256
VmHWM: 9352 kB
VmRSS: 8364 kB
~~~

原有 13 组测试保留，新增 8 组覆盖配置持久化与时区、扫描与书架合并、UTF-8 重排、导航与控制中心、下拉与阅读菜单、休眠与重复唤醒、分时定位和本地进度隔离。配置写入使用内存文件替身。离屏运行使用真机字体、真实 TXT、内存进度库和模拟触点，并检查示例文章的进度跳转。

内存仅代表离屏进程的一次样本。真实触控、前光、物理休眠唤醒、切换原生、重启、在线同步和长时间多进程内存尚未在新版上实测。

## 升级前离线验证记录 · 2026-12-19

工作目录为 G:\Kindle改造\work\client。仅在本机运行。没有部署到 Kindle，也没有连接生产服务。

|检查|结果|
|---|---|
|Windows Python 3.12、Lupa 2.9、LuaJIT 2.1.1795877850|12 个运行模块和 1 个测试脚本全部通过 loadfile 编译|
|Git Bash --posix -n、原始字节检查|监督脚本语法通过，CR 字节数 0。设备 BusyBox ash 由部署时 sh -n 复核|
|KUAL|XML 与 JSON 解析通过，单启动项|
|tests/run_tests.lua|13 组全部通过，覆盖 Unicode JSON、跨块转义、字号与反向预排、长文、队列与并发翻页、两种 409 选择、设备与版本隔离、冲突中的最新进度、LRU 和预取阈值、curl 参数及退避、三种触控输入与去抖、离屏裁剪与全刷周期|
|临时文件测试|真实文件分块写入 80,005 字节，191 页，去除两个换行后正文 80,003 字节，重新打开存储后待同步 char_offset 为 420|
|监督脚本模拟|替换设备路径、LIPC 和进程控制命令为本地替身。子进程退出码 0 与 17 均依次观察到 disable、STOP、CONT、enable、flIntensity 7、Home，屏幕文件与亮度 49 恢复，锁清除。异常日志含 exit=17 stage=reader|
|部署|PowerShell -WhatIf 及命令替身演练通过，未执行真实 SSH/SCP|
|声明检查|使用备份 KOReader 的 FFI 声明，按 linux_arm 分支加载，mxcfb_update_data 大小 72 字节。主机仍为 x64，没有执行设备 ioctl|
|离屏绘制|主机测试临时将 FreeType 路径与首选字体替换为 Windows libfreetype.dll 和 simsun.ttc，使用备份 freetype_h.lua。首页和 80 段示例正文绘制完成。一次样本为 17 页、分页计时 3 ms、Lua 堆 2937.4 KiB、灰度缓冲 1,552,256 字节|

## 边界

- 固定证书目录，私钥不进入部署清单。curl 参数数组限制 HTTPS，使用 CA、客户证书、私钥、TLS 1.2 和 5/15 秒超时，调用前清除 LD_LIBRARY_PATH。未执行真实 TLS 握手。
- 字形缓存上限 512，正文分块落盘，分页按 8192 字节窗口读取。图片灰度解码上限 1200 万像素，解码时另占最多约 11.45 MiB 像素内存。100 MiB 仅计可淘汰正文与图片。待同步进度与书目不参加淘汰。
- 主机 Lua 堆不包含全部原生分配和子进程。未测得 PW3 常驻或峰值内存，不能据此确认 40/64 MiB 达标。设备交互、驱动时序、证书、睡眠、故障恢复与性能验收步骤见 README.md。
