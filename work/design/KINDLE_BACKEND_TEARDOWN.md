# Kindle PW3 后端架构拆解与 PW3 OS v2.0 设计决策

**固件 5.16.2.1.1 · 面向本地阅读与可选同步**

**建议先交付可离线打开的持久书库和可恢复的阅读会话。** 保留原厂启动、设备管理和休眠链。书架只查本地一页数据，扫描、封面与网络都退出首屏等待路径。第一阶段不以停止 Java 框架换内存，先测自研后端的独立开销。

证据范围以 `work/` 为根。下文配置名及清单均指 `teardown_snapshot/backend/`。阶段一指 `phase1-analysis/system_lifecycle_report.md` 和 `runtime_inventory.md`，阶段二指 `phase2-baseline/baseline_report.md` 和 `probe_raw.txt`。阶段一描述的接管逻辑属于 KOReader，阶段二是其运行时的一次采样。任务书限定的目录不含自研源码。全文未连接设备或执行配置。所有新增表、预算、阈值和验收条件均为 v2.0 提案。

## 1. Kindle 后端整体分层架构

实线表达已见启动条件、设备访问或数据归属，箭头省略部分前置条件。虚线表达功能关联，调用协议或具体读写方快照未覆盖。

```mermaid
flowchart BT
  subgraph HW["硬件抽象与内核"]
    disp["display · EPDC /dev/fb0"]
    inp["touch · /dev/input/event1"]
    energy["前光 / 电池 / 霍尔 · battery / fuelgauge"]
    power["powerd"]
    wifi["wifim / wifis / wifid"]
    vol["volumd · 用户卷"]
    energy -.-> power
  end
  subgraph BUS["IPC 与网络控制"]
    db["D-Bus 系统总线"] --> lip["lipcd · 属性与事件"]
    net["cmd · 无线开关"]
    wifi -.-> net
    net --> lip
    power --> lip
    vol --> lip
  end
  subgraph CAT["内容与索引"]
    scan["scanner · 多目录能力"]
    cc["cc.db · Entries"]
    meta["标题 / 署名 / 合集 / 最近访问 / 进度 / 封面 URI"]
    marks["标注与书签 · 物理存储未见"]
    vol -.-> scan
    scan -.-> cc
    cc --> meta
    marks -.-> cc
  end
  subgraph APP["框架与渲染"]
    gui["lab126_gui"] --> fonts["contentpack_font_ready"]
    fonts --> java["framework / cvm / Concierge"]
    java -.-> book["booklet · Home / Reader"]
    java --> setup["framework_setup · framework_ready"]
    setup --> scan
    setup --> store["stored / mesquite"]
    gui --> kpp["KPPMainApp · Home / Library"]
    setup --> kpp
    fonts --> web["webreader"]
    win["Xorg / Awesome / Blanket"]
    lip --> setup
    meta -.-> kpp
    meta -.-> book
    disp --- win
    inp --- win
    kpp -.-> win
    book -.-> win
    web -.-> win
  end
```

### 1.1 启动顺序决定了能拆到哪一层

1. **先达到可用硬件状态。** `system.conf` 启动 udev。文件系统链经 keys、var_local、pdata 到 userstore。display 与 touch 等待 `mounted_varLocal` 和 `loaded_modules_dependencies`。battery 等待 `display_ready` 与 `mounted_userstore`，保证异常时可显示提示。system_setup 还要等触控、通信和按键模块条件。fuelgauge 只在指定板型条件成立时改设备标志，不能当作电量采样服务。
2. **总线启动与业务就绪是两个时间点。** dbus 等 `devcap_ready`，lipcd 等 `started dbus`，dbus 的启动后脚本在 OTA 作业运行时跳过 `dbus_ready`。demd 等该事件。lab126 要同时满足 `started system_setup_after_shpm` 与 `started demd`，再带起 powerd、cmd、wifid、volumd、appmgrd 等。它们共享触发点，不能推导彼此已就绪。
3. **显示会话有独立监督。** x_prelaunch 和 wi 均涉及 dynconfig、dbus 与 `x_should_start`。x 经 lxinit 管理 Blanket、Awesome 和 Xorg。lab126_gui 等 `n_ready` 与 `langpicker_ready`。x_monitor、lab126_gui_monitor 对异常停止有恢复动作。现场的 `pw3os.conf` 在图形组启动后才检查并执行 `/mnt/us/pw3reader/pw3os-boot.sh`，图形组停止也会触发它退出。直接拆图形组会破坏当前入口。
4. **框架就绪晚于进程创建。** contentpack_fonts_dependency 查询 `com.lab126.contentpackd fontsMountedState` 并等待 `fontsMounted`，发出 `contentpack_font_ready`。framework 检查 `/mnt/us/DONT_START_FRAMEWORK`，正常分支由同名脚本启动 `/usr/java/bin/cvm` 和 `ch.ethz.iks.concierge.framework.Framework`。framework_setup 含等待 `com.lab126.kaf FrameworkStarted`、查询 `frameworkStarted` 和超时处理的路径。scanner 在 `framework_ready` 后读取 `multifolder` 能力，以 framework 身份启动，随框架停止。注释明确说明 Reader 未初始化会影响 MOBI 请求。扫描如何检测变化、写入目录和构建全文索引，快照未覆盖。
5. **应用有多条执行路径。** 阶段一记录 Pillow 通过 `com.lab126.appmgrd start` 路由应用。booklet JAR 证明模块存在，切换时对象销毁策略快照未覆盖。kppmainapp 注册主应用、商城和默认首页，执行 `/app/bin/KPPMainApp`，配置 respawn 和停止后的 `/app/bin/KPPMainAppCrashRecovery`。清单列出 HBC 和原生库，未展示绑定调用。配置中重复的 start/stop 指令按原文保留，实际解析优先级快照未覆盖。stored 在框架就绪后借 `mesquite_functions` 执行 `/usr/bin/mesquite -d com.lab126.stored`，用 10 秒区分快速失败，停止时发事件。不能据此将所有阅读格式归入 Mesquite。

### 1.2 设备接口与接管边界

