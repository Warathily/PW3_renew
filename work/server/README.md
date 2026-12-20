# 家书 · Kindle PW3 局域网服务

本机验收环境为 Node.js 22.18.0（内置 node:sqlite 会输出实验性提示）、OpenSSL 3.0.16、Python 3.12.4、Pillow 12.1.0、beautifulsoup4 4.12.3。测试另用 Python Playwright 1.57.0 和 Chromium。三个可执行程序 node、openssl、python 需在 PATH 中。本机已具备这些依赖，无需 npm 安装。

## 首次启用

在 PowerShell 7 中进入本目录。限定本机账户对工作目录的访问。先确定主机固定的局域网 IPv4，以下命令在初始化时加入该地址。默认 SAN 已含 localhost、127.0.0.1、192.168.1.11 和 192.168.1.70。

```powershell
Set-Location -LiteralPath 'G:\Kindle改造\work\server'
$lan = Read-Host '请输入服务器本机局域网 IPv4'
node scripts/pki.js init $lan
$env:PW3_P12_PASSWORD = Read-Host '设置手机导入密码' -MaskInput
try { node scripts/pki.js admin_phone phone } finally { $env:PW3_P12_PASSWORD = $null }
node scripts/pki.js pending reader
node server.js $lan
```

只运行一个服务进程。无地址参数时仅监听 127.0.0.1。浏览器打开 https://服务器地址:8443/ ，仅允许可信家庭网段连接该端口，不配置公网转发。Ctrl+C 停止。重启只运行启动命令。初始化拒绝覆盖已有 private 目录。

1. 通过受控渠道将 private/ca.pem 作为信任根导入手机，再导入 private/clients/phone.p12 并输入密码。打开网站选择客户端身份。首个管理员直接登记，有已批准管理员时新手机需审批。
2. 在手机设备页批准 reader。Kindle 客户端配置独立的 reader.pem、reader.key 和 ca.pem，使用设备受保护的密钥存储，校准时间并验证服务端名称。绝不将私钥放在用户可见的 USB 存储、网页、日志或链接中。每台设备使用新 ID。实际手机选证和 PW3 证书存储需真机验证。
3. 手机选择格式，粘贴内容并勾选设备。首页顺序即书库返回顺序。刷新查看进度，遇到冲突时选择线上或离线位置。取消分配会删除该设备对应进度。撤销不可逆，不能清除已下载副本。若证书和私钥一起被复制，副本可冒用身份。
4. 私有 CA 密钥只在签发时需要，应离线保管。服务运行只需 private 下的 ca.pem、server.pem、server.key 和 library.sqlite 及 SQLite 运行时文件。停止服务后再备份私有目录，限制访问。客户端证书 365 天，服务端 825 天，CA 3650 天。到期前安排更换。当前未提供自动续签或进度迁移。

## 本机签发工具

ID 使用 1–32 位小写英文字母、数字、下划线或短横线，以字母开头，排除 Windows 保留名。每次使用唯一 ID。管理员签发需设置上述密码环境变量。pending 为正常审批流程。kindle 为本机直接批准，供受控预登记。最后两种只用于隔离测试。

```powershell
node scripts/pki.js pending reader2
node scripts/pki.js kindle reader3
node scripts/pki.js unregistered outsider
node scripts/pki.js expired expiredreader
```

## 验收

```powershell
node --test tests/e2e.js
```

测试会在 tests 下新建独立临时目录、随机端口和 CA，结束时清理本轮目录。仅分发 phase4-server.zip 中列出的交付文件，切勿打包 private 或 tests/run-*。验收记录见 tests/acceptance.txt。手机页面测试中 Chromium 对临时服务端关闭信任检查，仅用于隔离界面测试。Node HTTPS 客户端使用临时 CA 验证服务端。URL 成功抓取、混合 DNS 和跳转使用模拟网络，未访问外部网页。

## 授权边界

TLS 1.2 及以上。为按协议对缺证和过期请求发出 HTTP 401，使用 requestCert=true、rejectUnauthorized=false。每个请求首先要求 socket.authorized 为真，检查证书有效期，以完整 DER 等值查登记表，再审查状态、角色及分配关系。异步读取或预处理后重新鉴权。设备撤销先持久化，再销毁对应 TLS 连接。自撤销请求在发送确认后断开。静态文件仅开放三个固定路径。处理器只调用固定本地脚本，输入经标准输入传递。无 SSH、任意文件路径或命令接口。

协议与限制见 [API.md](API.md)。
