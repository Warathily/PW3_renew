import sys, subprocess, tarfile, sqlite3
from pathlib import Path

sys.path.insert(0, "../ui")
from device import remote


def get(cmd):
    return remote(cmd, stdout=subprocess.PIPE).stdout


def fetch(cmd, name):
    with open(name, "xb") as out:
        remote(cmd, stdout=out)


if __name__ == "__main__":
    fetch("cat /opt/var/local.sqsh", "local.sqsh")
    fetch(
        "tar cf - /app/KPPMainApp/locale /etc/upstart/kppmainapp.conf /app/registry/kppstore.install /mnt/us/pw3-deamazon/deamazon.sh /usr/share/webkit-1.0/pillow/locales /usr/share/webkit-1.0/pillow/strings",
        "res.tar",
    )
    fetch("cat /var/local/appreg.db", "appreg.db")
