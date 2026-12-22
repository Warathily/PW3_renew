from common import *
from tempfile import TemporaryDirectory
from struct import pack


def change(p, pattern, repl=None):
    b = p.read_bytes()
    if b.count(pattern) != 1:
        raise ValueError((p, pattern.hex(), b.count(pattern)))
    if repl is None:
        repl = bytes(len(pattern))
    if len(repl) != len(pattern):
        raise ValueError("length")
    p.write_bytes(b.replace(pattern, repl))


def word(n):
    return pack(">H", n)


def export(p, field, constant, method, args):
    # Remove only the fully identified property export. Leave other entries untouched.
    load = bytes([18, constant]) if constant < 256 else b"\x13" + word(constant)
    seq = (
        b"\x2a\xb4"
        + word(field)
        + load
        + b"\x2a"
        + (b"\x05" if args == 4 else b"")
        + b"\xb9"
        + word(method)
        + bytes([args, 0])
    )
    change(p, seq)


def patch(jar, root):
    base = root / "com/amazon/kindle"
    if jar == "kaf":
        p = (
            base
            / "restricted/webservices/registration/AmazonRegistrationServiceImpl.class"
        )
        for n in [257, 256, 264, 210, 266, 269]:
            export(p, 415, n, 714, 4)
        for n in [252, 253]:
            export(p, 415, n, 712, 3)
        export(
            base
            / "restricted/profile/household/HouseholdManagementServiceLipcAdapter.class",
            88,
            50,
            153,
            4,
        )
        export(
            base
            / "restricted/profile/household/HouseholdManagementServiceLipcAdapter.class",
            88,
            40,
            154,
            4,
        )
        change(
            base
            / "restricted/notebook/sync/lipc/NotebookMetadataSyncLipcFactory.class",
            bytes.fromhex("2c 1203 bb0008 59 1203 2d 2b b70010 b900150300 57"),
        )
    if jar == "grok":
        export(
            base / "restricted/webservices/grok/impl/GrokServiceImpl.class",
            398,
            108,
            762,
            3,
        )
    if jar == "grok":
        export(
            base / "restricted/webservices/grok/impl/GrokServiceImpl.class",
            398,
            114,
            762,
            3,
        )
    if jar == "display":
        export(
            base / "control/util/quickactions/QuickActionsLipcProvider.class",
            43,
            19,
            76,
            4,
        )
    if jar == "live":
        p = base / "settings/SettingsBooklet.class"
        # Use the settings root for retired controller destinations.
        for n in [72, 68, 71, 21, 38, 59, 22, 39, 43, 10]:
            seq = bytes([18, n, 43, 182]) + word(453) + bytes.fromhex("9900082ab8")
            b = p.read_bytes()
            if b.count(seq) != 1:
                raise ValueError(n)
            a = b.index(seq) + len(seq)
            if b[a + 2] != 176:
                raise ValueError(n)
            change(p, seq + b[a : a + 2], seq + word(430))
        # Do not dispatch requests to removed flows.
        for n, start, end, method in [
            (106, 0, 34, 453),
            (107, 53, 72, 453),
            (109, 72, 91, 453),
            (110, 91, 123, 453),
            (88, 295, 327, 453),
            (89, 683, 703, 454),
            (100, 703, 723, 454),
            (101, 743, 763, 454),
            (96, 763, 864, 453),
            (94, 864, 884, 454),
            (33, 990, 1009, 453),
        ]:
            seq = (
                bytes([18, n, 43, 182])
                + word(method)
                + bytes([153])
                + word(end - start - 6)
            )
            change(p, seq, b"\x03" + bytes(5) + seq[6:])


jars = {
    "live": "/opt/pw3-ui/opt/amazon/ebook/booklet/settings.jar",
    "kaf": "/opt/amazon/ebook/lib/kaf.jar",
    "grok": "/opt/amazon/ebook/lib/grok_sdk.jar",
    "display": "/opt/amazon/ebook/lib/displaycontroller.jar",
}
if __name__ == "__main__":
    for name in jars:
        with TemporaryDirectory() as d:
            subprocess.run(
                ["jar", "xf", str(Path(name + ".jar").resolve())], cwd=d, check=True
            )
            patch(name, Path(d))
            subprocess.run(
                ["jar", "cfM", str(Path(name + "-local.jar").resolve()), "."],
                cwd=d,
                check=True,
            )
            print(name, "OK")
