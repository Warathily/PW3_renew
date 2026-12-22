from common import *

apps = {
    "store": "com.lab126.store",
    "adviewer": "com.lab126.adviewer",
    "audibleupsell": "com.lab126.audibleupsell",
    "ku": "com.lab126.ku",
    "prime": "com.lab126.prime",
    "payment": "com.lab126.payment",
    "mfa": "com.lab126.mfa",
    "odac": "com.lab126.odac",
    "subscription": "com.lab126.subscription",
    "fts": "com.lab126.fts",
    "kft": "com.lab126.kft",
    "mysn": "com.lab126.mysn",
}
ids = [*apps.values(), "com.amazon.kindle.booklet.ad", "com.lab126.KPPStoreShopping"]
flags = [
    "bookwizard.grok_upsell.enabled",
    "bookwizard.ku_upsell.enabled",
    "wsync.whitelisted.namespace.Apps:Device:Settings",
    "wsync.whitelisted.namespace.Apps:Reader:KFT:Data",
    "wsync.whitelisted.namespace.BookReadStateBackfills",
    "wsync.whitelisted.namespace.BookReadStates",
    "wsync.whitelisted.namespace.CloudCollections",
    "wsync.whitelisted.namespace.CloudCollections.Items",
    "wsync.whitelisted.namespace.Settings",
    "wsync.whitelisted.namespace.VocabBuilder",
]


def quoted(xs):
    return ",".join("'" + x + "'" for x in xs)


tables = ["associations", "properties", "handlerIds"]


def sql(db):
    queries = []
    undo = []
    for table in tables:
        where = "handlerId in (" + quoted(ids) + ")"
        rows = list(db.execute("select * from " + table + " where " + where))
        if rows:
            queries.append("delete from " + table + " where " + where + ";")
            for row in rows:
                fields = ",".join(
                    db.execute("select quote(?)", (v,)).fetchone()[0] for v in row
                )
                undo.insert(
                    0, "insert or replace into " + table + " values(" + fields + ");"
                )
    for name in flags:
        where = "handlerId='dcd' and name='" + name + "'"
        if db.execute("select value from properties where " + where).fetchone() == (
            "true",
        ):
            queries.append("update properties set value='false' where " + where + ";")
            undo.append("update properties set value='true' where " + where + ";")
    return [
        "begin immediate;\n" + "\n".join(lines) + "\ncommit;\n"
        for lines in (queries, undo)
    ]


if __name__ == "__main__":
    db = sqlite3.connect("appreg.db")
    for folder, handler in apps.items():
        if not db.execute(
            "select 1 from properties where handlerId=? and instr(value,?)>0",
            (handler, "/var/local/mesquite/" + folder + "/"),
        ).fetchone():
            raise ValueError(folder)
    for name, content in zip(["apply.sql", "restore.sql"], sql(db)):
        Path(name).write_text(content, encoding="utf8", newline="\n")
    Path("exclude").write_text(
        "".join("mesquite/" + x + "\n" for x in apps), newline="\n"
    )
    for p in Path("reg").glob("*.db"):
        db = sqlite3.connect(":memory:")
        db.deserialize(p.read_bytes())
        if not db.execute(
            "select name from sqlite_master where name='handlerIds'"
        ).fetchone():
            continue
        changes = sql(db)[0]
        if "delete " in changes or "update " in changes:
            db.executescript(changes)
            out = Path("newreg") / p.name
            out.parent.mkdir(exist_ok=True)
            out.write_bytes(db.serialize())
            print(out, db.total_changes)
