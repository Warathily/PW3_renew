# PW3 阶段 1 ｜ 从 KUAL 到原生首页

**适用范围**　固件 `5.16.2.1.1`（S/etc/prettyversion.txt:1），KOReader `v2026.07.1`（K/git-rev:1）。按路线图 55–64 行与交互设计 15–30 行，保留原厂启动，仅分析手动入口。以下是静态控制流，所有命令均未在设备上执行。

**定位规则**　相对 G:\Kindle改造，S 为 PW3_emmc_20261218/system-files.tar 内根，T 为同目录 system-files.txt。U 为 PW3_USB_20261218_232637/files，K 为 U/koreader，E 为 U/extensions/koreader。行号从 1 开始，二进制 @ 后为文件十六进制偏移。下文短名可直接展开。

|短名|来源|
|---|---|
|A、J、B|S/etc/xdg/awesome、S/usr/share/webkit-1.0/pillow/javascripts、S/etc/upstart|
|H、R|K/koreader.sh、K/reader.lua|
|D、P|K/frontend/device/kindle/device.lua、同目录 powerd.lua|
|I、G|K/frontend/device/input.lua、K/frontend/device/generic/device.lua|
|F、M、L|K/ffi/framebuffer_mxcfb.lua、K/ffi/mxcfb_kindle_h.lua、K/ffi/framebuffer_linux.lua|

## 生命周期

实线表示脚本与代码分支。虚线表示待测时序或尚待实现的阶段 3 保护。图中省略旧固件及非默认入口。

```mermaid
flowchart TD
    KUAL["KUAL · Start KOReader · --kual"] --> SH["包装脚本重执行 · 备份 fb0"]
    SH --> WM["禁用 Pillow · STOP awesome · 停服务 · 暂停 volumd"]
    WM --> START["reader.lua · LuaJIT · PW3 初始化"]
    START --> LIVE["前台循环"]
    LIVE --> IN["FBInk 扫描 · fdopen · 触控"]
    LIVE --> PAINT["mmap 绘制 · 区域更新 · marker 等待"]
    LIVE --> LIGHT["前光 LIPC · 真关灯补写 sysfs"]
    IN --> LIVE
    PAINT --> LIVE
    LIGHT --> LIVE
    LIVE --> SS{"进入屏保 · 支持自绘吗"}
    SS -->|是| OWN["显示自绘屏保"]
    SS -->|否| STOCK["按标志 CONT awesome"]
    OWN --> PRE["beforeSuspend · 抑制输入"]
    STOCK --> PRE
    PRE -.-> READY["readyToSuspend · 有计划才设 RTC"]
    READY -.-> SLEEP["suspending · 系统休眠"]
    SLEEP -.-> WAKE["resuming · wakeupFromSuspend"]
    WAKE -.-> OUT["OutOfSS · 关闭自绘或重新 STOP awesome"]
    OUT --> RES["afterResume · 恢复输入与前光 · 重绘"]
    RES --> LIVE
    LIVE -->|正常返回| EXIT["Device.exit · 关闭显示与输入"]
    EXIT --> CODE{"包装脚本收到 85 吗"}
    LIVE -->|子进程崩溃且父脚本存活| CODE
    CODE -->|是| START
    CODE -->|否| CLEAN["清理残留进程 · 恢复 volumd 与服务"]
    CLEAN --> BACK["CONT awesome · 回写帧 · 启用 Pillow · 启动 Home"]
    BACK --> ENDUI["清理临时状态 · 检查原生阅读与休眠"]
    LIVE -.-> LOST["包装脚本被杀 · 无通用清理保证"]
    LOST -.-> GUARD["阶段 3 独立监督 · 先撤销应用访问再逆序恢复"]
    GUARD -.-> ENDUI
```

## 原生前台由谁管理

