# PW3 同步协议

基址为 https://主机:8443 。必须验证服务端 CA、主机名及有效期，提供本设备客户端证书。无需另传身份令牌。GET 无请求体，POST 使用 application/json 和 UTF-8 对象，最多 8,000,000 字节。路径无尾斜杠、无查询串。浏览器只允许同源。成功默认 200，以下用类型表达 JSON 结构，? 表示可省略，int 为非负安全整数。

## 结构

```text
Anchor = {paragraph_index:int, char_offset:int}
Progress = {status:"ok", progress_version:int, current:Anchor}
         | {status:"conflict", progress_version:int, current:Anchor, incoming:Anchor}
Reader = {device:string} & Progress
Book = {id:int, title:string, author:string, url:string,
        format:"text"|"markdown"|"html"|"url", content_version:string,
        pinned:0|1, rank:int, has_image:0|1}
Device = {id:string, role:"admin_phone"|"kindle",
          status:"pending"|"approved"|"revoked", expires:string}
Base = {content_version:string, base_progress_version:int, device?:string}
Receipt = {id:int, content_version:string, client_dedup_key:string}
OK = {ok:true}
```

id 为正整数书号或字符串设备名，依结构区分。expires 为 GMT 证书到期时间字符串，登记状态与有效期独立。非网页来源 url 为空字符串。正文不可原地编辑，content_version 是 UUID。下列 {id} 均替换为十进制书号。

## 阅读及同步

|方法和路径|请求|成功响应|
|---|---|---|
|GET /api/books|无|{books:(Book & {readers:Reader[]})[]}|
|GET /api/books/{id}|无|Book & {paragraphs:string[]}|
|GET /api/books/{id}/image|无|image/png 二进制，按需取|
|POST /api/books/{id}/progress|Base & {paragraph_index:int,char_offset?:int}|Progress|
|POST /api/books/{id}/resolve|Base & {choice:"current"或"incoming"}|Progress|

书库按置顶优先、rank 升序、书号降序排列。手机可看全部分配及进度，Kindle 仅见自己。两端同步同一个 Kindle 的位置时，手机必须指定 device 为该 Kindle ID。Kindle 省略 device，服务端从证书取身份。未分配的 Kindle 无权取正文、图片或写进度。

段落及段内偏移从零开始。char_offset 默认 0，按 Unicode 码点计，允许段尾。初始版本 0，位置 (0,0)。下例中版本占位文本应替换为书库原值。

```json
{"content_version":"书库返回的版本","base_progress_version":0,"paragraph_index":1,"char_offset":2}
```

版本一致时保存并加一。旧版本位置相同返回当前进度。旧版本位置不同则保留线上 current 和本次 incoming，返回 409 及如下结构。冲突未解决时继续提交返回原冲突。

```json
{"status":"conflict","progress_version":1,"current":{"paragraph_index":1,"char_offset":2},"incoming":{"paragraph_index":3,"char_offset":0}}
```

向 resolve 提交同一 content_version、冲突中的 progress_version 作为 base_progress_version 和 choice，手机还要附 device。选择后版本加一，状态恢复 ok。过时的解决请求应刷新书库。

## 手机管理

|方法和路径|请求|成功响应|
|---|---|---|
|GET /api/admin/devices|无|{self:string,devices:Device[]}|
|POST /api/admin/devices|{id:string,action:"approve"或"revoke"}|OK|
|POST /api/admin/books|见下文|新建 201 Receipt，重复 200 Receipt|
|POST /api/admin/books/{id}|{pinned:boolean,rank:int,devices:string[]}|OK|

GET /、/app.js、/style.css 分别提供手机 HTML、JavaScript 和 CSS。所有管理及页面路径仅限 admin_phone。

投送示例

```json
{"format":"text","body":"第一段\n第二段","title":"短文","author":"作者","devices":["reader"],"client_dedup_key":"phone-001"}
```

- format 必填。text、markdown、html 提供 body 字符串，最多 2,000,000 个 UTF-16 单元。按非空行分段，Markdown 支持常用标题、列表、强调和链接清理。HTML 优先提取 article、main，忽略脚本和导航。最多 50,000 段。
- url 格式提供 url 字符串，最长 2048。仅支持公网 IPv4、HTTP 80 或 HTTPS 443，拒绝凭据、混合内网解析和跳转。只取 200 的 text/html 或 text/plain，最多 2,000,000 字节，不运行网页脚本。未声明字符集时用 UTF-8。
- title、author 可选，各最多 200 个 UTF-16 单元。缺省提取，标题回退首段。image 可选，为一张 JPEG 或 PNG 的纯 Base64 字符串，最多 6,000,000 字符，解码前限制 1200 万像素、最长边 10000。等比缩小至宽度不超过 1072，灰度值为 0 到 255 的 17 的倍数。网页外链图片不自动抓取。
- devices 必填，为已批准 Kindle ID 数组，空数组仅入库。编排接口整体替换分配，移除设备会删除相应进度。
- client_dedup_key 可选，长度 1–128，建议客户端在第一次投送前生成并持久化，重试沿用。键全库唯一，同键直接返回原收据。省略时服务端生成 UUID。标题、作者、来源 URL、段落与处理后图片完全相同也复用原记录。重复投送保留原分配，修改请调用编排接口。

## 错误与离线策略

除位置冲突外，错误为 {"error":"错误码"}，不附带业务内容。

|HTTP|错误码|
|---|---|
|400|invalid 参数或位置非法|
|401|unauthorized 缺证、无效或过期|
|403|forbidden 未登记、待审、撤销、越权或跨源|
|404 / 405|missing 资源或路径不存在 / method 方法不支持|
|409|content_version 正文已变、version 基准超前、state 状态不允许，或上文 conflict 对象|
|413 / 415|large 请求过大 / json_required 类型不符|
|422|content 抓取、解码、超时或正文提取失败|
|500 / 503|internal 内部失败 / busy 预处理繁忙|

唤醒时刷新书库，按设备、书号和内容版本分开缓存正文及图片。离线只保存最后位置及离线前的基准版本，重连时保留原基准提交，不能先替换成刚拉取的版本。确认成功后再清除待同步项。冲突交给用户选择。正文版本变化先重新取文并确认锚点。网络故障或 503 逐步延长重试间隔。401、403 停止自动重试并检查授权。休眠前关闭连接，撤销无法远程删除离线副本。
