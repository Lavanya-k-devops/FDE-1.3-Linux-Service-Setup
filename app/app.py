"""Package check service: a small API that a client team could run on its server.

GET /health                              -> {"status": "ok"}
GET /check?package=flask&version=2.0.1   -> known security problems, live from PyPI
                                            (needs the X-API-Token header)

It uses only the Python standard library, so nothing needs pip install.
All settings come from environment variables, never from the code.
"""

import hmac
import json
import os
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlparse
from urllib.request import urlopen

APP_ENV = os.environ["APP_ENV"]
APP_PORT = int(os.environ["APP_PORT"])
API_TOKEN = os.environ["API_TOKEN"]

SAFE_TEXT = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+!-]*")


def cve_name(item):
    """PyPI can list one problem twice under different ids, so use the CVE name."""
    for name in item.get("aliases", []):
        if name.startswith("CVE-"):
            return name
    return item["id"]


def check_package(package, version):
    """Ask PyPI about one package version. Returns (status code, answer)."""
    url = f"https://pypi.org/pypi/{package}/{version}/json"
    try:
        with urlopen(url, timeout=10) as reply:
            data = json.load(reply)
    except HTTPError as error:
        if error.code == 404:
            return 404, {"error": "package or version not found"}
        return 502, {"error": f"PyPI answered {error.code}"}
    except (URLError, TimeoutError):
        return 502, {"error": "could not reach PyPI"}

    problems = sorted({cve_name(item) for item in data.get("vulnerabilities", [])})
    return 200, {
        "package": package,
        "version": version,
        "safe": not problems,
        "problems": problems,
    }


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/health":
            self.send_json(200, {"status": "ok", "environment": APP_ENV})
        elif url.path == "/check":
            self.handle_check(parse_qs(url.query))
        else:
            self.send_json(404, {"error": "not found"})

    def handle_check(self, query):
        token = self.headers.get("X-API-Token", "")
        if not hmac.compare_digest(token.encode(), API_TOKEN.encode()):
            self.send_json(401, {"error": "wrong or missing token"})
            return
        package = query.get("package", [""])[0]
        version = query.get("version", [""])[0]
        if not SAFE_TEXT.fullmatch(package) or not SAFE_TEXT.fullmatch(version):
            self.send_json(400, {"error": "give a valid package and version"})
            return
        self.send_json(*check_package(package, version))

    def send_json(self, status, answer):
        body = (json.dumps(answer) + "\n").encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    print(f"Starting on port {APP_PORT}, environment {APP_ENV}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", APP_PORT), Handler).serve_forever()