1. **启动条件各自独立**。B/lipcd.conf:1–11 在 dbus 启动后运行 `lipc-daemon -f -p /etc/lipc-daemon-props.conf -e /etc/lipc-daemon-events.conf`。B/powerd.conf:4–15 与 B/appmgrd.conf:1–23 由 started lab126 触发，分别启动 `powerd -f` 和 `nice -n -1 appmgrd`，均配置 respawn。
2. **X 与屏保层**。B/x.conf:2–6,22–59 响应 x_should_start，运行 makexconfig，清旧 Xorg、awesome、blanket，按 ENABLE_KPP_BOOT 分支执行 `lxinit blanket -t`，两支均带 screensaver、langpicker、blankwindow，其中一支另带 splash。停止也杀三进程。S/usr/bin/lxinit @3774、@377c 含 awesome、Xorg，S/usr/bin/awesome @4ab90、@4ec60 含用法与 awesome/rc.lua。B/lab126_gui.conf:1–2 等 n_ready 和 langpicker_ready，随 stopping x 或 ota-update 停止。不能把停止整个 X 作业当成窗口切换。
3. **Java 层**。B/framework.conf:1–15,28–53 在 contentpack_font_ready 后检查 /mnt/us/DONT_START_FRAMEWORK，存在则停，否则设置框架标记、清旧 cvm 并执行 B/framework。该脚本 6–8,26–34,100,207,274 指定 /usr/java/bin/cvm、JAR 列表、`ch.ethz.iks.concierge.framework.Framework` 与 S/opt/amazon/ebook/bin/init.xargs。后者 2,10–12 从 /opt/amazon/ebook/lib 启动 portability-impl.jar、kaf.jar、WirelessHandler.jar。T:4575,4678,4685 列出 booklet/home.jar 和 home-assets.jar。仅据这些文件不能断言 Home 的 Java 实例是否在切换时销毁。
4. **菜单与状态栏**。B/pillow.conf:1–20 由 started lab126_gui 或 start_pillow 触发，以 framework 身份运行 pillowd -f。J/system_menu.js:17–20,32–37,112 以 nativeBridge.showMe() 显示，使用 nativeBridge.setLipcProperty 对 `com.lab126.appmgrd` 写 `start`，目标含 `app://com.lab126.browser`、`app://com.lab126.store`、`app://com.lab126.booklet.settings`。J/default_status_bar.js:475–517,575–596,646,851–861,950–955,985 订阅 appStateChange、appFailedInGo，向应用转发点击，按分钟更新时钟，完全遮挡持续 800 ms 后关计时。只遮住窗口无法据此证明已消除全部重绘。
5. **归属与退出**。A/rc.lua:39–40,130–155,250–297 处理 manage、unmanage、focus、unfocus。A/lab126_application_layer.lua:128–182,203–231,295–334 更新 g_activeApplicationWindow，检查 SS 层与 PC，发送 `titleBarVisiblityChange`（原拼写）、设置标题及 chrome。活动窗口移除时从焦点栈找下一窗口，找不到则置 nil。A/lab126_focus.lua:101–164,173–216 管理 client.focus 及历史，A/lab126_screensaver_layer.lua:44–55 跟踪 SS 窗口。窗口移除、焦点改变和进程终止需分别观测。

## KUAL 默认路径与互斥

- E/config.xml:9–11 → E/menu.json:2–15 → `/mnt/us/koreader/koreader.sh --kual`。H:6–42 复制脚本到 /var/tmp 后 exec，进入 KOREADER_DIR，载入 K/libkohelper.sh:4–11，以 /etc/upstart 存在判定 upstart。H:68–105,233,241–256 将 kpv_launch_count 设 0，保存 /dev/fb0 到 /var/tmp/koreader-fb.dump，版本比较使用前三段。
- H:256–280 本固件满足 ≥5.6.5 的 `lipc-set-prop com.lab126.pillow disableEnablePillow disable` 和 ≥5.7.2 的 `killall -STOP awesome`，跳过限于 <5.12.4 的标题栏 wmctrl 操作。H:302–306 的 STOP cvm 限 sysv。此路径直接写帧缓冲，不经 Awesome 创建普通前台应用窗口。暂停 WM 无法证明 Xorg 和所有客户都已停止写屏。
- H:78,296–313 逐个 stop `stored webreader kfxreader kfxview todo tmd rcm archive scanner otav3 otaupd`，存在配置时 `killall -STOP volumd` 抑制 USBMS（T:2516）。H:329–336 运行 ./reader.lua，R:1 指定 ./luajit。H:92–102,215–229,360–367 的 --framework_stop 另走 stop/start lab126_gui，只有此处短时忽略 TERM 再复原，--asap 仅改变等待策略。
- **型号与参数**。D:2177–2180 以设备码查 pw3_set。D:1018–1025,1408–1419 的 KindlePaperWhite3 继承 Kindle，model 为 KindlePaperWhite3，isTouchDevice、hasFrontlight 为 yes，canTurnFrontlightOff 为 no，display_dpi 为 300，touch_dev 为 /dev/input/event1。screen 用 `require("ffi/framebuffer_mxcfb"):new{device = self, debug = logger.dbg}`，powerd 用 `require("device/kindle/powerd")` 并传 device=self 与下表四项，再执行 Kindle.init(self)。手册 34 行给出 1072 × 1448，init 未写死尺寸。

