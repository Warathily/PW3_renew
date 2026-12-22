from plan import *
import gettext, struct, re, json

out = Path("stage")


def emit(name, data):
    target = out / name
    target.parent.mkdir(exist_ok=True, parents=True)
    target.write_bytes(data)


words = {
    "en": (
        "device",
        "Search device",
        "No books found on this device.",
        "Unavailable",
        "This feature is unavailable on this device.",
    ),
    "de": (
        "Gerät",
        "Gerät durchsuchen",
        "Keine Bücher auf diesem Gerät gefunden.",
        "Nicht verfügbar",
        "Diese Funktion ist auf diesem Gerät nicht verfügbar.",
    ),
    "fr": (
        "lecteur",
        "Rechercher sur cet appareil",
        "Aucun livre trouvé sur cet appareil.",
        "Indisponible",
        "Cette fonction est indisponible sur cet appareil.",
    ),
    "es": (
        "dispositivo",
        "Buscar en el dispositivo",
        "No se encontraron libros en este dispositivo.",
        "No disponible",
        "Esta función no está disponible en este dispositivo.",
    ),
    "it": (
        "dispositivo",
        "Cerca sul dispositivo",
        "Nessun libro trovato sul dispositivo.",
        "Non disponibile",
        "Questa funzione non è disponibile su questo dispositivo.",
    ),
    "ja": (
        "端末",
        "端末内を検索",
        "端末内に該当する本がありません。",
        "利用できません",
        "この端末ではこの機能を利用できません。",
    ),
    "pt": (
        "dispositivo",
        "Pesquisar no dispositivo",
        "Nenhum livro encontrado neste dispositivo.",
        "Indisponível",
        "Este recurso não está disponível neste dispositivo.",
    ),
    "nl": (
        "apparaat",
        "Zoeken op dit apparaat",
        "Geen boeken gevonden op dit apparaat.",
        "Niet beschikbaar",
        "Deze functie is niet beschikbaar op dit apparaat.",
    ),
    "ru": (
        "устройство",
        "Поиск на устройстве",
        "На устройстве ничего не найдено.",
        "Недоступно",
        "Эта функция недоступна на данном устройстве.",
    ),
    "zh": (
        "设备",
        "搜索本机",
        "本机没有找到相关图书。",
        "功能不可用",
        "本机不提供此功能。",
    ),
}
words["zh_CN"] = words["zh"]
words["en_GB"] = words["en-GB"] = words["pillow"] = words["en"]
for p in Path("app").rglob("mainapp.mo"):
    lang = p.parts[3]
    if lang == "sq":
        continue
    device, search, empty, off, msg = words[lang]
    a = bytearray(p.read_bytes())
    count, keys, vals = struct.unpack_from("<III", a, 8)
    changes = {
        "chrome.search.hint.search.kindle": search,
        "library.header.text.search_kindle": search,
        "chrome.search.no.results.library": empty,
        "library.dialog.error.cloud_not_available.error_header": off,
        "library.dialog.error.cloud_not_available.error_body": msg,
        "notebooks.emptypage.unregistered.description": msg,
        "notebook.dialog.error.device_not_registered.body": msg,
        "notebook.dialog.error.device_not_registered.title": off,
        "chrome.search.results.title.kindlestore": off,
        "chrome.search.results.title.audiblestore": off,
        "chrome.search.results.title.privacy": msg,
        "chrome.search.no.results.store": empty,
    }
    for i in range(count):
        n, k = struct.unpack_from("<II", a, keys + 8 * i)
        key = a[k : k + n].decode()
        n, pos = struct.unpack_from("<II", a, vals + 8 * i)
        value = a[pos : pos + n].decode()
        new = changes.get(key, value)
        if key in (
            "library.series_grouping.body",
            "notebook.passcode.dialog.body",
            "settings.voiceview.text.2.longpress",
            "aamenu.more.popularhighlights.info",
            "export.dialog.error.wifiRequired",
            "settings.statusbar.kids.suffix",
        ):
            new = value.replace("Kindle", device)
        if new != value:
            encoded = new.encode()
            if n >= len(encoded):
                a[pos : pos + n] = encoded.ljust(n, b"\0")
            else:
                pos = len(a)
                a.extend(encoded + b"\0")
            struct.pack_into("<II", a, vals + 8 * i, len(encoded), pos)
    dest = p if lang != "zh_CN" else Path("opt/pw3-ui") / p
    emit(dest, a)
    with (out / dest).open("rb") as fd:
        data = gettext.GNUTranslations(fd)
        if data.gettext("chrome.search.hint.search.kindle") != search:
            raise ValueError(p)
for p in Path("usr").rglob("*.js"):
    if p.name not in [
        "simple_alert_strings.js",
        "password_dialog_strings.js",
        "search_bar_strings.js",
    ]:
        continue
    lang = p.parent.parent.name
    device, search, empty, off, msg = words[lang]
    text = p.read_text(encoding="utf8")
    overrides = dict.fromkeys(
        [
            "deviceUnregisteredTitle",
            "dtcpGenericDeregisteredTitle",
            "adDetailsErrorTitle",
            "pcKindleStoreDisabledTitle",
            "dpmKindleStoreDisabledTitle",
            "pcArchivedItemsDisabledTitle",
        ],
        off,
    )
    overrides.update(
        dict.fromkeys(
            [
                "deviceUnregisteredText",
                "dtcpGenericDeregisteredText",
                "adDetailsErrorText",
                "adDetailsDisableText",
                "adDetailsConnectedErrorText",
                "pcKindleStoreDisabledText",
                "pcArchivedItemsDisabledText",
            ],
            msg,
        )
    )
    overrides["noLibraryStoreResultsText"] = empty
    if lang == "zh":
        overrides["forgotPasswordText"] = (
            "您可以通过恢复出厂设置来解锁设备。要重置设备，请输入密码 111222777。重置会删除全部个人信息，包括密码和下载内容。请先备份重要文件。"
        )
    if lang in ["pillow", "en-GB"]:
        overrides["forgotPasswordText"] = (
            "To recover your device, enter passcode 111222777 to reset it to factory settings. This erases all personal information, including your passcode and downloaded content. Back up important files first."
        )

    def replace(m):
        key, value = m.groups()
        if key in overrides:
            return m[0][: m[0].index('"')] + json.dumps(overrides[key])
        if (
            p.name == "simple_alert_strings.js"
            and key not in ["dpmKindleStoreDisabledText"]
            and "Kindle Store" not in value
        ):
            return m[0].replace(
                '"' + value + '"',
                '"' + value.replace("Kindle", json.dumps(device)[1:-1]) + '"',
            )
        return m[0]

    result = re.sub(
        r'^\s*([A-Za-z0-9_]+)\s*:\s*"((?:[^"\\\n]|\\.)*)"', replace, text, flags=re.M
    )
    if p.name == "password_dialog_strings.js":
        result = result.replace("Kindle", json.dumps(device)[1:-1])
    if text != result:
        emit(p, result.encode())
        subprocess.run(["node", "--check", str(out / p)], check=True)
print("JS", len(list(out.rglob("*.js"))), "MO", len(list(out.rglob("*.mo"))))
