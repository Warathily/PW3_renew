# PW3 运行时盘点与阶段 3 方案

**决策**　采用 KUAL 手动启动、独立监督进程、KOReader 自带 LuaJIT + FFI 的单绘制进程。先跑通离线首页、文章页、前光和返回。阶段 4 再接入系统 curl 的短请求。以路线图 55–64、77–87 行及交互设计 7–19、21–38 行为验收边界。本文“存在”指归档或 USB 文件证据，未在真机加载或测速。

S 指 G:\Kindle改造\PW3_emmc_20261218\system-files.tar 内根，T 指同目录 system-files.txt 的行号。U 指 G:\Kindle改造\PW3_USB_20261218_232637\files，K=U/koreader，E=U/extensions/koreader。@ 为十六进制文件偏移。设备路径在 S 的条目前补 /，K 的设备根据 E/menu.json:11 为 /mnt/us/koreader。

## ABI 和运行时证据

|对象|离线依据与结论|
|---|---|
|系统 C 库|T:2603,2621,2638。S/lib/libc.so.6 的 tar 链接目标 libc-2.20.so，实体 @116bf0 含 `GNU C Library (GNU libc) stable release version 2.20`。动态加载器 /lib/ld-linux.so.3。|
|ARM ABI|S/lib/libc-2.20.so、S/usr/bin/curl、S/usr/lib/liblipc.so.1.0 与 K/luajit 的 ELF 标识为 7f 45 4c 46 01 01，@12 两字节 28 00，即 ELF32 小端 ARM。@24 的 e_flags 在前三者为 02 02 00 05，在 LuaJIT 为 00 02 00 05。按小端读为 0x05000202 和 0x05000200，EABI5，均含 EF_ARM_ABI_FLOAT_SOFT 位 0x200。手册 26、70–82 行与此一致。交叉编译使用 arm-linux-gnueabi 及匹配 2.20 的 sysroot，避免引入较新 GLIBC 符号和硬浮点调用约定。|
|Lua|T:5650,6651–6652 的 usr/lib/liblua.so、usr/bin/lua、usr/bin/luac，S/usr/bin/lua @1c262 为 Lua 5.1.4。K/git-rev:1 为 v2026.07.1，K/reader.lua:1 使用 ./luajit。K/luajit 为 350168 字节，@4eda4 含 LuaJIT 2.1.1783773675，另见 /lib/ld-linux.so.3 与 GLIBC_2.4 字符串。|
|LIPC|T:5491–5492,5803，S/usr/lib/liblipc.so 与 liblipc.so.1 均指向 liblipc.so.1.0，后者 @1d2e LipcOpen、@2632 LipcGetIntProperty。T:5015–5016,5023，S/usr/lib/lua/liblipclua.so 指向 liblipclua.so.1.0。K/frontend/device/kindle/powerd.lua:15–19 用 pcall 加载 liblipclua。T:6692–6698 列出 lipc-get-prop、lipc-set-prop、lipc-wait-event、lipc-probe 等。|
|基础库和工具|T:2601–2606,4891,4969,5532,5566 有 lib/libm.so.6、lib/libdl.so.2、lib/libpthread.so.0、usr/lib/libstdc++.so.6、usr/lib/libz.so.1。T:6120,6248,6536,6608,6645,6648,6680 有 usr/sbin/fbset、usr/sbin/eips、usr/bin 下的 awesome、xwininfo、xrandr、Xorg、powerd。|
|绘制与图片|T:4990–4991,5063–5064,5149–5150,5216–5218,5581,5606,5651,5683，S/usr/lib/ 下有 libcairo.so.2、libjpeg.so.8、libfreetype.so.6、libpng16.so.16，实体文件分别为 libcairo.so.2.11000.0、libjpeg.so.8.0.2、libfreetype.so.6.16.0、libpng16.so.16.36.0。文件后缀按原名记录。|
|KOReader 本地库|K/libs/ 实有 libblitbuffer.so、libfbink_input.so.1、libkoreader-input.so、libfreetype.so.6、libharfbuzz.so.0、libfribidi.so.0、libunibreak.so.7、libjpeg.so.8、libpng16.so.16、libsqlite3.so.0、libssl.so.60、libcrypto.so.57。K/setupkoenv.lua:1–9 设置 package.path、package.cpath 并要求 ffi/loadlib，K/ffi/loadlib.lua:57–63 处理本地模块。|
|中文字体|T:9164–9171，S/usr/java/lib/fonts/STHeitiMedium.ttf、STSongMedium.ttf 实体为 10538124、13012760 字节，同目录有粗体及 TC。T:10544–10547，S/var/local/font/mnt/zh-Hans_font/fonts/ 有 STKaiMedium.ttf、STYuanMedium.ttf 及粗体。K/fonts/noto/NotoSansCJKsc-Regular.otf 为 16412332 字节，文件头 OTTO。K/koreader.sh:197 给出 EXT_FONT_DIR。先使用一套中文字形，挂载字体是否可读和生僻字覆盖待测。|

### 联网条件

