# PW3 Reader

适用 PW3 固件 5.16.2.1.1 和阶段 1 记录的 KOReader v2026.07.1。支持 KUAL 手动进入和已有 PW3 OS 启动监督脚本。客户端部署不安装 Upstart 服务。启用自研系统前需确认设备已安装对应监督脚本。

## 目录

- extensions/pw3reader 包含 KUAL 描述和单个入口。
- pw3reader/pw3reader.sh 负责单实例、保存状态、启动和恢复。src/app.lua、ui.lua、library.lua 管理书架、阅读、菜单与冲突。
- src/fb.lua、font.lua、text.lua、image.lua、input.lua、power.lua 负责绘制、字形、码点、图片、触控与前光。使用设备 /mnt/us/koreader/ffi 下的 posix_h、linux_fb_h、mxcfb_kindle_h、linux_input_h、freetype_h 声明。升级 KOReader 后重新测试。
- src/config.lua、json.lua、store.lua、sync.lua、pager.lua 负责配置、分块解码、缓存、同步与分页。
- tests/run_tests.lua 为离线测试。deploy_pw3.ps1 只复制程序、扩展和测试，不会覆盖配置、数据、密钥。

## 安装

1. 先退出 KOReader，回到原生 Home，断开 USB 存储模式。确认原生触控正常、SSH 可用，保留独立救援会话。阶段 2 记录的设备时间为 2023 年，先检查 date -u 并校时，否则新证书会被拒绝。
2. 按服务端登记流程准备已批准的 Kindle 身份。仅在设备 /var/local/pw3-reader 放置 ca.pem、client.pem、client.key，目录权限 700，私钥权限 600，所有者 root。部署脚本不传凭据。不要通过 USB 用户盘中转私钥。服务端证书须覆盖实际访问的主机名或 IP。
3. 在本目录 PowerShell 下执行。默认使用阶段 2 的 SSH 地址、端口和项目根目录 PW3_known_hosts。地址变化时显式指定 -Target、-Port、-KnownHosts，可用 -IdentityFile 指定 SSH 身份文件。

~~~powershell
.\deploy_pw3.ps1 -WhatIf
.\deploy_pw3.ps1
~~~

脚本拒绝带锁部署，规范 LF，按文件复制并 chmod 755，远端执行 sh -n、离线测试和只读自检，成功后安装菜单。传输中断时保持原生界面，修复连接后重跑。设备上首次启动前可写入 /mnt/us/pw3reader/config.json，以下为默认值。字号可选 32、38、46，配额为 1 到 100 MiB。

~~~json
{"base_url":"https://192.168.1.11:8443","font_size":38,"cache_mib":100,"line_spacing":2,"margin":2,"gc16_every":10,"shelf_view":"grid","tz_offset_min":480}
~~~

4. 真机 SSH 下先执行以下命令。自检只读 fb0，离屏模式使用内置文章，不开 fb0、不独占输入、不联网。测量值只代表该次单进程样本。

~~~sh
cd /mnt/us/pw3reader
/mnt/us/koreader/luajit tests/run_tests.lua
./pw3reader.sh --self-test
./pw3reader.sh --smoke-render
~~~

## 使用

点击状态栏或从顶端下拉进入控制中心，点击面板外关闭。时间按 tz_offset_min 分钟偏移，默认东八区。前光支持 0 至 24 档。切换原生和重启均需确认，分别返回 42 和 43。KUAL 下设置页另有普通退出（0）。切换开机默认系统会改变 /mnt/us/DONT_START_FRAMEWORK，启用自研系统时会清除 /mnt/us/DISABLE_PW3OS。

书架网格每页 4 本，列表每页 6 本。已读筛选包含已有非零阅读进度的书。将 UTF-8 .txt 文件放入 /mnt/us/documents/ 或其一级子目录。打开本地书库时重新扫描。最近打开的本地书也在书架显示，进度独立保存到 data/local_progress.json。清理缓存保留本地原文与进度。