|D:1412–1415|值|
|---|---|
|fl_intensity_files 单元素表|/sys/class/backlight/max77696-bl/brightness|
|batt_capacity_file|/sys/devices/system/wario_battery/wario_battery0/battery_capacity|
|is_charging_file|/sys/devices/system/wario_charger/wario_charger0/charging|
|hall_file|/sys/devices/system/wario_hall/wario_hall0/hall_enable|

D:632–666,677–696 检查深睡条件、建立 Input、调用 openInputDevices、按已有偏好处理霍尔开关后进入 Generic.init。D:536–590 优先 fbink_input_scan，匹配触屏、缩放板、翻页键、Home、方向键和边框触击，命中则 fdopen；扫描失败且有 touch_dev 才开 event1，无首选节点时才开 event0 和 event1。另开 fake_events。I:242,369–372 接入原生库。

**独占证据**　K/ffi/linux_input_h.lua:6 的 EVIOCGRAB = 1074021776 = 0x40044590。在 K/libs/libkoreader-input.so 的 Thumb 指令中，@210a 起 `44 f2 90 51 01 22 c4 f2 04 01` 将 r1 组合为 0x40044590、r2 置 1，@2116 BLX 到 0x1310。@1ba8 起同一请求、r2 为 0，@1bb6 调相同入口。PLT @1310 取 0x1318 + 0x3000 + 0xd88 = 0x50a0，对应 .rel.plt 零基第 37 项 ioctl。证明存在申请和释放路径，无法从常量或静态调用证明每个 fd 成功独占。阶段 3 应在取得输入独占且确认原生刷新静止后才开放绘制，失败立即回退。

## 显示与刷新

- L:14,86–113,128–139 读取 /dev/fb0 的 FBIOGET_FSCREENINFO 和 FBIOGET_VSCREENINFO，以 line_length × yres 计算可见映射长度，mmap 后按 xres、yres、bits_per_pixel 和行距创建 BlitBuffer。手册 3.2 的 8 位灰度对应 TYPE_BB8，每像素 1 B，禁止据此固定实际 stride。L:268–282 解映射并关 fd。
- D:387–410,1018–1025 继承 isREAGL=yes、isZelda/isRex/isMTK=no。F:829–865,916–920,933–941 选择 refresh_k51、Carta 完成等待、提交等待、struct mxcfb_update_data 和 TEMP_USE_AUTO=4097。M:35,40,72–82 的结构依次是 update_region、waveform_mode、update_mode、update_marker、hist_bw_waveform_mode、hist_gray_waveform_mode、temp、flags、alt_buffer_data。
- F:283–285,316–360,415–444 先裁边和转物理坐标，按条件等待前一提交或完成，写 left/top/width/height、波形、模式及 marker，C.ioctl 提交。M:4–19 定义 PARTIAL=0、FULL=1。**REAGL 会提升到 FULL 并等待完成，但矩形仍按请求区域提交**。F:483–511 对 DU 设置 EPDC_FLAG_FORCE_MONOCHROME=2，REAGL 两个直方图字段均用该波形。提交失败处记录错误，阶段 3 需停止继续写入并处理失败。

|M:111–120 的 ioctl|请求值|代码位置|
|---|---|---|
|MXCFB_SEND_UPDATE|0x4048462e|F:425,511|
|MXCFB_WAIT_FOR_UPDATE_SUBMISSION|0x40044637|F:244–249,316–330|
|MXCFB_WAIT_FOR_UPDATE_COMPLETE|0xc008462f|F:236–241,439–444,814–819|

