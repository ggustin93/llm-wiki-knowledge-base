"""Conversion locale des pages HTML et des URL choisies par le propriétaire de la base."""
import argparse
import asyncio
import hashlib
import ipaddress
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urldefrag, urljoin, urlsplit

LIMIT = 8 * 1024 * 1024
# Chromium n'a pas d'accès direct au réseau. Le filtre des requêtes ne suffit pas : il ne voit ni
# les SharedWorker ni WebRTC.
NO_NETWORK = ["--host-resolver-rules=MAP * ~NOTFOUND",
              "--force-webrtc-ip-handling-policy=disable_non_proxied_udp"]


def public(address):
    ip = ipaddress.ip_address(address)
    if not ip.is_global or ip.is_multicast or getattr(ip, "ipv4_mapped", None):
        raise ValueError("adresse non publique")


def checked(url):
    if any(c.isspace() or ord(c) < 32 or c == "\\" for c in url):
        raise ValueError("caractère interdit")
    parts = urlsplit(url)
    host = parts.hostname
    if (parts.scheme not in ("http", "https") or not host or parts.username is not None
            or parts.port not in (None, 80, 443) or "%" in host):
        raise ValueError("URL refusée")
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        if "." not in host.rstrip(".") or host.rstrip(".").endswith((".local", ".localhost")):
            raise ValueError("nom local")
    else:
        public(ip)
    return urldefrag(url).url


def public_socket(info):
    # Vérifier l'adresse de la connexion elle-même, y compris après résolution et redirection.
    family, kind, proto, _, addr = info
    public(addr[0])
    return socket.socket(family, kind, proto)


async def fetch(session, url, resource=False):
    for _ in range(6):
        async with session.get(checked(url), allow_redirects=False) as response:
            if not resource and response.status in (301, 302, 303, 307, 308):
                url = urljoin(str(response.url), response.headers["Location"])
                continue
            if response.status != 200:
                raise ValueError("statut HTTP")
            if not resource and response.content_type not in ("text/html", "application/xhtml+xml"):
                raise ValueError("format inattendu")
            data = bytearray()
            async for chunk in response.content.iter_chunked(65536):
                data.extend(chunk)
                if len(data) > LIMIT:
                    raise ValueError("page trop grande")
            if resource:
                return bytes(data), response.headers.get("Content-Type", "application/octet-stream")
            return str(response.url), data.decode(response.charset or "utf-8-sig")
    raise ValueError("trop de redirections")


class MissingBrowser(Exception):
    pass


async def render(session, url, html):
    """Le navigateur hors ligne ne reçoit que les GET autorisés, via le même client HTTP."""
    from playwright.async_api import Error, async_playwright

    async with async_playwright() as pw:
        try:
            browser = await pw.chromium.launch(chromium_sandbox=True, args=NO_NETWORK)
        except Error as error:
            if "Executable doesn't exist" not in str(error):
                raise
            raise MissingBrowser from error
        context = await browser.new_context(offline=True, service_workers="block", accept_downloads=False)
        page = await context.new_page()
        origin = urlsplit(url)[:2]
        remaining = 40

        async def route_request(route):
            nonlocal remaining
            req = route.request
            if req.method == "GET" and urlsplit(req.url)[:2] == origin:
                if req.is_navigation_request() and req.frame == page.main_frame and req.url == url:
                    return await route.fulfill(content_type="text/html; charset=utf-8", body=html)
                if remaining and req.resource_type in ("script", "xhr", "fetch"):
                    remaining -= 1
                    try:
                        body, mime = await fetch(session, req.url, resource=True)
                    except Exception:
                        return await route.abort()
                    return await route.fulfill(content_type=mime, body=body)
            await route.abort()

        await context.route("**/*", route_request)
        await page.goto(url, wait_until="networkidle", timeout=20000)
        result = await page.content()
        await browser.close()
        if len(result.encode()) > LIMIT:
            raise ValueError("page trop grande")
        return result


async def capture(url, js):
    import aiohttp

    connector = aiohttp.TCPConnector(socket_factory=public_socket)
    async with aiohttp.ClientSession(connector=connector, cookie_jar=aiohttp.DummyCookieJar(),
                                     headers={"Accept": "text/html, application/xhtml+xml"}) as session:
        final, html = await fetch(session, url)
        if js:
            html = await render(session, final, html)
        return final, html


def markdown(html, url):
    from crawl4ai.markdown_generation_strategy import DefaultMarkdownGenerator

    result = DefaultMarkdownGenerator().generate_markdown(
        html, base_url=url, citations=False, html2text_options={"ignore_images": True})
    if getattr(result, "_generation_failed", False) or not result.raw_markdown.strip():
        raise ValueError("aucun texte extrait")
    return result.raw_markdown.strip()


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def page_name(url):
    return f"page-{digest(url)[:24]}.md"


def write(path, text):
    tmp = tempfile.NamedTemporaryFile(dir=path.parent, mode="w", encoding="utf-8", delete=False)
    try:
        with tmp:
            tmp.write(text)
        Path(tmp.name).replace(path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)


