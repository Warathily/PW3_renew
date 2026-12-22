import os
import subprocess
from PIL import Image


def remote(cmd, **kwargs):
    return subprocess.run(
        "ssh -o BatchMode=yes -o ConnectTimeout=5 -o UserKnownHostsFile=../../../PW3_known_hosts -o StrictHostKeyChecking=yes -p 2222".split() + ["root@" + os.environ["PW3_HOST"]]
        + [cmd],
        check=True,
        timeout=60,
        **kwargs
    )


if __name__ == "__main__":
    data = remote(
        "dd if=/dev/fb0 bs=1088 count=1448 2>/dev/null | gzip -1",
        stdout=subprocess.PIPE,
    ).stdout
    import gzip

    Image.frombytes("L", (1088, 1448), gzip.decompress(data)).crop(
        (0, 0, 1072, 1448)
    ).resize((402, 543)).save("screen.png")
