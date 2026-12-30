"""Local search, wiki and network views of the fictional Atlas archive or the AI Act pilot. Python 3.9+."""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from string import Template
from threading import Lock

sys.path.append(str(Path(__file__).resolve().parent))  # absent with python3 -I
import corpora

HERE = Path(__file__).resolve().parent
ASSETS = {
    "/style.css": ("style.css", "text/css"),
    "/app.js": ("app.js", "text/javascript"),
    "/wiki.js": ("wiki.js", "text/javascript"),
    "/previews.js": ("previews.js", "text/javascript"),
    "/network.js": ("network.js", "text/javascript"),
}


class Search:
    def __init__(self, base, corpus):
        self.collection, self.results = corpus["collection"], str(corpus["results"])
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("QMD_")}
        self.env.update(QMD_CONFIG_DIR=str(base / "config"), INDEX_PATH=str(base / "index.sqlite"))
        self.base = base
        self.lock = Lock()
        folder = base / "sections"
        folder.mkdir()
        # Only the sections are written to the disposable qmd collection.
        for document in corpus["documents"]:
            for section in document["sections"]:
                (folder / section["id"]).write_text(f"# {section['title']}\n\n{section['body']}\n", encoding="utf-8")
        self.run("collection", "add", str(folder), "--name", self.collection)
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
            # qmd refuses a vec: line where a word starts with a hyphen, which it reads as an exclusion.
            query = "vec: " + re.sub(r"(?<!\S)-+", "", text)
            if mode == "hybrid":
                query = "lex: " + terms + "\n" + query
            args = ["query", query, "--no-rerank"]
        with self.lock:
            output = self.run(*args, "-c", self.collection, "-n", self.results, "--files")
        prefix = f"qmd://{self.collection}/"
        return [line.split(prefix)[1] for line in output.splitlines() if prefix in line]


class DemoServer(ThreadingHTTPServer):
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
        if self.path in self.server.contents:
            return self.send(*self.server.contents[self.path])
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
        except subprocess.SubprocessError as error:
            self.log_error("qmd: %s", getattr(error, "stderr", None) or error)
            return self.send(b"{}", status=503)
        self.send(json.dumps(matches).encode())


def contents(corpus):
    """What each address serves, besides the files of the application: nothing is read from a path in a request."""
    page = Template((HERE / "index.html").read_text(encoding="utf-8")).substitute(corpus["texts"])
    bodies = {"/wiki/" + slug: page["body"] for slug, page in corpus["pages"].items()}
    catalogue = {slug: {k: v for k, v in page.items() if k != "body"} for slug, page in corpus["pages"].items()}
    data = {**bodies, "/wiki": catalogue, "/documents": corpus["documents"]}
    return {"/": (page.encode(), "text/html"),
            "/corpus.js": (f"const corpus = {json.dumps(corpus['settings'])};\n".encode(), "text/javascript"),
            **{path: (json.dumps(value).encode(),) for path, value in data.items()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--ai-act", type=Path, metavar="BASE", nargs="?", const=corpora.PILOT / "base",
                        help="show the AI Act extract and its wiki instead of Atlas (default: the wiki in docs/ai-act-ux/base)")
    args = parser.parse_args()
    if not shutil.which("qmd"):
        parser.error("Install qmd first (tested with 2.9.0).")
    try:
        corpus = corpora.ai_act(args.ai_act) if args.ai_act else corpora.atlas()
    except (OSError, ValueError) as error:
        parser.error(f"Could not read the corpus: {error}")
    name = corpus["settings"]["name"]
    with tempfile.TemporaryDirectory() as temp, DemoServer(("127.0.0.1", args.port), Handler) as server:
        server.contents = contents(corpus)
        server.host = "127.0.0.1:" + str(server.server_port)
        print(f"Indexing {name} with qmd. The first run may download the embedding model…", flush=True)
        try:
            server.search = Search(Path(temp), corpus)
        except subprocess.CalledProcessError as error:
            parser.error(error.stderr or f"Could not index {name}")
        print(f"Open http://{server.host}   (Ctrl+C to stop)", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
