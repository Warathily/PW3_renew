import sys

if __debug__:
    raise RuntimeError("Use python -O")
from pathlib import Path
from hermes_dec.parsers.hbc_file_parser import HBCReader
from hermes_dec.parsers.hbc_bytecode_parser import parse_hbc_bytecode


def load(path):
    h = HBCReader()
    h.read_whole_file(path.open("rb"))
    return h


path = Path("app/KPPMainApp/js/KPPMainApp.js.hbc")
h = load(path)
import subprocess, struct, tempfile

stage = Path("stage")


def save(p, data):
    out = stage / p
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(data)
    return out


def require(ok, what):
    if not ok:
        raise ValueError(what)


data = bytearray(path.read_bytes())


def block(i, key):
    f = h.function_headers[i]
    require(i == 4536 or sum(g.offset == f.offset for g in h.function_headers) == 1, i)
    ops = list(parse_hbc_bytecode(f, h))
    require(any(key in str(o) for o in ops), key)
    return memoryview(data)[f.offset : f.offset + f.bytecodeSizeInBytes]


def suppress(b, start, end):
    # Return null, then fill unused space with valid instructions.
    n = end - start - 4
    b[start:end] = (
        bytes([113, 0, 88, 0])
        + bytes([8, 0, 0]) * (n % 2)
        + bytes([112, 0]) * ((n - 3 * (n % 2)) // 2)
    )


b = block(9293, "'sync'")
require(len(b) == 117, "sync")
suppress(b, 0, len(b))
b = block(8841, "'KPP_STORE'")
require(bytes(b[0x230:0x234]) == struct.pack("<i", 704), "store")
suppress(b, 0x4EF, 0x5AF)
b = block(4670, "'TemplateFromYourLibraryCard'")
require(bytes(b[0x4E:0x52]) == struct.pack("<i", 1289), "library")
# Keep the library case and its setup. All other cards return null.
for p in (0x1F, 0x36):
    b[p + 1 : p + 5] = struct.pack("<i", 0x162 - p)
suppress(b, 0x54, 0x162)
b = block(9035, "'searchProviderDomain'")
require(h.strings[3419] == "Everywhere", "search")
# Compare config.searchProviderDomain with Everywhere. Pass the original search term.
prefix = (
    bytes(b[:11])
    + bytes(b[0x70:0x76])
    + bytes([109, 2])
    + struct.pack("<H", 3419)
    + bytes([181, 8, 1, 2, 113, 0, 88, 0])
    + bytes(b[0x14:0x19])
)
b[: len(prefix)] = prefix
b[len(prefix) : 0x53] = (
    bytes([135, 0x53 - len(prefix)])
    + bytes([8, 1, 1])
    + bytes([112, 1]) * ((0x53 - len(prefix) - 5) // 2)
)
# On Home mount use the same navigation call as the library tab.
b = block(4675, "'HomeUIDataProvider'")
s = block(4536, "'navigateToLibrary'")
getprops = block(4670, "'navigation'")[0x588:0x58D]
prefix = (
    bytes(b[:2])
    + bytes([getprops[0], 0, 1, 3, 211])
    + bytes(s[7:0x16])
    + bytes([88, 1])
)
b[: len(prefix)] = prefix
suppress(b, len(prefix), len(b))
b = block(4678, "'onHomeLoad'")
suppress(b, 0, len(b))
b = block(4534, "'navigateToHome'")
b[0xC:0x12] = s[0xC:0x12]
# Skip only the two automatic prompts on library activation.
for i, start, end in [(7004, 0xE0, 0xF1), (7008, 0x3E, 0x51)]:
    b = block(i, "'invokeDeviceNotRegisteredDialog'")
    require(b[start + 1] == end - start, i)
    b[start : start + 2] = bytes([135, end - start])
    suppress(b, start + 2, end)
b = block(9165, "'isEnabled'")
require(bytes(b[0x62:0x68])[-2:] == struct.pack("<H", 15373), "menu")
# Hide disabled rows in the Chrome context menu, including cloud-only options.
jump_true = path.read_bytes()[h.function_headers[7004].offset + 0xE0]
b[0x68:0x6F] = bytes([jump_true, 7, 5, 113, 5, 88, 5])
b = block(9220, "'deviceName'")
require(h.strings[2287] == "Reader", "title")
b[0x1E:0x24] = bytes([109, 16]) + struct.pack("<H", 2287) + bytes([112, 0])
b = block(5851, "'OpenBookAction'")
require(h.strings[433] == "com.amazon.library.actions.view_in_store", "book menu")
require(h.strings[5975] == "continue" and b[0x335] == 0, "continue")
# Compare both action IDs directly. Preserve the original audiobook branch.
jump = path.read_bytes()[h.function_headers[4670].offset + 0x1F]
open_id = h.strings.index("com.amazon.library.actions.open_book")
b[0x21:0x30] = (
    bytes([109, 4])
    + struct.pack("<H", 433)
    + bytes([jump])
    + struct.pack("<i", 0x334 - 0x25)
    + bytes([5, 4, 109, 4])
    + struct.pack("<H", open_id)
)
# Handle repeated activation of an already mounted Home view.
b = block(4680, "'homeViewActiveAppId'")
require(b[0x36] == 120 and len(b) == 0x131, "home update")
b[0x20:0x24] = struct.pack("<i", 0x12D - 0x1F)

# Jump to the return at 0x12d for unchanged active view.
b[0x35:0x3C] = bytes([jump]) + struct.pack("<i", 0x12D - 0x35) + bytes([5, 4])
nav = bytearray(prefix)
nav[5] = 1
nav[10] = 4
nav[15] = 5
b[0x3C : 0x3C + len(nav)] = nav
suppress(b, 0x3C + len(nav), 0x12D)
# Only show title/author suggestions. Keep book text and dictionary result sections.
b = block(9011, "'TITLE_AUTHOR'")
require(b[0x27] == jump_true and b[0x28] == 34, "suggestions")
suppress(b, 0x2A, 0x49)
b = block(8270, "'showStore'")
for pos, ident in [(0x12C, 13379), (0x218, 8830), (0x271, 9779)]:
    require(b[pos + 4 : pos + 6] == struct.pack("<H", ident), ident)
    b[pos : pos + 6] = bytes([115, 1]) * 3
edited = load(save(path, data))
for i in (
    9293,
    8841,
    4670,
    9035,
    4675,
    4678,
    4534,
    7004,
    7008,
    9165,
    9220,
    5851,
    4680,
    9011,
    8270,
):
    f = edited.function_headers[i]
    ops = list(parse_hbc_bytecode(f, edited))
    require(ops[-1].next_pos == f.bytecodeSizeInBytes, i)
    for o in ops:
        if o.inst.name.startswith("J"):
            require(o.original_pos + o.arg1 in {a.original_pos for a in ops}, str(o))
print("HBC OK")
jar = Path("opt/amazon/ebook/booklet/settings.jar")
(stage / jar).parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as d:
    subprocess.run(["jar", "xf", str(jar.resolve())], cwd=d, check=True)

    def omit(cls, add, fields):
        p = Path(d, "com/amazon/kindle/settings/view", cls + ".class")
        buf = p.read_bytes()
        for field in fields:
            ref = b"\xb4" + struct.pack(">H", field)
            # getfield, List.add(Object), pop -> getfield, pop2, nop x5
            seq = ref + b"\xb9" + struct.pack(">H", add) + b"\x02\x00\x57"
            require(buf.count(seq) == 1, (cls, field))
            buf = buf.replace(seq, ref + b"\x58" + bytes(5))
        p.write_bytes(buf)

    omit("settings/SettingsDisplayController", 370, [223, 224, 226, 222])
    omit("advancedoptions/AdvancedOptionsDisplayController", 242, [126, 123, 124])
    omit("deviceoptions/DeviceOptionsDisplayController", 264, [125])
    p = Path(d, "com/amazon/kindle/settings/menu/SettingsMenuItemFactory.class")
    buf = p.read_bytes()
    for ref in [bytes.fromhex("b80043"), bytes.fromhex("b800434d2b2c")]:
        seq = ref + bytes.fromhex("b9005c020057")
        require(buf.count(seq) == 1, "update menu")
        buf = buf.replace(seq, ref + bytes([88]) + bytes(5))
    p.write_bytes(buf)
    subprocess.run(["jar", "cfM", str((stage / jar).resolve()), "."], cwd=d, check=True)
print("Java OK")
js = Path("usr/share/webkit-1.0/pillow/javascripts")


def edit(name, pairs):
    p = js / (name + ".js")
    s = p.read_text(encoding="utf8")
    for old, new, count in pairs:
        if isinstance(old, tuple):
            a, z = old
            old = s[s.index(a) : s.index(z, s.index(a))]
        require(s.count(old) == count, old)
        s = s.replace(old, new)
    subprocess.run(["node", "--check", str(save(p, s.encode()))], check=True)


edit(
    "quick_actions_provider",
    [
        ("SYNC_AND_CHECK_ID = 'syncAndCheck';", "", 1),
        ("    syncAndCheck : new SyncAndCheckItem(SYNC_AND_CHECK_ID),", "", 1),
    ],
)
edit(
    "quick_actions_items",
    [(("// SyncAndCheck QuickActionsItem", "// AirplaneMode QuickActionsItem"), "", 1)],
)
edit(
    "quick_actions_lipc_event_handler",
    [
        (('{ name: "com.lab126.kaf"', '{ name: "com.lab126.cmd"'), "", 1),
        (("this.FrameworkStarted =", "this.wirelessEnableChanged ="), "", 1),
    ],
)
edit(
    "search_bar",
    [
        (
            "showResultsPopup: true,\n        secondarySuggestionsDomain: STORE_SECONDARY_SUGGESTIONS_DOMAIN",
            "showResultsPopup: true",
            1,
        ),
        ("        STORE_DOMAIN,\n", "", 1),
        (
            "if (newDomain) {",
            "if (newDomain && newDomain.id !== STORE_DOMAIN_ID && newDomain.id !== DISCOVERY_DOMAIN_ID) {",
            2,
        ),
        ("m_displayCharacterButton ? 'none' : '';", "'none';", 1),
        ("m_displayGrokButton ? '' : 'none';", "'none';", 1),
        (
            ("store: function() {", "quickActions: function() {"),
            "store: function() {},\n        ",
            1,
        ),
        (
            ("discovery: function() {", "badge: function() {"),
            "discovery: function() {},\n        ",
            1,
        ),
        (
            (
                'if (result.searchDomain === "Store") {',
                'if (result.searchDomain === "Unified")',
            ),
            'if (result.searchDomain === "Store" || result.searchDomain === "Goodreads") return;\n        ',
            1,
        ),
    ],
)
print("Pillow OK")

import gettext

mo = Path("app/KPPMainApp/locale/zh_CN/LC_MESSAGES/mainapp.mo")
buf = bytearray(mo.read_bytes())
num, keys, values = struct.unpack_from("<III", buf, 8)


def localize(key, old, new):
    for i in range(num):
        n, p = struct.unpack_from("<II", buf, keys + 8 * i)
        if buf[p : p + n] != key.encode():
            continue
        n, p = struct.unpack_from("<II", buf, values + 8 * i)
        require(buf[p : p + n] == old.encode() and len(new.encode()) <= n, key)
        buf[p : p + n] = new.encode().ljust(n, b"\0")
        struct.pack_into("<I", buf, values + 8 * i, len(new.encode()))
        return
    raise KeyError(key)


for key in ("chrome.search.hint.search.kindle", "library.header.text.search_kindle"):
    localize(key, "搜索 Kindle", "搜索本机")
localize(
    "chrome.search.no.results.library",
    "未能在图书馆和商店中找到结果。",
    "本机没有找到相关图书。",
)
with save(mo, buf).open("rb") as f:
    require(
        gettext.GNUTranslations(f).gettext("chrome.search.hint.search.kindle")
        == "搜索本机",
        "mo",
    )