点击左右各 30% 区域或横滑翻页，点击中部呼出阅读菜单。总页数在后台计算，完成前显示省略号，此时点击进度条会在分页结束后跳转。更改字号、行距、页边距、自动全刷周期及视图后立即保存配置。行距和页边距均使用 1 至 3，自动全刷可选 6、10、15，0 表示仅手动。锁屏及唤醒强制全刷。

- 进度在翻页时写入 data/progress.json，每个设备、书号、正文版本保留一个最新位置及离线前基准。点同步、下次进入或唤醒时提交。服务端返回位置冲突后选择保留本机或采用云端。保留本机对应 incoming，采用云端对应 current。如果旧提交之后又翻页，保留本机后会再提交最新位置。正文换版不套用旧锚点，重新取文后按新版本阅读，旧队列保留。
- 网络故障与 5xx 从 5 秒退避到 300 秒。401、403 停止当前会话自动重试，检查时钟、证书和授权后手动同步。curl 以参数数组执行，禁用默认配置、代理及非 HTTPS 协议，清除 LD_LIBRARY_PATH。非阻塞读取 powerd 事件，休眠时保存进度、取消请求、绘制锁屏，唤醒后恢复页面，联网时为云端阅读同步。
- data/books.json 保存书目，files.json 记录 LRU。正文和 PNG 共用 100 MiB 默认额度，阅读中的正文受保护。剩余不足 512 MiB 或无法读取余量时不预取图片。下载暂存、进度、索引和日志单独占空间。撤销授权不会擦除本地副本。修改设备身份前妥善隔离旧 data 目录，避免展示上一身份离线书架。

## 故障恢复

先检查 /mnt/us/pw3reader/last_error.log。输入独占失败、绘制错误或 Lua 子进程异常会进入监督清理，不循环重启。卡住时通过 SSH 查看 /var/tmp/pw3reader.lock 内的 PID，核对 /proc 下该 PID 的 cmdline 确属本监督脚本后向它发送 TERM，等待恢复。不要按程序名结束所有 LuaJIT 进程。

监督进程遭 KILL 或掉电无法运行 trap。先核实监督和该应用子进程均已停止，确认没有其他阅读器接管。pw3reader.lock.state 四列分别为 awesome PID、原状态、flIntensity、brightness。只对已确认由本次接管改变的项目执行恢复，按顺序进行。

1. 原 awesome PID 仍一致且由运行变为暂停时执行 killall -CONT awesome。确认 pw3reader-fb.dump 完整且来自本次启动后从 /var/tmp 回写 /dev/fb0。
2. 若本次禁用了 Pillow，执行 lipc-set-prop com.lab126.pillow disableEnablePillow enable。
3. 有 /var/tmp/pw3reader-light 标志时按记录值先用 lipc-set-prop com.lab126.powerd flIntensity 恢复原档位，再恢复 /sys/class/backlight/max77696-bl/brightness。
4. 执行 lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home。确认触控、前光和锁屏唤醒正常后清除本次遗留的锁、状态文件、前光标志和帧备份。无法核实状态时通过原厂重启恢复，避免盲目写帧或放行其他进程。

## 验证范围

本机从 client 目录运行 luajit tests/run_tests.lua。若用已安装 Lupa 的 Python，可执行以下命令。

~~~powershell
python -B -c "from lupa.luajit21 import LuaRuntime; LuaRuntime().execute('dofile([[tests/run_tests.lua]])')"
~~~

从 client 运行 python -B tests/device.py 可通过现有 SSH 和已记录的设备地址在内存中运行工作区单测、自检和离屏渲染，不部署程序。验证记录见 VALIDATION.md。真机验收仍需逐项观察四角坐标、滑动、原生误触、刷新残影、前光 0 档、前后台切换、休眠与唤醒、正常退出、TERM 和渲染进程异常退出。联调需覆盖有效证书、错误 CA、未授权、断网续读、双方改动与两种冲突选择。按同一采样时刻合计监督、LuaJIT、curl 的 VmRSS，记录稳定值和时间序列峰值，与 25/48 MiB 目标比较。单进程 VmHWM 仅用于辅助分析。