M:6–19 与 F:795–812,841–858 对照，快速反馈 DU=1，全刷 GC16=2，UI 和 flashui 用 GC16_FAST=3，专用 A2=4，普通 partial 用 REAGL=8，夜间 GL16_INV=11、夜间闪刷 GC16。GL16=5、GL16_FAST=6、AUTO=257 也有定义。不要套用 M:134 起的 MTK 常量。

## 前光、休眠与唤醒

1. P:8–25,78–110,122–145,236–237 用 liblipclua 初始化 com.github.koreader.kindlepowerd。PW3 的 UI 上限由 24 加到 25，正值 1–25 减一后写 com.lab126.powerd 的 flIntensity。真关灯写 0 并补写 brightness 为 0。读到 LIPC 0 时按 sysfs 区分关和最低亮度，正值加一。无句柄会读 sysfs，不能从此推出普通正亮度也有 sysfs 写回。P:178–223 处理电量、充电与霍尔。
2. D:868–897、P:240–253,311–325 的主动 Suspend 写 powerButton=1，无句柄走 powerd_test -p；重置空闲计时写 touchScreenSaverTimeout=1。手册 99–102 行的 preventScreenSaver 与此用途不同。S/usr/bin/powerd @297a9、@297cd 含 preventScreenSaver、flIntensity。H、D、P 中未见默认入口设置 preventScreenSaver，阶段 3 保留原值，避免常驻阻止休眠。
3. S/usr/bin/powerd @2b7c1、@28a10、@2d41b、@2bdff、@2d3b1、@24d8c 分别出现 goingToScreenSaver、readyToSuspend、suspending、resuming、wakeupFromSuspend、outOfScreenSaver。K/libs/libkoreader-input.so @36f4、@391c 的 lipc-wait-event 及事件列表仅见 `goingToScreenSaver,outOfScreenSaver,exitingScreenSaver,charging,notCharging,wakeupFromSuspend,readyToSuspend`。I:285–294、D:838–897 将 10000/10001/10002 映射 IntoSS/OutOfSS/ExitingSS，10030/10031 映射 WakeupFromSuspend/ReadyToSuspend。未把 suspending、resuming 当作已证实的直接订阅。
4. D:329–352,527–533,744–774 查 blanket 模块的 ad_screensaver 标志。有自绘能力则 setup/show，否则按标志恢复 awesome，设置屏保态。P:323–332 → G:1094–1116 抑制和恢复输入。P:54,248–307 仅在支持自绘且有句柄时安装实际唤醒处理，有未来闹钟才在 ReadyToSuspend 写 rtcWakeup 剩余秒数，过期则移除。唤醒后延迟 15 秒检查 state 与计划任务。
5. D:777–832 退出自绘屏保时按关闭结果请求下一轮全刷，原生分支重新 STOP awesome 并安排 3 秒后全刷。P:328–346 清电量缓存、调用 _afterResume，tickAfterNext 重申亮或灭。D:632–658,790–811 的深睡判断依赖 falconblk、appreg 与恢复记录，不能断定本机本次进入深睡。

## 退出与失效边界

- **正常**。R:308,328 → D:2036–2072 的 KindleTouch.exit 别名。若持有替代框架句柄则 reload screensaver 并关闭（D:369–383），P:354–358 关 LIPC。G:659–676 恢复初始硬件反色、关闭显示、保存设置、teardown 输入，I:410–415 调 closeAll。特殊广告分支还会恢复 WM 并 fakeTapInput。未见一律复原启动前前光值的承诺。
- **父脚本仍在**。H:329–354 只在返回值 85 时循环，其他返回含子进程异常均继续，按名称清理残留 reader.lua 并按标记 CONT volumd。H:370–395 逐个 start 服务、`killall -CONT awesome`、回写帧并移除 dump、`lipc-set-prop com.lab126.pillow disableEnablePillow enable`、`lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home`。这是返回首页的请求，未保证回到先前书页。脚本未逐项保存服务原状态，WM 恢复先于回写帧，存在并发窗口。
- **父脚本丢失**。H:200–212,416–430 还涉及 UDP 8134 规则和 userpasswdenabled 标记的临时更改与恢复。H:221–227 没有覆盖整个生命周期的 EXIT/INT/TERM 清理。包装进程被强杀后，原生进程暂停、Pillow 禁用、服务、口令标记与规则都需排查。子进程崩溃还会绕开 Lua 的退出逻辑。
- **阶段 3 设计**。由独立监督进程持有单实例锁，先记录原始 PID、运行态、前光双值、显示模式和改动清单。只恢复本次确实改变的项目。正常、信号和子进程失败共用幂等清理，停止绘制并收尾在途更新、关闭输入和映射、恢复显示与前光、恢复服务和 WM、启用原先开启的 Pillow、请求 Home。监督进程丢失需另有外部观察者接管，未验证前不得自启。禁止照搬全局杀进程、修改口令和放行端口。