|对象|证据和 v2.0 接法|
|---|---|
|显示与触控|阶段一给出 1072 × 1448 可视尺寸，阶段二测得 8 bpp、虚拟 1088 × 6144、行距 1088 字节。按运行时 line_length 定位行，裁剪脏矩形后提交 MXCFB_SEND_UPDATE，按 marker 等待完成。REAGL 的 FULL 模式仍可限定矩形。提交失败停止写屏并恢复。触摸为 cyttsp4_mt，进入时独占 event1，退出释放。event0 是电源键。|
|电池与前光|阶段一的 PW3 适配将界面 1–25 减一写入 `com.lab126.powerd flIntensity`，关灯另写 `/sys/class/backlight/max77696-bl/brightness` 为 0。读值为 0 时结合该节点区分最低档与熄灯。阶段二的 7 与 49 是不同量纲。|
|电量、充电、霍尔|只读 `/sys/devices/system/wario_battery/wario_battery0/battery_capacity`、`/sys/devices/system/wario_charger/wario_charger0/charging`、`/sys/devices/system/wario_hall/wario_hall0/hall_enable`。阶段二分别为 92、1、1，最后一项表示使能，不能据此判定合盖。|
|IPC 与联网|沿用 lipcd 配置的属性与事件通道，阶段一记录 liblipclua。framework_setup 可见 `com.lab126.cmd wirelessEnable`。只读开关后按需尝试连接，开关开启不保证服务可达。wifid 的专用属性快照未覆盖，驱动和认证留给系统。|
|卷管理|asr_setup 读 `com.lab126.volumd userstoreIsAvailable`，chroot 和 userstore 读 `driveModeState`。仅在卷可用且确认本地持有时访问，状态未知则暂停。导出前释放句柄，重挂后重新枚举。导出前通知契约快照未覆盖，未验证前禁止在导出期间并发写入。|

阶段二原始记录第 21、44–70 行说明 Upstart 显示 running 时 volumd 仍可处于 T 状态。Awesome 也暂停，Xorg 仍持有显示和触摸设备。阶段一包装脚本会暂停部分组件、返回时重启服务并请求 `app://com.lab126.booklet.home`。v2.0 应记录接管前状态，仅恢复本次更改，单独监督异常退出。回到首页不保证恢复原书页。

## 2. 全量后台服务分级清单

### 2.1 Upstart 全部 119 份配置

🔴 **24 项**从自研应用彻底舍弃，含原厂生态和产品范围外的工具。🟢 **78 项**保留系统实现或兼容依赖，按硬件和原开关启用。🔵 **17 项**重建本地能力，原件仍可供原厂界面使用。分级指产品依赖，不能作为设备删停清单。尤其是 demd、dynconfig 和职责未公开的作业，快照没有证明永久停用安全。pw3os、pw3os-ssh 属于现场定制。任务、事件汇合点和常驻进程分列同表，数量不等于并发进程数。

以下条件摘自各文件顶层有效指令，不展开脚本内判断。未见独立 `adviewer`、`whispersync` 作业，广告有 JAR 证据，不能把 whisperstore 等同于 Whispersync。二者的产品能力均归 🔴，不接入广告和原厂云同步。DRM 仅见目录标志，受保护内容不进入自研解析管线。

