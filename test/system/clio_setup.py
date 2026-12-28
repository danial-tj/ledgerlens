"""Test the private Canadian setup in a temporary copy with a pseudo-terminal."""
import json
import os
from pathlib import Path
import pty
import select
import shutil
import subprocess
import tempfile


def check():
    with tempfile.TemporaryDirectory() as directory:
        folder = Path(directory)
        (folder / "bin").mkdir()
        shutil.copy("bin/configure-clio", folder / "bin")
        master, slave = pty.openpty()
        process = subprocess.Popen(["bin/configure-clio"], cwd=folder, stdin=slave, stdout=slave, stderr=slave)
        os.close(slave)
        transcript = b""
        try:
            for prompt, value in [(b"Application ID", b"fixture-id"), (b"(hidden)", b"fixture-secret!"),
                                  (b"Fictional matter ID", b"41"), (b"Timekeeper user ID", b"7")]:
                while prompt not in transcript:
                    assert select.select([master], [], [], 5)[0], prompt
                    transcript += os.read(master, 4096)
                os.write(master, value + b"\n")
            assert process.wait(timeout=5) == 0
        finally:
            os.close(master)
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
        data = folder / ".local" / "clio.json"
        assert data.stat().st_mode & 0o777 == 0o600, "credentials must be private to the current user"
        assert json.loads(data.read_text()) == {
            "CLIO_REGION": "CA", "CLIO_CLIENT_ID": "fixture-id", "CLIO_CLIENT_SECRET": "fixture-secret!",
            "CLIO_REDIRECT_URI": "http://127.0.0.1:3100/clio/callback", "CLIO_MATTER_ID": "41", "CLIO_USER_ID": "7",
        }, "unexpected local settings"
        assert b"fixture-secret!" not in transcript, "terminal echoed the secret"
        print("PASS Canada setup with hidden input, private file permissions and fictional values")


if __name__ == "__main__":
    check()
