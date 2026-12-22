from plan import *


def audit():
    test = (
        "select count(*) from handlerIds where handlerId in ("
        + quoted(ids)
        + ");select count(*) from properties where handlerId='dcd' and value='false' and name in ("
        + quoted(flags)
        + ");"
    )
    remote(
        """set -e
cd /opt/pw3-strip
test -f java-applied
for list in files dirs; do
 while read -r f; do if [ -e "$f" ]; then echo "remains $f"; exit 1; fi; done < "$list"
done
while read -r f; do test ! -e "/opt$f"; done < dirs
for list in changed more; do
 while read -r f; do test -s "$f"; done < "$list"
done
sqlite3 /var/local/appreg.db "%s"
ls /opt/var/local/mesquite
for job in stored todo archive tmd framework kppmainapp pillow scanner powerd wifid pw3os-ssh; do status "$job" || :; done
"""
        % test
    )


def properties():
    from locate import props

    blocked = set(props + ["createAccount", "linkSecondaryAdultToHousehold"])
    output = (
        get(
            "lipc-probe com.lab126.amazonRegistrationService com.lab126.quickactions com.lab126.household com.lab126.grokservice com.lab126.notebook.metadataSync"
        )
        .decode()
        .splitlines()
    )
    seen = {x.split()[-1] for x in output if x.startswith((" ", "\t")) and x.split()}
    print("Still available:", sorted(blocked & seen))
    print(
        "Retained:",
        sorted(
            {"isRegistered", "getSyncState", "toggleAirplaneMode", "GetDeviceName"}
            & seen
        ),
    )
    if blocked & seen or not {"isRegistered", "toggleAirplaneMode"} <= seen:
        raise ValueError("check LIPC services")


if __name__ == "__main__":
    audit()
    properties()