|配置文件|级别|职责、取舍或依赖|触发条件原文|
|---|---|---|---|
|`appmgrd.conf`|🟢|应用路由，保留首页回退入口|`start on started lab126`<br>`stop on stopping lab126`|
|`archive.conf`|🔴|低优先级 archive 进程，归档对象快照未覆盖，本地库独立管理|`start on started lab126`<br>`stop on stopping lab126`|
|`asr_bt_reboot.conf`|🔵|重启后蓝牙辅助入口，按需恢复|`start on started lab126_gui and winmgr_ready or trigger_asr_bt_reboot`|
|`asr_bt_userstore.conf`|🔵|用户卷可用后重检辅助入口|`start on user_store_available`|
|`asr_setup.conf`|🔵|音频与卷事件协调，改为按需启用|`start on blanket_loaded_langpicker or audio_device_detected or langpicker_load_complete or user_store_available`<br>`stop on stopping x`|
|`asr.conf`|🔵|等待语音引擎并管理 ASRMode，重做辅助阅读会话|`start on start-asr`<br>`stop on stopping x or stopping audiomgrd or stop-asr or audio_device_disconnected or stopping acsbtfd`|
|`audiomgrd.conf`|🟢|按需音频管理，仅音频场景|`stop on stopping acsbtfd`|
|`battery.conf`|🟢|显示与用户卷就绪后处理电池异常和提示|`start on display_ready and mounted_userstore`|
|`bootactions_monitor.conf`|🟢|监督启动动作异常，保留恢复链|`start on (stopped bootactions RESULT!=ok)`<br>`stop on stopping x`|
|`bootactions.conf`|🟢|X 启动动作，保留就绪通知|`start on x_setup_ready or start_bootactions`<br>`stop on stopping x`|
|`btd.conf`|🟢|按需蓝牙进程，随硬件能力保留|未列自动条件|
|`btfd.conf`|🟢|蓝牙前端调度，保留按需启动关系|`start on started lab126`<br>`stop on stopping lab126`|
|`chroot.conf`|🟢|根文件系统只读恢复相关处理，交系统维护|`start on framework_ready `|
|`clickstream_logging.conf`|🔴|记录设备指标，本地阅读无需上报|`start on framework_ready`|
|`cmd.conf`|🟢|连接管理，读取无线开关|`start on started lab126`<br>`stop on stopping lab126`|
|`console.conf`|🟢|串口控制台，沿用系统策略|`start on started system `|
|`contentpack_fonts_dependency.conf`|🟢|等待字体挂载并释放框架启动条件|`start on started lab126_gui`<br>`stop on stopping lab126_gui`|
|`contentpackd.conf`|🟢|内容包服务，原框架依赖字体状态|`start on started lab126_gui`<br>`stop on stopping lab126_gui`|
|`cron.conf`|🟢|系统定时任务，保留原调度|`start on started system`<br>`stop on stopping system`|
|`dbus.conf`|🟢|系统消息总线，LIPC 前置|`start on devcap_ready`<br>`stop on stopping system_setup`|
|`demd.conf`|🔴|总线就绪后启动且阻塞 lab126，业务快照未覆盖，新应用不调用，原启动链必须保留|`start on dbus_ready`<br>`stop on stopping lab126`|
|`devcap.conf`|🟢|设备能力服务，保留总线启动条件|`start on started system_setup`|
|`deviced.conf`|🟢|设备事件及 OTG 协作，依赖电源|`start on started powerd`<br>`stop on stopping powerd`|
|`display.conf`|🟢|加载电子墨水显示驱动|`start on mounted_varLocal and loaded_modules_dependencies`|
|`dmld.conf`|🔴|框架期 dmld 进程，业务快照未覆盖，无已证本地接口|`start on framework_ready`<br>`stop on stopping framework`|
|`dpmd.conf`|🔴|系统期 dpmd 进程，业务快照未覆盖，无已证本地接口|`start on started lab126`<br>`stop on stopping lab126`|
|`dynconfig.conf`|🔴|原厂动态配置，新设置本地化，保留 X 前置|`start on started lab126`<br>`stop on stopping lab126`|
|`fastmetrics.conf`|🔴|指标进程，本地阅读无需此管线|`start on framework_ready`<br>`stop on stopping framework`|
|`ffsd.conf`|🔴|注册超时与广播流程，离线库无需注册，保留框架状态查询|`start on langpicker_ready`<br>`stop on stopping lab126`|
|`filesystems_keys.conf`|🟢|文件系统启动链中的密钥阶段|`start on started filesystems`<br>`stop on stopping filesystems`|
|`filesystems_nh.conf`|🟢|挂载 nh 分区|`start on mounted_varLocal`<br>`stop on stopping filesystems`|
|`filesystems_pdata.conf`|🟢|pdata 阶段，用户卷前置|`start on started filesystems_var_local`<br>`stop on stopping filesystems`|
|`filesystems_setup.conf`|🟢|汇合本地卷与用户卷|`start on started filesystems_userstore and started filesystems_var_local`<br>`stop on stopping filesystems`|
|`filesystems_userstore.conf`|🟢|用户存储准备|`start on started filesystems_pdata # and display_ready`<br>`stop on stopping filesystems`|
|`filesystems_var_local.conf`|🟢|本地持久卷和原厂库维护|`start on started filesystems_keys`<br>`stop on stopping filesystems`|
|`filesystems.conf`|🟢|文件系统加载顺序控制|`start on started system and loaded_fuse and started syslog `|
|`framework_setup.conf`|🔵|等待框架信号并发就绪事件，新应用独立报告就绪|`start on started framework`<br>`stop on stopping framework`|
|`framework.conf`|🔵|启动 Java 框架，新建轻量会话|`start on contentpack_font_ready`<br>`stop on stopping lab126_gui`|
|`fuelgauge.conf`|🟢|板型条件下设置 dev_flags，原样保留|`start on started filesystems`|
|`home_wait.conf`|🟢|等待首页并恢复 ondemand，保留启动性能策略|`start on dbus_ready`|
|`iohwlogs.conf`|🟢|硬件日志相关作业，留在系统侧|`start on started filesystems_var_local`|
|`ivona_ttsd.conf`|🔵|语音合成，按需加载|`start on start-asr or start-ivona`<br>`stop on stopping asr or stop-ivona or stopping acsbtfd`|
|`kb.conf`|🔵|键盘，重做输入界面|`start on started lab126_gui or started langpicker`<br>`stop on stopping lab126_gui`|
|`kfxreader.conf`|🔴|专有阅读进程，自研格式范围不含 KFX|`start on started lab126_gui`<br>`stop on stopping lab126_gui`<br>`start on framework_ready`<br>`stop on stopping x`<br>`stop on stopping framework`|
|`kfxview.conf`|🔴|专有视图作业，不承接 KFX|`start on started lab126_gui`<br>`stop on stopping lab126_gui`<br>`start on framework_ready`<br>`stop on stopping x`<br>`stop on stopping framework`|
|`kindle.conf`|🟢|启动汇合目标，保留关机协调|`start on started poll_daemons and started kb and started pillow and started cmd`|
|`kmc.conf`|🟢|Bridge companion，本机扩展维护，隔离于阅读逻辑|`start on framework_ready`<br>`stop on stopping framework`|
|`kppmainapp.conf`|🔵|主应用注册和崩溃恢复，重做书架入口|`start on started lab126_gui`<br>`stop on stopping lab126_gui`<br>`start on framework_ready`<br>`stop on stopping x`<br>`stop on stopping framework`|
|`lab126_gui_monitor.conf`|🟢|图形组故障监督，防止误触发|`start on (stopped kb RESULT!=ok) or (stopped framework RESULT!=ok) or (stopped framework_setup RESULT!=ok)`<br>`stop on stopping x`|
|`lab126_gui_setup.conf`|🟢|框架和界面就绪汇合|`start on framework_ready and started kb and started pillow`|
|`lab126_gui.conf`|🟢|图形作业组，自研启动仍依赖|`start on n_ready and langpicker_ready`<br>`stop on stopping x or ota-update`|
|`lab126.conf`|🟢|非图形服务汇合点|`start on started system_setup_after_shpm and started demd`<br>`stop on stopping dbus or ota-update`|
|`langpicker.conf`|🟢|语言选择与图形启动门控|`start on x_setup_ready and blanket_loaded_langpicker and bootactions_ready`<br>`stop on stopping x`|
|`last_debug_info.conf`|🟢|上次调试信息作业，系统侧保留|`start on started filesystems_var_local`|
|`lipcd.conf`|🟢|属性与事件守护进程|`start on started dbus`<br>`stop on stopping dbus or ota-update`|
|`maruinstall.conf`|🔴|安装任务，本地阅读不接管安装|未列自动条件|
|`mcsd.conf`|🟢|手动运营商选择，仅蜂窝分支|`start on started wand`<br>`stop on stopping wand`|
|`migrate_db.conf`|🔵|目录数据库迁移，自建事务迁移|`start on migrate_DB`<br>`stop on stopping filesystems`|
|`modules.conf`|🟢|驱动模块加载|`start on mounted_fs_loopbacks`|
|`monitor_wand_threads.conf`|🟢|蜂窝线程监控，仅随 wand|`start on started wand`<br>`stop on stopping lab126`|
|`n_setup.conf`|🟢|nh 就绪处理，保留图形依赖|`start on mounted_nh`<br>`stop on stopping filesystems_nh`|
|`network.conf`|🟢|网络与防火墙初始化|`start on started system`<br>`stop on stopping system`|
|`ota-update.conf`|🔴|原厂升级入口，阅读应用不发起系统升级|未列自动条件|
|`otaupd.conf`|🔴|升级守护进程，沿用系统维护边界|`start on started lab126`<br>`stop on stopping lab126`|
|`otav3.conf`|🔴|原厂版本更新进程，新应用无需接入|`start on started lab126`<br>`stop on stopping lab126`|
|`perfd.conf`|🟢|性能服务，保留系统策略|`start on dbus_ready`<br>`stop on stopping lab126`|
|`phd.conf`|🔴|phone home，离线书库无回传需求|`start on started cmd`<br>`stop on stopping cmd`|
|`pillow.conf`|🔵|菜单层，重做遮挡和恢复|`start on started lab126_gui or start_pillow`<br>`stop on stopping lab126_gui`|
|`poll_daemons.conf`|🟢|pmond 监督，保留框架健康管理|`start on framework_ready`<br>`stop on stopping framework`|
|`powerd.conf`|🟢|休眠、空闲、前光控制|`start on started lab126`<br>`stop on stopping lab126`|
|`prereg.conf`|🟢|注册库准备，保留应用路由|`start on mounted_varLocal`<br>`stop on stopping filesystems`|
|`printklogs.conf`|🟢|内核日志，系统侧保留|`start on started filesystems_var_local`|
|`progressivedownloads.conf`|🔴|原厂渐进下载，本地导入和自有同步替代|`start on started lab126_gui`<br>`stop on stopping lab126_gui`<br>`start on framework_ready`<br>`stop on stopping x`<br>`stop on stopping framework`|
|`pw3os-ssh.conf`|🟢|本机可选维护通道，沿用开关|`start on started wifid`<br>`stop on stopping wifid`|
|`pw3os.conf`|🔵|本机启动桥，补充恢复与就绪契约|`start on started lab126_gui`<br>`stop on stopping lab126_gui`|
|`rcm.conf`|🔴|rcm 进程，业务快照未覆盖，阶段一有临时停用记录，应用不依赖|`start on started lab126`<br>`stop on stopping lab126`|
|`recevent.conf`|🟢|无线芯片调试记录，按系统配置|`start on started system`|
|`register_oobe.conf`|🔴|开箱注册，离线阅读无需账户流程|`start on bootactions_ready`|
|`scanner.conf`|🔵|文档扫描，重做增量发现|`start on framework_ready`<br>`stop on stopping framework`|
|`shutdown.conf`|🟢|有序关机，接入落盘|`start on runlevel [06]`|
|`splash.conf`|🔵|启动画面，改为本地首屏|`start on start_splash`<br>`stop on stopping lab126_gui`|
|`sshd.conf`|🟢|Dropbear 维护入口，保持原开关|`start on started system`<br>`stop on (stopping system or ota-update)`|
|`stackdumpd.conf`|🟢|堆栈诊断，保留系统故障处理|`start on started lab126`<br>`stop on stopping lab126`|
|`statusbar.conf`|🔵|状态栏，重做按事件刷新|`start on started lab126_gui or started langpicker`<br>`stop on stopping lab126_gui`|
|`stored.conf`|🔴|商城宿主，离线书库无交易|`start on framework_ready`<br>`stop on stopping x`<br>`stop on stopping framework`|
|`stylus.conf`|🟢|笔设备初始化，仅适用板型|`start on mounted_varLocal and loaded_modules_dependencies`|
|`syslog.conf`|🟢|系统日志|`start on started system`|
|`system_cramfs_loopbacks.conf`|🟢|只读镜像回环挂载|`start on started system and started syslog`<br>`stop on stopping system`|
|`system_monitor.conf`|🟢|监督关键作业异常|`start on (stopped modules RESULT!=ok) or (stopped display RESULT!=ok) or (stopped battery RESULT!=ok) or (stopped prereg RESULT!=ok) or (stopped filesystems RESULT!=ok) or (stopped filesystems_var_local RESULT!=ok) or (stopped filesystems_pdata RESULT!=ok) or (stopped filesystems_userstore RESULT!=ok) or (stopped filesystems_keys RESULT!=ok) or (stopped filesystems_setup RESULT!=ok) or (stopped network RESULT!=ok) or (stopped system)`|
|`system_setup_after_shpm.conf`|🟢|出厂运输模式后的初始化|`start on started system_setup`<br>`stop on stopping filesystems`|
|`system_setup.conf`|🟢|电池、触控、模块与文件系统汇合|`start on battery_ready and loaded_touch and ( loaded_ppp_async or loaded_cdc_ncm ) and ( loaded_whitney_button or loaded_mxc_keyb or loaded_fakekey ) and started filesystems_setup`|
|`system.conf`|🟢|基础环境与 udev|`start on startup`|
|`testd.conf`|🔴|测试守护进程，产品功能不依赖|`start on started lab126`<br>`stop on stopping lab126`|
|`tmd.conf`|🔴|随 cmd 的 tmd，业务快照未覆盖，本地阅读不调用|`start on started cmd`<br>`stop on stopping cmd`|
|`tmpfs_scan.conf`|🟢|临时卷占用达 80% 后清理错误日志内容|`start on tmpfs_scan`|
|`todo.conf`|🔴|原厂 todo 作业，自有队列替代，任务协议快照未覆盖|`start on started lab126`<br>`stop on stopping lab126`|
|`touch.conf`|🟢|触控驱动准备|`start on mounted_varLocal and loaded_modules_dependencies`|
|`usb_audio_setup.conf`|🟢|协调 OTG 与 LIPC 就绪|`start on started deviced and lipcd_started`<br>`stop on (stopping deviced or stopping lipcd)`|
|`usbnet-autostart.conf`|🟢|USB 网络启动协调，保留维护策略|`start on (started volumd and started usbnetd)`<br>`stop on stopping volumd`|
|`usbnetd.conf`|🟢|USB 网络守护进程，维护可选|`start on started lab126`<br>`stop on stopping lab126`|
|`vnc.conf`|🔴|远程桌面，阅读产品无需远控|`start on lxinit_ready`<br>`stop on stopping x or ota-update`|
|`volumd.conf`|🟢|管理用户卷设备与导出状态|`start on started lab126`<br>`stop on stopping lab126`|
|`wand.conf`|🟢|蜂窝连接，仅适用硬件|`stop on stopping lab126`|
|`wandwrapper.conf`|🟢|蜂窝启动包装，按板型保留|`start on started lab126`|
|`webreader.conf`|🔵|独立阅读进程，抽象为文档适配器|`start on contentpack_font_ready`<br>`stop on stopping lab126_gui`|
|`wfmdelete.conf`|🟢|调用 wfm_delete 并回报状态，交系统维护|未列自动条件|
|`wfmupdate.conf`|🟢|调用 wfm_update 并回报状态，交系统维护|未列自动条件|
|`whisperstore.conf`|🔴|独立 whisperstore 二进制，自有同步不依赖，协议快照未覆盖|`start on started lab126_gui`<br>`stop on stopping lab126_gui`<br>`start on framework_ready`<br>`stop on stopping framework`|
|`wi.conf`|🟢|WetInkHandler 与 X 启动协调，保留板型分支|`start on started dynconfig and started dbus`<br>`stop on stopping lab126`|
|`wifid.conf`|🟢|无线服务，保持系统管理|`start on started lab126`<br>`stop on stopping lab126`|
|`wifim.conf`|🟢|无线驱动作业|`stop on stopping lab126`|
|`wifis.conf`|🟢|无线 supplicant 作业|`stop on stopping lab126`|
|`x_cleanup.conf`|🟢|X 成功启动后清理计数|`start on langpicker_ready`|
|`x_monitor.conf`|🟢|X 故障恢复|`start on (stopped x RESULT!=ok) or (stopped x_setup RESULT!=ok) or (stopped langpicker RESULT!=ok)`<br>`stop on stopping dbus`|
|`x_prelaunch.conf`|🟢|读取启动偏好并协调 X|`start on start_x and started dynconfig and started dbus`<br>`stop on stopping x`|
|`x_setup.conf`|🟢|X 启动后设置|`start on lxinit_ready`<br>`stop on stopping x`|
|`x.conf`|🟢|Xorg、Blanket、Awesome 生命周期|`start on x_should_start`<br>`stop on stopping dbus or stop_x`|
|`xasr.conf`|🔵|辅助功能相关触发作业，内部行为快照未覆盖，按需重建|`start on start-xasr`<br>`stop on stopping stop-xasr or stopping acsbtfd`|
|`zram_setup.conf`|🟢|压缩内存配置，保留系统策略|`start on devcap_ready`|