## 需真机 SSH 确认清单

以下只读命令供阶段 2 使用。分别在原生、现有 KOReader、唤醒、返回首页后取样。状态查询失败保留错误。命令依据为 T:1214–1299,4794,6120,6590,6608–6609,6692–6697，B/env:7–8，S/usr/bin/lipc-get-prop @e1a、lipc-probe @1798、lipc-wait-event @1d67 用法。避免公开窗口标题与个人数据。

**① 启动、窗口与服务**　比较 PID、进程暂停标志 T、窗口树、服务是否恢复。X 未授权时记录失败，不改权限。

```sh
uname -a
cat /etc/prettyversion.txt
for j in x lab126_gui framework pillow powerd lipcd appmgrd volumd stored webreader kfxreader kfxview todo tmd rcm archive scanner otav3 otaupd; do status "$j"; done
for p in $(pidof Xorg awesome pillowd cvm volumd reader.lua luajit); do
  grep -E '^(Name|Pid|State|VmRSS|VmHWM):' /proc/"$p"/status
  ls -l /proc/"$p"/fd | grep -E '/dev/input/|/dev/fb0'
done
DISPLAY=:0.0 xwininfo -root -tree
lipc-probe com.lab126.winmgr com.lab126.appmgrd com.lab126.pillow com.lab126.blanket
```

**② 显示、触控与前光**　核对设备名、Handlers、尺寸、深度、行距、前光最低档与关闭值。只读 fd 列表不能证明独占成功。后续受控测试需记录 grab 返回、原生误触、竞争重绘、残影及触到首帧和稳定耗时，未完成互斥验证前不启动新绘制端。

```sh
cat /proc/bus/input/devices
ls -l /dev/input /dev/fb0
fbset -i
cat /sys/class/backlight/max77696-bl/brightness
cat /sys/devices/system/wario_battery/wario_battery0/battery_capacity
cat /sys/devices/system/wario_charger/wario_charger0/charging
cat /sys/devices/system/wario_hall/wario_hall0/hall_enable
lipc-probe com.lab126.powerd
lipc-get-prop -i com.lab126.powerd flIntensity
lipc-get-prop -i com.lab126.powerd preventScreenSaver
lipc-get-prop -s com.lab126.powerd state
```

**③ 电源事件**　另开会话限时监听，比较自然超时、电源键、合盖的事件顺序和恢复结果。SSH 断开或监听超时不能证明事件未发出。

```sh
lipc-wait-event -m -t -s 180 com.lab126.powerd goingToScreenSaver,readyToSuspend,suspending,resuming,wakeupFromSuspend,exitingScreenSaver,outOfScreenSaver
```

**④ 运行时与恢复验收**　核对时钟、TLS 后端、证书路径、解释器和字体。未来应用的进程名确定后需计入监督、渲染和网络子进程。阶段 3 还需在有独立救援途径的条件下分别验收正常退出、子进程异常、包装进程中断，逐项复查原生触控、开书翻页、前光、锁屏和再次唤醒。只读探测无法替代故障试验或 mTLS 握手。

```sh
date -u
curl -V
openssl version -a
ls -l /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates-prod.crt
ls -l /usr/java/lib/fonts/STSongMedium.ttf /usr/java/lib/fonts/STHeitiMedium.ttf /mnt/us/koreader/fonts/noto/NotoSansCJKsc-Regular.otf
/mnt/us/koreader/luajit -v
```