def owned(path, url):
    if path.is_symlink():
        raise ValueError("lien symbolique")
    with path.open(encoding="utf-8") as f:
        return (f.readline() == "---\n" and f.readline() == f"source: {json.dumps(url)}\n"
                and f.readline() == "web: crawl4ai\n")


def reusable(path, archive, mode):
    """Conversion complète, dans le mode demandé, dont la capture est intacte."""
    head, _, body = path.read_text(encoding="utf-8").partition("\n---\n")
    match = re.search(r"^sha256: ([0-9a-f]{64})$", head, re.M)
    if not match or not body.strip():
        return False
    if mode is not None and f"rendered: {str(mode == '1').lower()}\n" not in head:
        return False
    snapshot = archive / (match[1] + ".html")
    return (not snapshot.is_symlink() and snapshot.is_file()
            and digest(snapshot.read_bytes().decode()) == match[1])


async def convert(url, path, archive, mode):
    js = mode == "1"
    if path.is_symlink():
        raise ValueError("lien symbolique")
    if path.exists():
        if not owned(path, url):
            raise ValueError("conflit de sortie")
        if os.getenv("FORCE") != "1" and reusable(path, archive, mode):
            return
    try:
        final, html = await asyncio.wait_for(capture(url, js), timeout=45)
    except MissingBrowser:
        print("Installation du navigateur Chromium pour WEB_JS=1…", file=sys.stderr)
        subprocess.run([sys.executable, "-I", "-m", "playwright", "install", "--only-shell", "chromium"],
                       check=True, timeout=300)
        final, html = await asyncio.wait_for(capture(url, js), timeout=45)
    body = markdown(html, final)
    sha = digest(html)
    snapshot = archive / (sha + ".html")
    if snapshot.is_symlink():
        raise ValueError("archive liée")
    if not snapshot.exists():
        write(snapshot, html)
    elif digest(snapshot.read_bytes().decode()) != sha:
        raise ValueError("archive altérée")
    date = datetime.now(timezone.utc).isoformat(timespec="seconds")
    write(path, f"---\nsource: {json.dumps(url)}\nweb: crawl4ai\nconverted: {date[:10]}\n"
          f"retrieved: {date}\nurl: {json.dumps(final)}\nrendered: {str(js).lower()}\n"
          f"sha256: {sha}\n---\n\n{body}\n")
    print(f"converti : web/{path.name}")


def unlisted(folder, wanted):
    """Conversions écrites par ce module dont l'URL ne figure plus dans la liste."""
    found = []
    for path in folder.glob("page-*.md"):
        if path in wanted or path.is_symlink() or not re.fullmatch(r"page-[0-9a-f]{24}\.md", path.name):
            continue
        with path.open(encoding="utf-8") as f:
            f.readline()
            line = f.readline()
        if line.startswith('source: "'):
            source = json.loads(line[8:])
            if path.name == page_name(source) and owned(path, source):
                found.append(path)
    return found


async def pages(urls, dst):
    folder, archive = dst / "web", dst / ".web"
    if not urls.is_file() or urls.is_symlink() or folder.is_symlink() or archive.is_symlink():
        raise ValueError("lien symbolique")
    mode = os.getenv("WEB_JS")
    if mode not in (None, "0", "1"):
        print("attention : web, WEB_JS doit valoir 0 ou 1", file=sys.stderr)
        return 1
    lines = urls.read_text(encoding="utf-8-sig").splitlines()
    folder.mkdir(exist_ok=True)
    archive.mkdir(exist_ok=True)
    failed = False
    wanted = set()
    existing = 0
    for number, line in enumerate(lines, 1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        try:
            url = checked(line)
            path = folder / page_name(url)
            if path in wanted:
                continue
            wanted.add(path)
            existing += int(path.is_file())
            await convert(url, path, archive, mode)
        except Exception as error:
            failed = True
            # Les URL et les erreurs réseau peuvent contenir des données privées.
            print(f"attention : web ligne {number} ({type(error).__name__}), conversion précédente conservée si présente",
                  file=sys.stderr)
    stale = unlisted(folder, wanted)
    if stale:
        total = len(stale) + existing
        if failed or not existing or 100 * len(stale) > int(os.getenv("PURGE_MAX", "20")) * total:
            print("attention : web, purge suspendue, vérifier la liste et PURGE_MAX", file=sys.stderr)
        else:
            for path in stale:
                print(f"retiré : web/{path.name}", file=sys.stderr)
                path.unlink()
    return int(failed)


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["html", "urls"])
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args(argv)
    try:
        if args.mode == "urls":
            return asyncio.run(pages(args.source, args.destination))
        body = markdown(args.source.read_text(encoding="utf-8-sig"), "")
        write(args.destination, body + "\n")
        return 0
    except Exception as error:
        print(f"attention : web, conversion impossible ({type(error).__name__})", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