### 2.2 system_inventory.txt 逐项映射

按原顺序列出 23 条 booklet、50 条 lib 和 40 条 KPP 记录。前两组使用文件名，根目录分别为 `/opt/amazon/ebook/booklet/`、`/opt/amazon/ebook/lib/`。用途栏按清单名称划分产品责任，语言资源继承所属功能的取舍。文件存在不能证明类已加载、资源已使用或进程正在运行。保留两个挂载路径下的独立记录，不据路径计算实际崩溃次数。数据库对象见第三章。

|清单项|级别|功能归属或处理|
|---|---|---|
|`AbstractReaderBooklet.jar`|🔵|阅读容器|
|`AudibleBooklet.jar`|🔴|Audible|
|`BadgeBooklet.jar`|🔴|徽章|
|`KUALBooklet.jar`|🟢|扩展启动入口|
|`PeriodicalsBooklet.jar`|🔵|期刊分组|
|`Reader.jar`|🔵|阅读入口|
|`ReadingJournalBooklet.jar`|🔵|阅读记录|
|`SearchReferenceBooklet.jar`|🔵|参考搜索|
|`VocabBuilderBooklet.jar`|🔵|生词管理|
|`ad_booklet.jar`|🔴|广告|
|`bookwizard.jar`|🔴|具体功能快照未覆盖|
|`demoactivator.jar`|🔴|演示激活|
|`discovery.jar`|🔴|发现入口|
|`home-assets.jar`|🔵|首页资源|
|`home.jar`|🔵|首页|
|`imageviewer.jar`|🔵|图片查看|
|`oobe-assets.jar`|🔴|开箱资源|
|`oobe.jar`|🔴|开箱流程|
|`oobetutorial-assets.jar`|🔴|教程资源|
|`oobetutorial.jar`|🔴|开箱教程|
|`settings-assets.jar`|🔵|设置资源|
|`settings.jar`|🔵|设置|
|`tardis.jar`|🔴|具体功能快照未覆盖|
|`ACXReaderPlugin.jar`|🔴|插件协议快照未覆盖|
|`AdManager-de.jar`|🔴|广告管理|
|`AdManager-en_GB.jar`|🔴|广告管理|
|`AdManager-es.jar`|🔴|广告管理|
|`AdManager-fr.jar`|🔴|广告管理|
|`AdManager-impl.jar`|🔴|广告管理|
|`AdManager-it.jar`|🔴|广告管理|
|`AdManager-ja.jar`|🔴|广告管理|
|`AdManager-nl.jar`|🔴|广告管理|
|`AdManager-pt.jar`|🔴|广告管理|
|`AdManager-ru.jar`|🔴|广告管理|
|`AdManager-sq.jar`|🔴|广告管理|
|`AdManager-zh.jar`|🔴|广告管理|
|`AdManager.jar`|🔴|广告管理|
|`AdRotationManager-impl.jar`|🔴|广告轮换|
|`AdRotationManager.jar`|🔴|广告轮换|
|`AddressBookService-sq.jar`|🔴|通讯录|
|`AddressBookService.jar`|🔴|通讯录|
|`AudiblePlatformSdk.jar`|🔴|Audible 平台|
|`AudibleReaderPlugin-de.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-en_GB.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-es.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-fr.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-it.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-ja.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-nl.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-pt.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-ru.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-sq.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin-zh.jar`|🔴|Audible 阅读插件|
|`AudibleReaderPlugin.jar`|🔴|Audible 阅读插件|
|`AudibleSdk-de.jar`|🔴|Audible SDK|
|`AudibleSdk-en_GB.jar`|🔴|Audible SDK|
|`AudibleSdk-es.jar`|🔴|Audible SDK|
|`AudibleSdk-fr.jar`|🔴|Audible SDK|
|`AudibleSdk-it.jar`|🔴|Audible SDK|
|`AudibleSdk-ja.jar`|🔴|Audible SDK|
|`AudibleSdk-nl.jar`|🔴|Audible SDK|
|`AudibleSdk-pt.jar`|🔴|Audible SDK|
|`AudibleSdk-ru.jar`|🔴|Audible SDK|
|`AudibleSdk-sq.jar`|🔴|Audible SDK|
|`AudibleSdk-zh.jar`|🔴|Audible SDK|
|`AudibleSdk.jar`|🔴|Audible SDK|
|`AuthorProfiles-de.jar`|🔴|作者档案|
|`AuthorProfiles-en_GB.jar`|🔴|作者档案|
|`AuthorProfiles-es.jar`|🔴|作者档案|
|`AuthorProfiles-fr.jar`|🔴|作者档案|
|`AuthorProfiles-it.jar`|🔴|作者档案|
|`AuthorProfiles-ja.jar`|🔴|作者档案|
|`AuthorProfiles-nl.jar`|🔴|作者档案|
|`/etc/kppkafservice_version.txt`|🔴|原框架版本记录|
|`/etc/upstart/kppmainapp.conf`|🔵|主应用作业，见上表|
|`/mnt/base-us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.tgz`|🔴|崩溃相关路径，不导入书库|
|`/mnt/base-us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.txt`|🔴|崩溃相关路径，不导入书库|
|`/mnt/base-us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.sdr`|🔴|崩溃相关路径，不导入书库|
|`/mnt/base-us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.tgz`|🔴|崩溃相关路径，不导入书库|
|`/mnt/base-us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.txt`|🔴|崩溃相关路径，不导入书库|
|`/mnt/base-us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.sdr`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.tgz`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.txt`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5534_002-juno_16020101_muscat_wario-409747_crash_May_03_21.01.33_2023.sdr`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.tgz`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.txt`|🔴|崩溃相关路径，不导入书库|
|`/mnt/us/documents/KPPMainAppV2_5433_002-juno_16020101_muscat_wario-409747_crash_May_03_21.26.36_2023.sdr`|🔴|崩溃相关路径，不导入书库|
|`/var/tmp/kpp`|🔴|临时状态或日志|
|`/var/tmp/kppbootapp.err`|🔴|临时状态或日志|
|`/var/local/decanter/ENABLE_KPP_BOOT`|🟢|原启动标志，保持原值|
|`/var/local/decanter/ENABLE_KPP_OOBE`|🟢|原启动标志，保持原值|
|`/var/local/decanter/KPP_SPLASH_STARTED`|🟢|原启动标志，保持原值|
|`/var/local/kpp`|🟢|原应用数据目录，保持隔离|
|`/app/KPPMainApp`|🔵|主应用|
|`/app/KPPMainApp/res/KPPHome`|🔵|首页|
|`/app/KPPMainApp/res/KPPUIAaMenu`|🔵|排版菜单|
|`/app/KPPMainApp/res/KPPUIBEV`|🔴|具体功能快照未覆盖|
|`/app/KPPMainApp/res/KPPUIExport`|🔵|导出|
|`/app/KPPMainApp/res/KPPLibrary`|🔵|书库|
|`/app/KPPMainApp/res/KPPUIStandaloneNotebook`|🔵|独立笔记|
|`/app/KPPMainApp/res/KPPUIMoreScreen`|🔵|更多菜单|
|`/app/KPPMainApp/res/KPPAmazonKidsUI`|🔴|儿童服务|
|`/app/KPPMainApp/res/KPPUIProfiles`|🔴|用户档案|
|`/app/KPPMainApp/res/KPPUIComponents`|🔵|公共控件|
|`/app/KPPMainApp/res/KPPUIQuickSettings`|🔵|快捷设置|
|`/app/KPPMainApp/res/KPPUIChrome`|🔵|界面框架|
|`/app/KPPMainApp/res/KPPUINotebook`|🔵|笔记|
|`/app/KPPMainApp/js/KPPMainApp.js.hbc`|🔵|主应用字节码，重写交互|
|`/app/lib/libKPPModule.so`|🔵|原生模块边界|
|`/app/lib/libKPPSettingsComponentInterface.so`|🔵|设置接口|
|`/app/lib/libKPPAaMenu.so`|🔵|排版菜单|
|`/app/lib/libKPPAmazonKids.so`|🔴|儿童服务|
|`/app/lib/libKPPProfiles.so`|🔴|用户档案|

## 3. 从 cc.db 到 v2.0 本地数据设计

### 3.1 原厂模型能回答什么

`system_inventory.txt` 的 CC.DB SCHEMA 在 `p_percentFinished` 注释中断。以下四个表名可见，无法据此穷举数据库。🟢 原库由系统维护，🔵 自研库复用设计思路。

|对象|可直接确认的结构|对读路径的意义|
|---|---|---|
|Locale、Versions、DBOK|分别含 locale、以 x_table 为主键的 x_version 记录、限制 x_ok 为整数 1 的主键约束|区分语言环境、表版本和状态。实际升级判定流程快照未覆盖。|
|Entries 身份|p_uuid 主键，p_type、p_location、p_modificationTime、p_mimeType、p_diskUsage|条目身份与文件位置分开，列表可直接读元数据。|
|标题与署名|j_titles、j_credits 保留多值，p_titles_0_nominal 和 p_titles_0_pronunciation 保存首标题相关信息，p_titles_0_collation、p_credits_0_name_collation 使用 COLLATE icu|排序无需每次拆出完整数组。署名不一定只含作者。|
|合集|j_collections 与 j_members 分别保存所属合集和成员 UUID 数组，p_collectionCount、p_memberCount 可过滤|读双向关系方便，写入需要维护冗余。|
|阅读|p_lastAccess、p_lastAccessedPosition、p_percentFinished、p_contentSize|最近访问可按时间降序，书籍位置用相对 URI，如 `#1234`。百分比与恢复锚点各有用途。读完阈值、并列规则、书签与标注表均为快照未覆盖。|
|呈现与筛选|p_cover、p_thumbnail 为两个 URI，另有 p_isVisibleInHome、p_isArchived、p_isDownloading、p_isDRMProtected|可先筛出可见项，再按页取小图。缩略图目录、格式、尺寸、失效策略快照未覆盖。|