- T:6590,6609，S/usr/bin/curl @1ba34 含 `curl 7.86.0 (arm-none-linux-gnu)`，S/usr/bin/openssl @67fe4 含 `OpenSSL 1.0.2q  20 Nov 2018`。T:5067–5068,5586–5587,5608，S/usr/lib/libcurl.so.4.8.0 含 libcurl/7.86.0，@34ff、@350f 分别出现 libssl.so.1.0.0、libcrypto.so.1.0.0，@5a1c4 为 /etc/ssl/certs/ca-certificates.crt。
- T:2558–2561，S/etc/ssl/certs/ca-certificates.crt 的绝对链接目标 /etc/ssl/certs/ca-certificates-prod.crt 在包内有实体，228858 字节、144 个 PEM 证书起始标记。这不能证明私有 CA 已受信或现代服务端能协商成功。
- 按交互设计 7–13 行，阶段 4 独立启动系统 curl，隔离 K/libs 的 TLS 库，使用固定参数和受控资源标识。先在局域网验证时间、服务端身份、私有 CA、客户端证书与私钥加载、协议协商、拒绝未登记或撤销设备、越权、过期、断线与重复投送。私钥位置待设备权限实测，排除 USB 盘、网页、链接和日志。失败保持离线，不降级验证。休眠关闭请求，唤醒先恢复本地页面。未读取或改动服务端目录。

## KUAL 入口规范

E/config.xml:1–12 的根为 extension，information 下有 name、version、author、id。该扩展的版本 1.1，menus 下为 `<menu type="json" dynamic="true">menu.json</menu>`。E/menu.json:2–15 的顶层 items 含 name 为 KOReader、priority 为 0 的组，其 items 中与 PW3 对应的普通项原文如下。

```json
{
  "name": "Start KOReader",
  "if": "\"KindleVoyage\" -m!",
  "priority": 2,
  "action": "/mnt/us/koreader/koreader.sh",
  "params": "--kual",
  "status": false,
  "internal": "status Start KOReader"
}
```

E/menu.json:16–50 为 Voyage 条件项附 exitmenu=false，另有 --kual --framework_stop、--kual --asap。60–88 行用 ./bin/koreader-ext.sh 处理维护动作。实际普通入口直接调用 koreader.sh。K/koreader.sh:82–105 先消费 --kual 再解析第二开关。阶段 3 新建独立扩展，只保留一个手动启动项，新名称、路径和参数在实现时确定，不复用 KOReader 的维护动作或覆盖原扩展。

## 客户端实施顺序

1. **先验证可退出**。监督进程只负责单实例、记录初始状态、检查子进程和恢复。按同目录 system_lifecycle_report.md 的退出清单实现，任何接管失败都回原生，不自动循环拉起。先验收空白客户端的返回、异常中断和重复进入，再接 UI。跳过 KOReader 的更新、全局服务批量停止、口令和网络规则操作。
2. **隔离依赖**。以 /mnt/us/koreader/luajit 运行独立脚本，为本进程显式限定加载路径。按 K/setupkoenv.lua:1–9 的顺序处理 Lua 和 C 模块，先测试 ffi、liblipclua、字体和输入库能否加载。K/frontend/device/kindle/device.lua:632–696 依赖设备设置和框架，避免整体导入 reader.lua。只复用经核对的声明、输入与绘制模块，保留版本记录。升级后先跑加载与退出测试。
3. **单一输入和绘制者**。参照 K/ffi/framebuffer_linux.lua:86–139、K/ffi/framebuffer_mxcfb.lua:283–360,415–444,829–858 读取真实几何、管理 marker。输入优先扫描，独占成功且原生写屏静止才启用绘制。FreeType 按需栅格化，灰度页缓存，控件用 DU，正文试 REAGL，整页图片或残影明显时 GC16。每次最多一个在途更新，待绘只留最终页码，方向改变取消预排。前光按 UI 0–25 映射，页面与段落锚点先本地保存。
4. **开发取舍**。LuaJIT 便于直接迭代排版、事件和刷新策略，复用本机 ABI 与现有绑定。纯 C 需先搭 sysroot、编译部署和维护资源释放，适合后续实测超预算的解码或输入循环。FFI 结构错配可终止进程，因此监督与渲染分离。首版不同时加载整套阅读引擎与 WebKit。

## 内存与验收

以下是**设计配额**，没有运行样本。手册 34 行与交互设计 32–38 行给定 1072 × 1448，紧排行 8 位一页 1552256 B ≈ 1.4803 MiB，三页约 4.44 MiB。实际按行距乘高度，独立计入 framebuffer 映射及临时解码面。

|进程组合计，MiB|常驻|峰值|
|---|---:|---:|
|监督、LuaJIT、原生库与运行堆|10|13|
|帧映射、三页灰度与行对齐|7|8|
|字体驻留页、字形与排版|8|10|
|正文、索引和同步队列|4|5|
|图片缩放及临时面|3|12|
|网络子进程和 TLS|0|8|
|余量|8|8|
|合计上限|40|64|

阶段 2 先测同书页、字号、前光的 KOReader 基线。阶段 3 对冷启动、稳定阅读、连翻、图片、唤醒、退出反复采样，阶段 4 追加握手。按同一时刻监督、绘制、网络进程 VmRSS 求和取时间序列最大值，单进程 VmHWM 作旁证，避免把各自不同时刻峰值相加。共享页会重复计数，短峰会漏采，另记采样间隔和子进程退出时点。超额优先减预排、限制字形缓存与图片解码尺寸，再评估 C 模块。可重建缓存 ≤100 MiB，剩余低于 512 MiB 停预取，保留未同步进度。测量命令与仍需真机确认的行为见同目录生命周期报告末节。
