"""Run the workspace sources in memory over the project's SSH connection."""
from pathlib import Path
import subprocess

src = Path("pw3reader/src")
modules = "".join(f'package.preload["{p.stem}"]=function(...)\n{p.read_text(encoding="utf8")}\nend\n'
                  for p in sorted(src.glob("*.lua")) if p.name != "app.lua")
def remote(command, data=b""):
    subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
                    "-o", "StrictHostKeyChecking=yes", "-o", "UserKnownHostsFile=../../PW3_known_hosts",
                    "-p", "2222", "root@192.168.1.41",
                    command], input=data, check=True)

def run(code):
    remote("cd /mnt/us/pw3reader && unset LD_LIBRARY_PATH LUA_INIT LUA_CPATH && /mnt/us/koreader/luajit -",
           (modules + code).encode())

if __name__ == "__main__":
    remote("sh -n", Path("pw3reader/pw3reader.sh").read_bytes())
    run(Path("tests/run_tests.lua").read_text(encoding="utf8"))
    for mode in ("--self-test", "--smoke-render"):
        print(mode, flush=True)
        run(f'arg[1]="{mode}"\n' + (src/"app.lua").read_text(encoding="utf8"))
        if mode == "--self-test":
            remote("LD_LIBRARY_PATH= /usr/bin/curl -q -V")