**百本书库的性能解释有证据上限。** 持久目录、排序投影和缩略图引用让首屏有条件绕开逐书解包。清单没有展示二级索引、查询计划或百本冷启动计时，无法认定原厂达到某个秒数。也不能把清单中的崩溃相关 `.sdr` 路径当作书签存储证据。

**维护成本同样值得借鉴。** `filesystems_var_local.conf` 第 151–194 行用空闲页数乘页大小估计可回收空间，超过 3 MB，或超过 1 MB 且分区剩余低于 10 MB 时进入压缩分支。`migrate_db.conf` 会把 `/var/local/cc.db` 移到临时卷，包含临时卷扩容失败后删除目录库的分支。自研方案把用户笔记与可再生索引隔离，禁止用重扫覆盖用户数据。

### 3.2 新库与首屏查询

以下英文标识符均为新设计，未声称存在于设备。使用 SQLite，单写者、短事务。阶段二 `/var/local` 仅余 30.2 MiB，`/mnt/us` 余 2.0 GiB。建议在 `/var/local/pw3-reader/` 下分别保存用户库和可重建目录库，缩略图与转码文件放用户卷独立缓存目录并排除扫描。启动前检查空间，预留 10 MiB 系统余量及事务空间。不足时先停派生写入，用户记录写入失败须明确提示，禁止静默丢弃。

