# 原生书库版 · 第七阶段前

2026-12-22 的真机源码快照。设备为 i.MX 6SoloLite、Linux 3.0.35-lab126、1072 × 1448 可见区域、8 位灰度、每行 1088 字节。保留系统调频与原厂内核，阅读框架仍常驻。未加入按需启动或替代内核。

## 运行代码

`device/` 按设备绝对路径组织，保存本次从设备读回的 21 个自研文件。只包含选定文件，不能覆盖设备根目录。

| 入口 | 作用 |
|---|---|
| [context.sh](device/opt/pw3-art/studio/context.sh) | 阅读器优先。书封生成成功时选 book.png，其他场景选 snow.png。保留设置页，不加载自研桌面 |
| [watch.lua](device/opt/pw3-art/studio/watch.lua)、[cover.lua](device/opt/pw3-art/studio/cover.lua) | 检测书库变化，处理缺失书封 |
| [settings.lua](device/opt/pw3-art/studio/settings.lua)、[render.lua](device/opt/pw3-art/studio/render.lua) | 模板勾选、固定或随机选用、元数据排版 |
| [snow.sh](device/opt/pw3-art/snow.sh)、[animate.lua](device/opt/pw3-art/studio/animate.lua) | 六帧三轮，使用共享映射和 EPDC 局部更新，唤醒后退出 |
| [Upstart 配置](device/etc/upstart)、[overlay.sh](device/opt/pw3-ui/overlay.sh) | 服务入口及原生界面覆盖逻辑 |

## 开发与验证

在本目录下运行。Python 3，雪景打包需要提供 `lupa.luajit21` 的 Python 环境。下列操作只在电脑构建和测试，不接触设备。

```sh
(cd tools/perf-phase3 && python build.py && python snow.py)
(cd tools/perf-phase6 && python build.py)
python tools/plugged-ssh/test_local.py
```

第三阶段生成设置页、绘制模块和雪景差分包。第六阶段以保存的第三阶段动画源码为输入，生成当前 animate.lua。两个阶段的输出分别位于各自 stage 目录。当前四份输出已与真机文件逐字节比对，唤醒脚本通过 8 项模拟。Windows 可用 PW3_BASH 指定 Git Bash 的绝对路径。更换雪景时必须一起更新原图、原始帧、差分表、差分包及动画区域。

## 维护和边界

- [维护工具](tools/plugged-ssh) 通过环境变量 PW3_HOST 指定已配置的设备地址。本地需自行配置可信的 PW3_known_hosts 和既有 SSH 登录环境。使用 `python tools/plugged-ssh/wake.py --status` 查询，去掉 --status 才请求唤醒。仅适用于已联网、SSH 可达且外接供电的设备。
- [界面与框架补丁](tools/deamazon)、[第二阶段](tools/perf-phase2)、[第四阶段](tools/perf-phase4) 保存开发源码和规则。历史脚本按所在目录解析路径，依赖对应阶段的原始文件、工具及本机备份。素材脚本使用 PW3_ART 指向本地封面目录。部分脚本加载时就会连接设备、写文件或重启服务，请勿批量运行或导入。
- 没有发布固件、原厂 JAR、修改后的系统镜像、私人素材、书籍数据库、凭据、日志或回退备份。实际运行还依赖设备原有 LIPC、Upstart、KOReader 的 LuaJIT、FFI 模块和 FBInk，以及 /mnt/us/pw3-art 下的素材。完整安装及旧版补丁重放未在空白设备验证。
- 设备实测中原生书库静置 30.15 秒 CPU 忙碌率 1.16%，雪景播放完毕后插电息屏复测 45.46 秒为 1.43%，均包含采集程序。未测电池续航。