from plan import *
import shlex

jobs = ["stored", "todo", "archive", "tmd"]
remove = ["etc/upstart/" + x + ".conf" for x in jobs] + [
    "usr/bin/todo",
    "usr/bin/archive",
    "usr/sbin/tmd",
    "app/registry/kppstore.install",
    "app/KPPMainApp/res/KPPHome/day_one_store.svg",
    "app/KPPMainApp/res/KPPHome/welcome_to_kindle.svg",
    "app/KPPMainApp/js/shoppingCore.js.hbc",
]
ads = get("ls /opt/amazon/ebook/booklet/ad_booklet*.jar").decode().splitlines()
if len(ads) != 12:
    raise ValueError(ads)
remove.extend(x.lstrip("/") for x in ads)
dirs = ["var/local/mesquite/" + x for x in apps]
stage = Path("stage")


def patch(p, old, new):
    s = Path(p).read_bytes()
    if s.count(old) != 1:
        raise ValueError(p)
    target = stage / p
    target.parent.mkdir(exist_ok=True, parents=True)
    target.write_bytes(s.replace(old, new))


patch(
    "etc/upstart/kppmainapp.conf",
    b"KPP_STORE_REGISTRY=$REGISTRY_FILES_DIR/kppstore.install\n/usr/bin/register $KPP_STORE_REGISTRY\n",
    b"",
)
patch(
    "mnt/us/pw3-deamazon/deamazon.sh",
    b'AMAZON_JOBS="stored fastmetrics clickstream_logging dmld dpmd todo tmd archive phd',
    b'AMAZON_JOBS="fastmetrics clickstream_logging dmld dpmd phd',
)
(stage / "opt/var").mkdir(exist_ok=True, parents=True)
(stage / "opt/var/local.sqsh").write_bytes(Path("clean.sqsh").read_bytes())
changed = [p.relative_to(stage).as_posix() for p in stage.rglob("*") if p.is_file()]


def listing(name, paths):
    Path(name).write_text("".join("/" + x + "\n" for x in paths), newline="\n")


listing("files", remove)
listing("dirs", dirs)
listing("changed", changed)
allpaths = changed + remove + dirs
if not Path("backup.tar").exists():
    fetch("cd / && tar cf - " + " ".join(map(shlex.quote, allpaths)), "backup.tar")
with tarfile.open("backup.tar") as tar:
    for p in allpaths:
        tar.getmember(p)
    for p in changed:
        if (
            p != "opt/var/local.sqsh"
            and tar.extractfile(p).read()
            != Path(p.removeprefix("opt/pw3-ui/")).read_bytes()
        ):
            raise ValueError("changed " + p)
    for x in dirs:
        print(
            x,
            [
                m.name[len(x) + 1 :]
                for m in tar
                if m.name.startswith(x + "/") and not m.isfile() and not m.isdir()
            ],
        )
print(len(changed), len(remove), len(dirs))