|新表|键与字段|约束与职责|
|---|---|---|
|用户库 identity_map|book_id 主键，source_id、path、revision|本地分配稳定编号，当前路径唯一。受控移动保留编号，外部改名无可靠映射时保留旧记录，待明确关联。|
|用户库 reading|book_id 主键，anchor、progress_bp、state、last_open_seq、revision|成功打开后递增访问序号，避免设备时间倒退打乱最近阅读。进度 0–10000，未知为空，完成状态独立。|
|用户库 marks|mark_id 主键，book_id、kind、start_anchor、end_anchor、note、revision|按 book_id 和 mark_id 建索引。书签单点，高亮为区间，笔记附文本。版本变化时保留旧锚点并提示重新定位。|
|用户库 collections、membership|collection_id 主键与 name，关系表以 collection_id、book_id 为联合主键|反向索引 book_id、collection_id。合集计数按需查询，避免双向数组漂移。|
|用户库 outbox、sync_state|操作序号、对象标识、基础版本与变更，另存同步游标|本地编辑与待发操作同事务，离线可读写。同步关闭时无需积累网络任务。|
|目录库 books|book_id 主键，path、size、mtime、revision、format、title、author、title_sort、author_sort、present、state、last_open_seq、thumb_uri|只保存展示投影，阅读状态从用户库恢复。按 present 加排序字段和 book_id 建索引，另建含 state 的最近阅读索引。|
|目录库 jobs|book_id、revision、kind 联合唯一，另存优先级、重试时间与状态|同一版本合并重复工作，重启后回收未完成任务。|

