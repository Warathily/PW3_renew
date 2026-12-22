"""Restore this removal pass from this device's local backup. Run from strip/."""

from common import *
from plan import ids, quoted


def check_sql():
    db = sqlite3.connect(":memory:")
    db.deserialize(Path("appreg.db").read_bytes())
    db.executescript(Path("apply.sql").read_text(encoding="utf8"))
    db.executescript(Path("restore.sql").read_text(encoding="utf8"))
    n = db.execute(
        "select count(*) from handlerIds where handlerId in (" + quoted(ids) + ")"
    ).fetchone()[0]
    if n != len(ids):
        raise ValueError("registry rows missing")
    with tarfile.open("backup.tar") as tar:
        for name in ("changed", "files", "dirs"):
            for path in Path(name).read_text().splitlines():
                tar.getmember(path.lstrip("/"))
    with tarfile.open("extra-backup.tar") as tar:
        for path in Path("more").read_text().splitlines():
            tar.getmember(path.lstrip("/"))


def rollback():
    check_sql()
    remote(
        """set -e
 grep -Fxq 'System Software Version: 002-juno_16020101_muscat_wario-409747' /etc/version.txt
 cd /opt/pw3-strip
 test -f applied
 mkdir -m 700 restore
 cd restore
 tar xf -
 """,
        stdin=open("backup.tar", "rb"),
    )
    remote(
        """set -e
 cd /opt/pw3-strip
 if [ -f java-applied ]; then
  cd restore
  tar xf -
 fi
 """,
        stdin=open("extra-backup.tar", "rb"),
    )
    remote(
        """set -e
 cd /opt/pw3-strip
 cat > restore.sql
 lists="files changed"
 if [ -f java-applied ]; then lists="files changed more"; fi
 for list in $lists; do
   while read -r file; do
     test -s "restore$file"
     test ! -e "$file.pw3restore"
   done < "$list"
 done
 for list in $lists; do
   while read -r file; do
     case "$file" in
       /mnt/us/*) cp "restore$file" "$file.pw3restore" ;;
       *) cp -p "restore$file" "$file.pw3restore" ;;
     esac
     mv -f "$file.pw3restore" "$file"
   done < "$list"
 done
 while read -r dir; do
   if [ ! -e "$dir" ]; then cp -a "restore$dir" "$dir"; fi
 done < dirs
 sqlite3 -bail /var/local/appreg.db < restore.sql
 mv applied rolled-back
 sync
 reboot
 """,
        stdin=open("restore.sql", "rb"),
    )


if __name__ == "__main__":
    check_sql()
    if sys.argv[1:] == ["--restore-and-reboot"]:
        rollback()
    else:
        print("Offline restore test passed")
