"""Local retrieval demo for the two fictional Atlas documents. Python 3.9+."""
import argparse
import json
import os
import re
import shutil
import subprocess
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock

HERE = Path(__file__).resolve().parent
SOURCES = HERE.parent / "example" / "conversions" / "atlas"
FILES = ("atlas-comite-2026-04-23.md", "atlas-rapport-t1-2026.md")
WIKI_PAGES = (
    "projets/atlas", "index", "acteurs/alpha", "acteurs/beta",
    "concepts/controle-qualite", "concepts/remises",
    "sources/atlas/atlas-rapport-t1-2026", "sources/atlas/atlas-comite-2026-04-23", "log",
)
ASSETS = {
    "/": ("index.html", "text/html"),
    "/style.css": ("style.css", "text/css"),
    "/app.js": ("app.js", "text/javascript"),
    "/wiki.js": ("wiki.js", "text/javascript"),
    "/previews.js": ("previews.js", "text/javascript"),
    "/network.js": ("network.js", "text/javascript"),
}


def wiki_pages():
    """Only serve published Atlas pages, never a path supplied by the browser."""
    pages = {}
    for slug in WIKI_PAGES:
        path = HERE.parent / "example" / "wiki" / (slug + ".md")
        if path.resolve() != path:
            raise ValueError("Expected a regular Atlas page")
        meta, body = path.read_text(encoding="utf-8").split("\n---\n", 1)
        title = re.search(r'^title: "(.+)"$', meta, re.MULTILINE).group(1)
        pages[slug] = {"title": title, "body": body.strip(),
                       "links": re.findall(r"\[\[([^|#\]]+)", body)}
    return pages


def prepare(directory):
    """Only these ten sections are written to the disposable qmd collection."""
    documents = []
    for filename in FILES:
        path = SOURCES / filename
        if path.resolve() != path:
            raise ValueError("Expected a regular Atlas source")
        header, *parts = path.read_text(encoding="utf-8").split("\n## ")
        sections = []
        for number, part in enumerate(parts, 1):
            title, body = part.strip().split("\n", 1)
            key = f"{path.stem}-{number}.md"
            (directory / key).write_text("# " + part, encoding="utf-8")
            sections.append({"id": key, "title": title, "body": body.strip()})
        documents.append({"slug": path.stem, "title": header.split("\n# ")[1].splitlines()[0],
                          "sections": sections})
    return documents


class Search:
    def __init__(self, base):
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("QMD_")}
        self.env.update(QMD_CONFIG_DIR=str(base / "config"), INDEX_PATH=str(base / "atlas.sqlite"))
        self.base = base
        self.lock = Lock()
        folder = base / "sections"
        folder.mkdir()
        self.documents = prepare(folder)
        self.run("collection", "add", str(folder), "--name", "atlas")
        self.run("embed", timeout=900)

    def run(self, *args, timeout=60):
        return subprocess.run(["qmd", *args], env=self.env, cwd=self.base, timeout=timeout,
                              check=True, capture_output=True, text=True).stdout

    def find(self, mode, text):
        # Build structured queries ourselves. The HTTP handler rejects line breaks.
        terms = " ".join(re.findall(r"[^\W_]+", text))
        if not terms:
            return []
        if mode == "keyword":
            args = ["search", terms]
        else:
            query = "vec: " + text
            if mode == "hybrid":
                query = "lex: " + terms + "\n" + query
            args = ["query", query, "--no-rerank"]
        with self.lock:
            output = self.run(*args, "-c", "atlas", "-n", "3", "--files")
        return [line.split("qmd://atlas/")[1] for line in output.splitlines()
                if "qmd://atlas/" in line]


class AtlasServer(ThreadingHTTPServer):
    # Several tabs may request the scripts and styles at the same time.
    request_queue_size = 32


class Handler(BaseHTTPRequestHandler):
    timeout = 10

    def send(self, data, mime="application/json", status=200):
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy",
                         "default-src 'self'; img-src 'self' data:; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The user started a different search.

    def do_GET(self):
        if self.headers.get("Host") != self.server.host:
            return self.send(b"{}", status=403)
        if self.path == "/wiki":
            return self.send(self.server.catalogue)
        if self.path in self.server.bodies:
            return self.send(self.server.bodies[self.path])
        if self.path == "/documents":
            return self.send(json.dumps(self.server.search.documents).encode())
        if self.path not in ASSETS:
            return self.send(b"{}", status=404)
        name, mime = ASSETS[self.path]
        self.send((HERE / name).read_bytes(), mime)

    def do_POST(self):
        if (self.path != "/search" or self.headers.get("Host") != self.server.host
                or self.headers.get("Origin") != "http://" + self.server.host
                or self.headers.get_content_type() != "application/json"):
            return self.send(b"{}", status=403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 2048:
                raise ValueError
            payload = json.loads(self.rfile.read(size))
            mode, query = payload["mode"], payload["query"]
            if (mode not in ("hybrid", "semantic", "keyword") or not isinstance(query, str)
                    or not query.strip() or len(query) > 240 or not query.isprintable()):
                raise ValueError
        except (ValueError, KeyError, TypeError):
            return self.send(b"{}", status=400)
        try:
            matches = self.server.search.find(mode, query.strip())
        except subprocess.SubprocessError:
            return self.send(b"{}", status=503)
        self.send(json.dumps(matches).encode())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8787)
    args = parser.parse_args()
    if not shutil.which("qmd"):
        parser.error("Install qmd first (tested with 2.9.0).")
    with tempfile.TemporaryDirectory() as temp, AtlasServer(("127.0.0.1", args.port), Handler) as server:
        pages = wiki_pages()
        server.bodies = {"/wiki/" + slug: json.dumps(page.pop("body")).encode()
                         for slug, page in pages.items()}
        server.catalogue = json.dumps(pages).encode()
        server.host = "127.0.0.1:" + str(server.server_port)
        print("Indexing Atlas with qmd. The first run may download the embedding model…", flush=True)
        try:
            server.search = Search(Path(temp))
        except subprocess.CalledProcessError as error:
            parser.error(error.stderr or "Could not index Atlas")
        print(f"Open http://{server.host}   (Ctrl+C to stop)", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