用户库先提交，再更新目录投影。用户库事务同时记录待刷新编号，目录提交后清除。崩溃后重复投影不产生新记录。目录损坏时通过 identity_map 和重新枚举恢复，用户库损坏时进入只读恢复流程。首屏查询示例使用新设计字段。

```sql
CREATE INDEX books_recent ON books(present, last_open_seq DESC, book_id DESC);
SELECT book_id, title, author, state, thumb_uri, last_open_seq
FROM books
WHERE present = 1
ORDER BY last_open_seq DESC, book_id DESC
LIMIT 12;
```

未读条目的 last_open_seq 设为 0。下一页仅取序号小于上页末行，或序号相等且编号更小的记录。按标题或作者排序时使用各自排序键，以编号打破并列。语言规则变化后后台重建排序键。首次空库立即显示导入状态，分批提交首批文件名，再补作者与封面。

### 3.3 扫描、渲染和缓存如何协作

1. **发现。** 卷可用后分批枚举，每批至多 32 项。用路径、大小、修改时间决定是否重读，显式导入或刷新强制重读。同路径、同大小、同时间的外部覆盖无法仅凭这些属性发现。只在整轮成功且卷未切换时标记缺失，断卷、权限错误或中断不得推断删除。缺失书籍保留用户记录。
2. **统一文档会话。** 新接口覆盖探测、打开、元数据、封面、定位、渲染、关闭。TXT 按编码边界分块并保存源字节位置，EPUB 保存脊序项和段内偏移，PDF 保存页号和页内归一化坐标，MOBI、AZW3 仅处理可直接读取的内容，保存适配器版本及原文位置。变字号重新排版后用源锚点恢复。能力缺失、格式错误或受保护时返回明确状态，单书失败不阻断整批。
3. **异步调度。** 前台翻页优先。后台仅一个重任务运行，依次处理可见封面、相邻页、其余元数据补全与转码。同步只在网络和时间条件满足时取小批次。每个任务带书籍版本和卷代次，发布前重新检查，过期结果丢弃。翻页或休眠时在块边界让出执行权。
4. **封面。** 优先取文档声明的图片，PDF 可缩绘首页，无图 TXT 用书名排版。按书籍编号、版本、目标尺寸和渲染器版本区分缓存。解码前限制像素和缓冲区，超限跳过并保留占位图。先写同目录临时文件，关闭并改名后再提交 URI。重启清理孤立临时文件，引用失效则按需重建。建议磁盘缩略图上限 64 MiB、转码上限 128 MiB，按最近使用淘汰，排除当前打开项。可见结果合并成局部刷新，避免每张图触发整屏更新。

