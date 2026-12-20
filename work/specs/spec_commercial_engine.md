# 任务 A：PW3 OS 商业化核心引擎升级（字体引擎 + 配置持久化 + EPUB/TXT 章节解析 + 用户数据持久化）

## 目标
将 `G:\Kindle改造\work\client\pw3reader\src\` 的底层引擎从原型升级为可长期日常使用的**商业级独立电纸书内核**，彻底摆脱亚马逊生态依赖。

## 严格文件边界（避免与并行 Worker B 冲突）
- **仅可创建/修改以下文件**：
  - `G:\Kindle改造\work\client\pw3reader\src\font.lua`
  - `G:\Kindle改造\work\client\pw3reader\src\config.lua`
  - `G:\Kindle改造\work\client\pw3reader\src\library.lua`
  - `G:\Kindle改造\work\client\pw3reader\src\epub.lua`（新建）
  - `G:\Kindle改造\work\client\pw3reader\src\chapters.lua`（新建）
  - `G:\Kindle改造\work\client\pw3reader\src\userdata.lua`（新建）
  - `G:\Kindle改造\work\client\tests\test_commercial_engine.lua`（新建）
- **禁止修改**：`ui.lua`、`shell.lua`、`app.lua`、`work/simulator/`、`work/server/` 以及任何原始备份。

## 具体需求
1. **动态字体引擎 (`font.lua`)**：
   - 默认第一优先字体：`/mnt/us/pw3reader/fonts/LXGWWenKai-Medium.ttf`（霞鹜文楷 Medium，用户已指定为全局默认字体），依次回退到 `/mnt/us/fonts/` 下任意 `.ttf`/`.otf`、`/usr/java/lib/fonts/STSongMedium.ttf`、`STHeitiMedium.ttf`、`/mnt/us/koreader/fonts/noto/NotoSansCJKsc-Regular.otf`。
   - 提供 `Font.scan()`：动态扫描 `/mnt/us/pw3reader/fonts/`、`/mnt/us/fonts/`、`/usr/java/lib/fonts/`、`/var/local/font/mnt/zh-Hans_font/fonts/` 中存在的 `.ttf`/`.otf` 字体文件，返回 `{ { name = "霞鹜文楷", path = "..." }, { name = "宋体", path = "..." }, ... }`（给知名字体起友好中文名，用户后续自行导入的字体用去掉后缀的文件名！）。
   - 提供 `font:set_font(path)`：热切换 FreeType face 并清空字形缓存（同时释放旧 `FT_Face` 防内存泄漏！）。
   - 保持字形缓存有上限（如 512 个字形），确保常驻内存 ≤ 15 MiB。
2. **完整商业配置持久化 (`config.lua`)**：
   - 支持并校验以下字段（向后兼容旧 `config.json`，原子写 `config.json.tmp` → `rename`）：
     - `base_url` (默认 `"https://192.168.1.11:8443"`)
     - `device_name` (默认 `"Kindle PW3"`)
     - `font_path` (默认 `"/mnt/us/pw3reader/fonts/LXGWWenKai-Medium.ttf"`)
     - `font_size` (14 档支持：`22..76` 整数，默认 `38`)
     - `line_spacing` (`1|2|3`，默认 `2`)
     - `margin` (`1|2|3`，默认 `2`)
     - `refresh_mode` (`"清晰"|"均衡"|"快速"`，默认 `"均衡"`)
     - `gc16_every` (`0|6|8|10|15`，默认 `8`)
     - `invert` (`boolean`，默认 `false`)
     - `eco` (`boolean`，默认 `false`)
     - `show_clock` (`boolean`，默认 `false`)
     - `footer_mode` (`0|1|2|3`，默认 `0`)
     - `theme` (`"custom"|"compact"|"standard"|"large"`，默认 `"custom"`)
     - `auto_sync` (`boolean`，默认 `false`)
     - `wifi_only` (`boolean`，默认 `true`)
     - `sleep_min` (`0|5|10|15|30`，默认 `10`)
     - `page_turn` (`"点击与滑动"|"仅点击"|"仅滑动"`，默认 `"点击与滑动"`)
     - `shelf_view` (`"grid"|"list"`，默认 `"grid"`)
     - `cache_mib` (`1..100`，默认 `100`)
     - `tz_offset_min` (默认 `480`，东八区)
   - 保留 `cfg:time(ts, fmt)`、`cfg:line_height()`、`cfg:pad()`、`cfg:save()` 接口。
3. **纯 LuaJIT + FFI `libz` 轻量 EPUB 解析器 (`epub.lua`)**：
   - 支持解析标准 EPUB（读取 ZIP Central Directory，支持 method 0 `stored` 与 method 8 `deflate`：通过 FFI 调用 `libz.so.1` 或 Windows `zlib1.dll`/`zlib.dll` 的 `inflateInit2_` / `inflate` / `inflateEnd`，若平台无 zlib 则优雅支持 stored 并返回明确错误）。
   - 解析 `META-INF/container.xml` → `content.opf`（提取 `dc:title`、`dc:creator`、`manifest`、`spine`）→ 解析 `toc.ncx` / `nav.xhtml` 真实目录。
   - 提供 `epub.extract(epub_path, out_txt_path)`：按 `spine` 顺序流式将各 XHTML 章节清洗为纯文本分段写入 `out_txt_path`（避免整本驻留内存！），同时返回 `{ title, author, chapters = { { title, byte, loc } ... } }`！
4. **真实章节提取器 (`chapters.lua`)**：
   - 提供 `chapters.scan_txt(path, max_chapters)`：流式按行扫描 TXT 文件（支持 UTF-8 BOM 与 CRLF），仅识别真实章节标题行（`前言/序/楔子/引子/尾声/后记/番外`、`第[0-9一二三四五六七八九十百千万零两]+[章节回卷部篇]`、`Chapter \d+`、独立短中文数字 `一..二十`），记录精确 `{ title, byte, loc = 1 + floor((byte-1)/128) }`，绝不伪造章节！
   - 提供 `chapters.find_current(list, byte)`：根据当前字节偏移返回当前章节标题与索引。
5. **用户数据持久化 (`userdata.lua`)**：
   - 统一原子持久化到指定目录（默认 `data/`）：
     - **书签** (`bookmarks.json`)：`list_bookmarks(book_key)`、`add_bookmark(book_key, item)`、`remove_bookmark(book_key, idx)`、`has_bookmark(book_key, page)`
     - **私人笔记/草稿/画板** (`notes.json`)：`list_notes(kind)`、`save_note(note)`、`delete_note(id)`
     - **搜索历史** (`search_history.json`)：`get_history()`、`push_history(q)`、`clear_history()`（上限 20 条去重）
6. **书库扫描升级 (`library.lua`)**：
   - 扫描 `/mnt/us/documents/`（深度 2，过滤隐藏文件与 `.sdr` 目录）下的 **`.txt` 和 `.epub`** 文件，返回 `{ title, path, size, format = "TXT"|"EPUB", local_file = true }`。

## 验收要求
- 编写 `G:\Kindle改造\work\client\tests\test_commercial_engine.lua`，并用本机 `python` + `lupa.luajit21` 实际运行全部测试并 **100% 通过**（必须覆盖：字体扫描与默认霞鹜文楷路径、配置完整读写与校验、TXT 真实章节提取、构造真实 ZIP EPUB 解析元数据/目录/正文提取、书签/笔记/搜索历史持久化重启读回、library 同时扫描 TXT 和 EPUB）。
- 确保原有 `tests/run_tests.lua` 也依然全部通过（不破坏任何既有接口！）。
- 完成后汇报交付清单、核心接口与测试输出证据。
