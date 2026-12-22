from common import *

for f in Path("reg").glob("*.db"):
    db = sqlite3.connect(":memory:")
    db.deserialize(f.read_bytes())
    if db.execute("select name from sqlite_master where name='handlerIds'").fetchone():
        (
            print(
                f.name,
                [
                    r[0]
                    for r in db.execute(
                        "select handlerId from handlerIds where handlerId in ('com.lab126.store','com.lab126.ku','com.lab126.adviewer','com.lab126.mfa')"
                    )
                ],
            )
            if db.execute(
                "select handlerId from handlerIds where handlerId='com.lab126.store'"
            ).fetchone()
            else None
        )
