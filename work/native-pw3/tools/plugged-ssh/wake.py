import os
"""Use the workspace's existing PW3 SSH connection. Never toggle the power button."""
import argparse
import subprocess
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent

def connect(status=False):
    mode = "status" if status else "wake"
    cmd = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
           "-o", "UserKnownHostsFile=PW3_known_hosts", "-o", "StrictHostKeyChecking=yes",
           "-p", "2222", "root@" + os.environ["PW3_HOST"], "sh -s -- " + mode]
    for attempt in range(3):
        try:
            result = subprocess.run(cmd, cwd=ROOT, input=(HERE / "wake.sh").read_bytes(),
                                    timeout=18, check=False)
        except subprocess.TimeoutExpired:
            return 124
        if result.returncode != 255 or attempt == 2:
            return result.returncode
        time.sleep(2)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--status", action="store_true")
    raise SystemExit(connect(parser.parse_args().status))