### 3.4 低于 15 MiB 的验收口径

限定为新增书目、队列和封面后端的合计峰值，含执行这些任务的运行时、库和子进程。整机、前台正文渲染及原厂 cvm 单列。阶段二 KOReader 约 33.2 MiB，不能替代新后端测量。

|预算项|MiB|控制方法|
|---|---:|---|
|运行时和基础库|4.00|一个常驻工作进程，避免每本书派生解释器|
|SQLite 两库与语句|2.00|两库页缓存合计目标 1.5 MiB，限制并发语句|
|分页、目录批次与队列|1.00|只驻留当前页、相邻页和有限任务描述|
|灰度缩略图|1.00|24 张 160 × 224 × 1 字节共 860160 字节，计入行填充和对象开销|
|单次解码及转码工作区|3.00|流式缩放，无法限额时放弃预热|
|同步缓冲与协议开销|1.50|限制批量，禁止与重解码并发|
|栈、分配器与余量|1.50|记录高水位，优先清空预取|
|**合计**|**14.00**|**目标峰值严格低于 15 MiB**|

预算尚未实测。按阶段二的 VmRSS、VmHWM 口径记录百本冷启、连续滚动、大图、断网重试、休眠恢复的同时刻 RSS 合计，并留存各进程高水位。共享页重复计入使口径偏保守。嵌入主进程时另做相同场景开关对照。达到 14 MiB 停止预取并回收缓存，达到 15 MiB 判失败，不能用平均值替代峰值。

### 3.5 休眠封面和增量同步

**休眠状态机。** 活跃 → 收到 `goingToScreenSaver` → 冻结输入、取消预热、提交阅读位置 → 仅在确认拥有屏保绘制权时显示已缓存封面并等待刷新完成，否则交还原屏保 → `readyToSuspend` 时禁止新 I/O → `wakeupFromSuspend` 后重读电源和卷状态 → `outOfScreenSaver` 后重绘并恢复输入。允许事件重复和缺失，每次以实际状态重新判断。阶段一只确认部分事件的直接订阅，不依赖 `suspending` 或 `resuming` 必达。保持 `preventScreenSaver` 原值，未安排唤醒任务时不写 RTC。阶段二采样时该值为 1，不能作为正常休眠验收。

**mTLS。** 首屏完成后才调度。阶段二设备日期为 2023-05-04，电脑采样日期为 2026-12-19。设备时钟异常时显示暂停原因，待校时后重试。沿用阶段二 TLS 1.2 环境，私钥留在 `/var/local/pw3-reader/`，权限 600。按已提交游标拉取，整批落库后推进游标。上传以操作序号去重，确认后再移出队列。冲突笔记保留两版，阅读位置按版本冲突提示选择，不能简单取最大百分比。断网指数退避，唤醒后重新评估。服务端字段、去重支持与握手实测均为快照未覆盖。

## 4. 当前 PW3 OS 的五项体验风险

任务书只允许读取后端快照和两期基线，`work/client/pw3reader/src/` 在范围外。可确认的自研入口止于 `pw3os.conf`。下表按首屏、浏览、阅读、响应和联网排序，不能据此认定当前代码已有五个缺陷。

|优先核查项|现有证据与边界|体验影响与验证方式|
|---|---|---|
|1. 书库打开是否重新扫描|原厂有 Entries 和独立 scanner。自研是否每次调用 `find`、是否持久化均为快照未覆盖。|若首屏等待遍历，耗时随目录扩大。对同一百本库连续进入，记录首帧前枚举次数与查询耗时。|
|2. 封面是否实际提取并复用|原厂区分两类图片 URI。自研提取器、缓存命中记录快照未覆盖。|用带封面 EPUB、无图 TXT 和 PDF 对照，二次进入时已命中项不得重复解码。|
|3. 跨格式定位是否一致|原厂扫描注释揭示 MOBI 与 Reader 初始化耦合。自研五种格式的接口快照未覆盖。|逐格式执行打开、定位、关闭、重启，重排后核对原文位置，PDF 核对页内坐标。|
|4. 后台工作是否阻塞输入|基线仅记录 KOReader 进程及设备占用。自研任务队列和取消机制快照未覆盖。|滚动中导入大图书籍并切换书库，记录触摸到刷新提交的延迟，检查旧任务是否误写新页面。|
|5. 首秒同步是否拖住书架|时钟偏差有实测证据。自研首次握手时机、超时与失败路径快照未覆盖。|对照离线、时间异常、服务不可达和正常联网四组，首帧前网络等待应为零，失败后仍可阅读和保存进度。|

## 5. 给总指挥的 v2.0 后端重构路线图

|阶段|按顺序交付|放行标准与回退|
|---|---|---|
|**P0 可恢复的离线书库**|保留 lab126_gui 入口并记录接管状态 → 建用户库、目录投影与分页 → 分批扫描和卷保护 → 接入阅读位置与休眠落盘。|建议在已建索引的百本库做 30 次冷进程打开，记录入口到首屏刷新完成的 P95，目标小于 1 秒。首次建库另计。断卷不误删，异常退出能恢复触控、前光和首页。失败退回原入口并保留用户库。|
|**P1 格式与缓存**|统一五种文档适配器 → 单工作队列与灰度封面 → 合集、标注、排序和休眠封面。|五种可读样本均通过恢复测试，损坏文件隔离。连续滚动、休眠和重挂后无过期图，后端峰值低于 15 MiB。超限先关闭预取和转码，保留按需阅读。|
|**P2 可选同步与维护**|确认服务端版本与重复提交语义 → mTLS 增量同步 → 冲突恢复、缓存淘汰与迁移演练。|四组联网场景首屏均无网络依赖。重复提交不产生重复笔记，中断后游标不越过未落库数据。回退时关闭同步，保留本地记录和待发队列。|

**首个决策点**是 P0 的真机数据。阶段二总内存 502 MiB、扣缓存后可用约 248 MiB，cvm 约 128 MiB RSS。该采样不足以证明停掉框架能净回收同等内存。若 P0 首屏超时，应分别定位数据库查询、图像处理和 EPDC 等待，避免调整仍承载启动与恢复的系统作业。
