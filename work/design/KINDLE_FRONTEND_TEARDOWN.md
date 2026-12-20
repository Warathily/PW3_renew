# Kindle PW3 (5.16.2.1.1) 前端 UI/UX 架构逆向拆解与去亚马逊化蓝图

> 拆解对象：Kindle Paperwhite 3 (DP75SDI, 1072×1448 @ 300 PPI, `1pt ≈ 4.167px`)  
> 证据来源：设备真实前端结构快照（`/usr/share/webkit-1.0/pillow/` HTML/CSS/JS + `/app/KPPMainApp/res/` 12 个 React Native UI 模块 + `/opt/amazon/ebook/booklet/`）  
> 分工说明：本报告负责 **前端页面 UI / UX / 交互热区 / 视觉规范拆解**；后端服务、Upstart 启动链与 `cc.db` 数据层拆解由 Codex（GPT）独立产出至 [KINDLE_BACKEND_TEARDOWN.md](file:///G:/Kindle改造/work/design/KINDLE_BACKEND_TEARDOWN.md)。

---

## 一、Kindle 5.16 前端真实分层架构

Kindle 5.16 并不是单层界面，而是由 **三层协同的 UI 体系** 构成：

```mermaid
flowchart TB
    subgraph L1["Layer 1: 系统外壳层 (Pillow · WebKit HTML/CSS/JS)"]
        SB["default_status_bar (顶部 54px 状态栏)"]
        QA["quick_actions / light_dialog (下拉快捷控制)"]
        SR["search_bar (全局搜索栏)"]
        DL["wifi_wizard / password / simple_alert (系统弹窗)"]
    end
    subgraph L2["Layer 2: 现代主应用层 (KPPMainApp · React Native / Hermes)"]
        HM["KPPHome (主页)"]
        LB["KPPLibrary (图书馆)"]
        QS["KPPUIQuickSettings (现代下拉控制中心)"]
        CH["KPPUIChrome (阅读器顶/底栏 HUD)"]
        AA["KPPUIAaMenu (Aa 排版设置抽屉)"]
        BV["KPPUIBEV (翻页预览 / 书尾视图)"]
        NB["KPPUINotebook (独立笔记本)"]
        MR["KPPUIMoreScreen (更多/设置)"]
    end
    subgraph L3["Layer 3: 传统 Booklet / Web 应用层 (Java / Mesquite)"]
        RD["Reader.jar / AbstractReaderBooklet.jar (正文排版引擎)"]
        IV["imageviewer.jar (图片/漫画查看)"]
        ST["settings.jar (完整系统设置)"]
        VB["VocabBuilderBooklet.jar (生词本)"]
        AMZ["🔴 ad_booklet / Audible / discovery / store / ku / prime"]
    end
    L1 --> L2 --> L3
```

---

## 二、Kindle 300 PPI 水墨屏 HIG（人机交互规范）精确度量

从设备真实 CSS（`default_status_bar.css`、`quick_actions.css`、`widget_list.css`、`widget_toggle.css`）提取的核心视觉参数（按 300 PPI `1pt ≈ 4.167px` 换算）：

| 界面元素 | Kindle 原厂精确尺寸 | 视觉/交互纪律 | 对比我们当前 PW3 OS 的差距 |
|---|---|---|---|
| **顶部状态栏** | 高度 `12.96pt ≈ 54px`；底线 `0.48pt ≈ 2px` `#d3d3d3`；字号 `7pt ≈ 29px` | 极简克制，不抢阅读视线 | 我们做了 `72px` + 重线条，显笨重 |
| **列表行** (`widget_list.css`) | 行高 `28pt ≈ 117px`；字号 `10pt ≈ 42px`；分割线 `1px` 纯黑 `#000`；左右内边距 `3.4pt` | **纯白底 + 纯黑字 + 1px 细线**；按下态为 **XOR 纯黑底纯白字**（外留 `1.4pt` 白色安全边） | 我们大量使用中灰填充色（`220/234/204`），在墨水屏上发灰、发脏 |
| **开关控件** (`widget_toggle.css`) | 边框 `1pt` 纯黑圆角；开态纯黑底白字，关态纯白底黑字 | 绝不用模糊灰底表达开关状态 | 我们的圆角和灰底对比度不够锐利 |
| **书库封面卡片** (`KPPLibrary`) | **真实书籍封面缩略图** + 左上角/右下角高对比度 SVG 角标（已下载/进度/合集/PDF） | 一眼通过封面识别书目，辅以「网格 / 列表」切换与「筛选 / 排序」 | 我们用 6 种重复的灰盒子画 112 本书，视觉廉价且找书困难 |
| **阅读器正文** (`KPPUIChrome`) | **100% 满屏纯纸面**；顶部无常驻栏；底部仅左下角 4 态进度 + 右下角整数百分比 | 沉浸阅读零干扰，菜单按需浮出 | 阅读器 HUD 架构已对齐，但正文排版/首行缩进/标点避头尾/封面缺失拖累观感 |
| **导航结构** (`KPPHome` + `KPPLibrary`) | 仅 **2 个核心底栏**（`主页` + `图书馆`），其余工具收纳在顶部搜索/更多/独立入口 | 聚焦「找书 → 读书」，零多余假数据页 | 我们强塞了 4 个底栏（含未接真数据的「博客」页），分散注意力且显山寨 |

---

## 三、前端功能分级清单：哪些是亚马逊独占（必须舍弃）？

以下逐一对照 `/app/KPPMainApp/res/`、`/usr/share/webkit-1.0/pillow/` 与 `/opt/amazon/ebook/booklet/` 中全部前端模块与图标资产，明确标出 **🔴 舍弃（亚马逊生态独占）** 与 **🟢 保留重构（通用水墨屏阅读核心）**：

### 1. 🔴 亚马逊独占前端模块（彻底舍弃，绝不引入 PW3 OS）

| 原厂模块 / 资产位置 | 原功能 | 为什么舍弃 |
|---|---|---|
| `KPPHome/day_one_store.svg`、`non-ku-asset/*`、`B07*.jpg` 推荐书墙 | 首页下方占屏 60% 的 **Kindle 商城推荐 / Kindle Unlimited 订阅推销** | 纯商业导流广告，严重破坏首页清爽度 |
| `KPPUIChrome/AboutThisBook.svg` | 阅读器 `⋮` 菜单中的「关于本书」（跳转商城页与作者推荐） | 绑定 Amazon Store 与 Goodreads |
| `KPPUIChrome/Goodreads.svg`、`Awards.svg` | Goodreads 社交评分、阅读挑战徽章（`BadgeBooklet.jar`） | 亚马逊社交生态，离线无用 |
| `KPPUIChrome/KSO.svg`、`ad_booklet.jar`、`mesquite/adviewer` | **Kindle Special Offers 锁屏广告与首页底部广告条** | 纯广告模块 |
| `KPPAmazonKidsUI`、`KPPUIProfiles`、`KidsExit.svg` | Amazon Kids 儿童模式、家庭账户切换 | 绑定亚马逊家庭云账户 |
| `AudibleBooklet.jar`、`audible_badge.svg`、`mesquite/audibleupsell` | Audible 有声书商店与配套徽章 | 亚马逊付费有声书生态 |
| `PeriodicalsBooklet.jar`、`discovery.jar`、`oobe.jar` | 亚马逊报刊订阅、发现页、注册绑定向导 | 强依赖亚马逊账号激活 |
| `mesquite/store`、`ku`、`prime`、`payment`、`subscription` | 商城网页容器、支付、Prime Reading | 纯亚马逊电商体系 |
| `KPPUIChrome` 中的 **X-Ray / 热门标注 / 图书提及** | 云端预计算的人物关系索引与全网热门划线 | 强依赖亚马逊服务端 `.asc` / X-Ray 数据库 |
| `SearchReferenceBooklet.jar` 中的维基/亚马逊商城搜索 | 搜索结果跳转商城购买 | 替换为纯本地「本书搜索 / 书库搜索」 |

### 2. 🟢 通用水墨屏阅读器核心（保留精髓，在 PW3 OS v2.0 中高保真重做）

| 原厂模块 | 核心 UX 精髓 | 在 PW3 OS v2.0 中的洁净室重构方向 |
|---|---|---|
| **`KPPLibrary`（图书馆）** | 网格（真实封面）/ 列表双视图；筛选（全部/已下载/未读/合集/漫画）；排序（最近阅读/书名/作者）；顶部搜索 + 分页 | **升级为系统主战场**：提取 PDF/MOBI/AZW3/EPUB 真实封面缩略图缓存显示；支持文件夹/漫画分类与快速分页 |
| **`KPPHome`（主页）** | 顶部「继续阅读」（大封面 + 进度条）+ 最近打开书架，砍掉下方 60% 商城推荐 | 保留极简「最近阅读」+ 快捷入口（传书同步 / 笔记画板 / 设置），**全部展示真实本地与私有云数据，零假数据** |
| **`KPPUIChrome`（阅读器 HUD）** | 顶栏 6 图标（`Aa` / 目录 / 笔记 / 书签 / 搜索 / `⋮`）+ 顶部红框呼出 + 左 1/3 上页 / 右 2/3 下页 + 左下角 4 态进度 + 右上角小书签热区 | 保留已磨合好的精确热区，进一步打磨**纯黑白对比度、中文段落首行缩进、标点避头尾、真实封面与章节同步** |
| **`KPPUIAaMenu`（Aa 抽屉）** | 上半屏实时正文预览 + 下半屏 4 标签（主题/字体/布局/更多），图形化页边距/行距卡片 | 保留 4 标签，去掉「热门标注 / 图书提及 / 关于本书」三个亚马逊独占开关，换成实用的**「全刷频率」「首行缩进」「长条漫适宽」** |
| **`KPPUIBEV`（翻页预览）** | 缩略预览窗 + `<` `>` 翻页 + `|<` `>|` 切章 + 进度滑块 + 左下角 `< 位置 XXX` 一键返回 | 保留精确紧致热区，让 PDF/MOBI 漫画也接入缩略图/页码快速跳转 |
| **`KPPUIQuickSettings`（下拉控制中心）** | 顶部 1/3 紧凑抽屉：Wi-Fi / 飞行模式 / 夜间反色 / 同步 / 全部设置 + 前光 0–24 级滑块 | 遵循 Kindle HIG 纯黑白对比度与圆角图标规范，去灰蒙感 |
| **`KPPUINotebook`（笔记本/画板）** | 独立入口，不塞进首页底栏；支持纸张模板（空白/横线/方格）与低延迟 A2 书写 | 保留已实装的 A2 960×960 画板与笔记编辑器，增加横线/方格底纹模板 |
| **息屏封面** | 锁屏直接展示当前在读书籍的**全屏无边框高清封面**（无多余丑边框），或自定义壁纸 | 去掉当前笨重的黑框铭牌，改成 Kindle 同款**满屏干净封面**（可选极简角标） |

---

## 四、深刻复盘：为什么我们当前的 PW3 OS 让您觉得「做的很不好」？

对照 Kindle 真机前端拆解，当前 v1.1 版本有 **5 个直观的 UX 硬伤**：

1. **视觉发灰、缺乏墨水屏锐度**：用了大量 `204/220/234` 灰底色块和粗重黑框，没有做到 Kindle HIG 的「纯白纸面 + 纯黑文字 + 1px 极细分割线 + 反白按压态」。
2. **书库 112 本书全是假灰盒子，没有真实封面**：您设备里 52 本 AZW3、21 本 MOBI、30 本 PDF 漫画明明都自带精美封面，但书库界面全部画成千篇一律的灰色矩形，找书体验远不如原厂。
3. **外部壳层堆砌了未接真数据的页面**：底栏 4 个 Tab 里的「博客」页和旧原型杂项占了视觉空间，而用户最核心的「最近阅读」「本地 112 本书」「漫画专区」「设置」反而层级绕远。
4. **阅读正文排版不够精致**：TXT 正文缺乏中式首行缩进、段间距控制和标点避头尾（行首出现句号/逗号），且 `Aa -> 更多` 里还残留着亚马逊独占的「热门标注 / 图书提及 / 生字注音」假开关。
5. **息屏封面与漫画交互仍有粗糙感**：息屏封面底部压了一个硬黑框；漫画翻页缺少预渲染缓存导致翻页停顿感明显。

---

## 五、PW3 OS v2.0 洁净室重构方向（等待您拍板后执行）

1. **视觉体系全面切换为「Kindle 300 PPI 纯黑白高对比 HIG」**：砍掉一切发灰底块，采用纯白纸面 + 纯黑锐利线条 + 54px 极简状态栏 + 真实 XOR 按压反馈。
2. **真实封面缩略图管线**：后台按需提取 PDF / MOBI / AZW3 / EPUB 封面保存为轻量 `.pgm` 缩略图，书库网格直接显示**真实书籍与漫画封面**。
3. **精简信息架构（去亚马逊 + 去假原型）**：底栏收敛为 **「书架（主页+最近阅读）｜书库（112 本全格式+漫画筛选）｜笔记画板｜设置」** 或纯 Kindle 式 **「主页｜书库」+ 顶部快捷入口**，彻底删除所有占位假功能与亚马逊残留项。
4. **阅读器排版升级**：补齐中文首行缩进、段距、标点避头尾、清理 `Aa -> 更多` 里的亚马逊假项，并为漫画增加下一页后台预渲染。
5. **满屏干净息屏封面**：直接满屏显示当前在读图书/漫画高清封面或自定义壁纸，不再叠加生硬黑框。
