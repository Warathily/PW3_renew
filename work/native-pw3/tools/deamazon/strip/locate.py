from common import *

props = [
    "registerWithPreAuthorizedCode",
    "stopCBLSignIn",
    "startCBLSignIn",
    "registerWithToken",
    "registerSecondaryUser",
    "signIn",
    "registerPrimaryUser",
    "fetchPreRegistrationData",
    "emailSignIn",
    "syncHousehold",
    "syncAndCheck",
    "syncNotebookDataSets",
]
if __name__ == "__main__":
    for jar in ("kaf", "live"):
        folder = Path(jar)
        folder.mkdir(exist_ok=True)
        subprocess.run(
            ["jar", "xf", str(Path(jar + ".jar").resolve())], cwd=folder, check=True
        )
        for p in folder.rglob("*.class"):
            b = p.read_bytes()
            hits = [n for n in props if bytes([1, 0, len(n)]) + n.encode() in b]
            if hits:
                print(str(p.relative_to(folder)), " ".join(hits))
