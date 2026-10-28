"""Verify the installed hub version, web assets and pairing boundary offline."""
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

import cbor2

package, version = sys.argv[1:]
with tempfile.TemporaryDirectory() as temporary:
    home = Path(temporary)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    origin = f"http://127.0.0.1:{port}"
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    with (home / "hub.log").open("w+") as log:
        process = subprocess.Popen(
            [f"{package}/bin/backplane-serve", "--foreground", "--no-tailscale",
             "--home", str(home / "state"), "--host", "127.0.0.1", "--port", str(port)],
            env={**os.environ, "HOME": str(home)}, stdout=log, stderr=log,
            start_new_session=True,
        )
        try:
            deadline = time.monotonic() + 90
            while True:
                if process.poll() is not None:
                    raise RuntimeError(f"Hub exited with status {process.returncode}")
                try:
                    with opener.open(f"{origin}/hello", timeout=2) as response:
                        greeting = cbor2.loads(response.read())
                    break
                except (urllib.error.URLError, TimeoutError):
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Hub did not become ready")
                    time.sleep(0.2)
            assert greeting["backplane"] == version, greeting
            with opener.open(f"{origin}/", timeout=5) as response:
                assert response.headers.get_content_type() == "text/html"
                assert b"<html" in response.read().lower(), "Missing packaged web application"
            request = urllib.request.Request(f"{origin}/auth/pair", method="POST",
                                             headers={"Authorization": "Bearer invalid"})
            try:
                opener.open(request, timeout=5)
            except urllib.error.HTTPError as error:
                assert error.code == 401, error.code
            else:
                raise AssertionError("Hub accepted an invalid pairing token")
            token = (home / "state" / "token").read_text().strip()
            request = urllib.request.Request(f"{origin}/auth/pair", method="POST",
                                             headers={"Authorization": f"Bearer {token}"})
            with opener.open(request, timeout=5) as response:
                assert 200 <= response.status < 300
                assert "HttpOnly" in response.headers["Set-Cookie"]
            print(f"Backplane {version}: /hello, packaged web app, rejected invalid token, authenticated pairing OK")
        except BaseException:
            log.seek(0)
            print(log.read(), file=sys.stderr)
            raise
        finally:
            # The hub may have spawned background refresh helpers.
            import signal
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
