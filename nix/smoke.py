"""Verify the installed native hub version, landing page and pairing boundary offline."""
import http.cookiejar
import json
import os
from pathlib import Path
import signal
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
    environment = {
        key: value for key, value in os.environ.items()
        if not key.startswith("BACKPLANE_")
    }
    environment.update({
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / "config"),
        "XDG_CACHE_HOME": str(home / "cache"),
        "XDG_DATA_HOME": str(home / "data"),
        "BACKPLANE_NO_UPDATE": "1",
    })
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    origin = f"http://127.0.0.1:{port}"
    cookies = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}), urllib.request.HTTPCookieProcessor(cookies)
    )
    with (home / "hub.log").open("w+") as log:
        process = subprocess.Popen(
            [f"{package}/bin/backplane-serve", "--foreground", "--no-tailscale",
             "--home", str(home / "state"), "--host", "127.0.0.1", "--port", str(port)],
            env=environment, cwd=home, stdout=log, stderr=log,
            start_new_session=True,
        )
        try:
            deadline = time.monotonic() + 90
            while True:
                if process.poll() is not None:
                    raise RuntimeError(f"Hub exited with status {process.returncode}")
                try:
                    with opener.open(f"{origin}/hello", timeout=2) as response:
                        assert response.headers.get_content_type() == "application/cbor"
                        greeting = cbor2.loads(response.read())
                    break
                except (urllib.error.URLError, TimeoutError):
                    if time.monotonic() >= deadline:
                        raise RuntimeError("Hub did not become ready")
                    time.sleep(0.2)
            assert greeting["backplane"] == version, greeting
            with opener.open(f"{origin}/", timeout=5) as response:
                assert response.headers.get_content_type() == "text/html"
                landing = response.read()
                # Native hubs serve a built-in connection page, not the old web client.
                assert b"<html" in landing.lower(), "Missing native hub landing page"
            # Neither endpoint may silently trust a loopback connection.
            for path, method, headers in [
                ("/auth/pair", "POST", {"Authorization": "Bearer invalid"}),
                ("/client/capabilities", "GET", {"Authorization": "Bearer invalid"}),
                ("/client/capabilities", "GET", {}),
            ]:
                request = urllib.request.Request(
                    f"{origin}{path}", method=method, headers=headers
                )
                try:
                    with opener.open(request, timeout=5):
                        raise AssertionError(f"{path} accepted missing or invalid credentials")
                except urllib.error.HTTPError as error:
                    assert error.code == 401, (path, error.code)
            token = (home / "state" / "token").read_text().strip()
            request = urllib.request.Request(f"{origin}/auth/pair", method="POST",
                                             headers={"Authorization": f"Bearer {token}"})
            with opener.open(request, timeout=5) as response:
                assert response.status == 204, response.status
                assert any(
                    cookie.name == "bp_token" and cookie.value == token
                    and cookie.has_nonstandard_attr("HttpOnly")
                    for cookie in cookies
                ), "Pairing did not issue an HttpOnly authentication cookie"
            # Use the issued cookie, not another bearer, to prove pairing grants API access.
            with opener.open(f"{origin}/client/capabilities", timeout=5) as response:
                assert response.headers.get_content_type() == "application/json"
                capabilities = json.load(response)
                assert capabilities["data"]["proto"] == "data/1", capabilities
            print(f"Backplane {version}: CBOR /hello, native landing page, rejected invalid credentials, authenticated pairing and JSON API OK")
        except BaseException:
            log.seek(0)
            print(log.read(), file=sys.stderr)
            raise
        finally:
            # The hub may have spawned background refresh helpers.
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass
            finally:
                # A helper may outlive a hub that handled SIGTERM before it did.
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait()
