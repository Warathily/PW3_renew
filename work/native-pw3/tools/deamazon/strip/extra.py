from services import *
from locate import props
import json, re
from locale_patch import words

extra = Path("extra")
for p in Path("usr").rglob("*.js"):
    if p.name not in ["quick_actions_strings.js", "search_domain_strings.js"]:
        continue
    lang = p.parent.parent.name
    device, search, empty, off, msg = words[lang]
    text = p.read_text(encoding="utf8")
    result = text
    if p.name == "quick_actions_strings.js":
        result = re.sub(r"(?m)^[ \t]*syncAndCheck\s*:[^\n]*,\s*\n", "", text)
    else:
        for key, value in [("deviceSearch", search), ("store", off)]:
            result = re.sub(
                r"(?m)^([ \t]*" + key + r"\s*:\s*)[^\n,]+(,?)[ \t]*$",
                lambda m: m[1] + json.dumps(value) + m[2],
                result,
            )
    if result == text:
        continue
    dest = extra / p
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(result.encode())
    subprocess.run(["node", "--check", str(dest)], check=True)
paths = [p.relative_to(extra).as_posix() for p in extra.rglob("*.js")]
with tarfile.open("extra-backup.tar", "w") as old, tarfile.open(
    "extra-new.tar", "w"
) as new:
    for k, dest in jars.items():
        old.add(k + ".jar", arcname=dest[1:])
        new.add(k + "-local.jar", arcname=dest[1:])
        paths.append(dest[1:])
    for p in paths:
        if p.startswith("usr/"):
            old.add(p)
            new.add(extra / p, arcname=p)
Path("more").write_text("".join("/" + p + "\n" for p in paths), newline="\n")
print(len(paths))
