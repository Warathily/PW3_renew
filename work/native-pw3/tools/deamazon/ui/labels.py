from pathlib import Path
import tempfile, subprocess


def entries(buf):
    n = int.from_bytes(buf[8:10], "big")
    i = 10
    idx = 1
    while idx < n:
        tag = buf[i]
        i += 1
        if tag == 1:
            k = int.from_bytes(buf[i : i + 2], "big")
            yield i, buf[i + 2 : i + 2 + k].decode("utf8", "replace")
            i += 2 + k
        else:
            if tag in [5, 6]:
                idx += 1
            i += {3: 4, 4: 4, 5: 8, 6: 8, 7: 2, 8: 2, 9: 4, 10: 4, 11: 4, 12: 4}[tag]
        idx += 1


texts = {
    "为您的 Kindle 设置本地时间。": "设置本地时间。",
    "将您的 Kindle 重置为原始设置并重启。": "将设备恢复为出厂设置并重启。",
    "查看您 Kindle 的相关信息。": "查看设备信息。",
    "设置密码以保护 Kindle 中的内容。": "设置密码以保护本机内容。",
    "重启您的 Kindle。": "重新启动设备。",
    "设备时间与 Kindle 更新。": "设置设备时间。",
    "管理 Kindle 上的存储空间。": "管理本机存储空间。",
    "该操作将删除您下载或传输到 Kindle 的全部内容，您的设置将不被保存。您以后仍可以从云端下载内容。\n\n是否重置您的 Kindle？": "此操作会删除本机全部下载和传输的内容，并清除设置。请先备份重要文件。\n\n是否重置设备？",
    "如果您忘记了密码，则必须重置此 Kindle 方可解锁。如果本设备在锁定时处于离线状态，则可能会丢失未同步的笔记本或阅读进度。": "忘记密码后必须重置设备才能解锁。重置会导致本机笔记和阅读进度丢失，请提前备份。",
}
found = set()
with tempfile.TemporaryDirectory() as d:
    subprocess.run(
        ["jar", "xf", str(Path("settings-zh.jar").resolve())], cwd=d, check=True
    )
    for p in Path(d).rglob("*.class"):
        buf = p.read_bytes()
        for i, x in reversed(list(entries(buf))):
            if x in texts:
                val = texts[x].encode()
                buf = (
                    buf[:i]
                    + len(val).to_bytes(2, "big")
                    + val
                    + buf[i + 2 + len(x.encode()) :]
                )
                found.add(x)
        p.write_bytes(buf)
    if found != set(texts):
        raise ValueError(set(texts) - found)
    out = Path("stage/opt/amazon/ebook/lib/settings-zh.jar").resolve()
    out.parent.mkdir(exist_ok=True, parents=True)
    subprocess.run(["jar", "cfM", str(out), "."], cwd=d, check=True)
