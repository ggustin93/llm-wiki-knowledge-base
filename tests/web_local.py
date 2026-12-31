"""Essai facultatif de Crawl4AI et Chromium, serveur et résolution DNS factices sur la boucle locale."""
import asyncio
import hashlib
import os
import socket
import sys
import tempfile
from pathlib import Path
from unittest.mock import patch

import aiohttp
from aiohttp import web

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import web_sources

# Un script de page qui tente de joindre un service local par chaque canal du navigateur.
HOSTILE = """<h1>Test</h1><script src="/slow.js" async></script><script>
const site = "127.0.0.1:%d";
const code = URL.createObjectURL(new Blob([`fetch("http://${site}", {mode: "no-cors"})`], {type: "text/javascript"}));
fetch(`http://${site}`, {mode: "no-cors"}).catch(() => {});
new Worker(code);
new SharedWorker(code);
new WebSocket(`ws://${site}`);
window.open(`http://${site}`);
const peer = new RTCPeerConnection({iceServers: [{urls: "stun:127.0.0.1:%d"},
  {urls: `turn:${site}?transport=tcp`, username: "a", credential: "b"}]});
peer.createDataChannel("x");
peer.createOffer().then(offer => peer.setLocalDescription(offer));
document.body.append("Script completed");
</script>"""


async def test_isolation():
    """Seul web_sources.fetch accède au réseau, jamais le navigateur."""
    reached = []

    class Udp(asyncio.DatagramProtocol):
        def datagram_received(self, data, addr):
            reached.append("UDP")

    def accept(reader, writer):
        reached.append("TCP")
        writer.close()

    async def slow(*args, **kw):
        # La page reste ouverte le temps que les requêtes interdites partent.
        await asyncio.sleep(3)
        return b"", "text/javascript"

    tcp = await asyncio.start_server(accept, "127.0.0.1", 0)
    udp, _ = await asyncio.get_running_loop().create_datagram_endpoint(Udp, local_addr=("127.0.0.1", 0))
    ports = tcp.sockets[0].getsockname()[1], udp.get_extra_info("sockname")[1]
    try:
        with patch.object(web_sources, "fetch", slow):
            html = await web_sources.render(None, "https://test.invalid/", HOSTILE % ports)
        assert "Script completed</body>" in html
        assert not reached, f"service local joint : {reached}"
    finally:
        tcp.close()
        udp.close()


async def test():
    requests = []

    async def serve(request):
        requests.append(request.path)
        if request.path == "/":
            raise web.HTTPFound("/article")
        if request.path == "/script.js":
            return web.Response(text='document.querySelector("main").textContent="Dynamic content";',
                                content_type="text/javascript")
        if request.path == "/invalid":
            return web.Response(text="Not HTML")
        return web.Response(text='<h1>Test</h1><main>Static body</main><script src="/script.js"></script>'
                                 '<img src="/ignored.jpg"><a href="/no">link</a>', content_type="text/html")

    app = web.Application()
    app.router.add_get("/{name:.*}", serve)
    runner = web.AppRunner(app)
    await runner.setup()
    await web.TCPSite(runner, "127.0.0.1", 0).start()

    class Local(aiohttp.abc.AbstractResolver):
        async def resolve(self, host, port=0, family=0):
            assert host == "test.invalid"
            return [dict(hostname=host, host="127.0.0.1", port=runner.addresses[0][1],
                         family=socket.AF_INET, proto=socket.IPPROTO_TCP, flags=0)]

        async def close(self):
            pass

    connector = aiohttp.TCPConnector
    url = "http://test.invalid/"
    try:
        # Le résolveur dirige uniquement le domaine de test vers le serveur du test.
        with patch.object(aiohttp, "TCPConnector", lambda **kw: connector(resolver=Local(), **kw)):
            try:
                await web_sources.capture(url, False)
            except ValueError:
                pass
            else:
                raise AssertionError("adresse non publique acceptée")
            assert not requests

        with (patch.object(aiohttp, "TCPConnector", lambda **kw: connector(resolver=Local())),
              tempfile.TemporaryDirectory() as tmp):
            root = Path(tmp)
            urls = root / "urls.txt"
            urls.write_text(url)
            for js in ("0", "1"):
                os.environ["WEB_JS"] = js
                assert await web_sources.pages(urls, root) == 0
                page, = (root / "web").glob("*.md")
                text = page.read_text()
                assert 'url: "http://test.invalid/article"' in text
                assert ("Dynamic content" if js == "1" else "Static body") in text
                assert "[link](http://test.invalid/no)" in text
                sha = text.split("\nsha256: ")[1].splitlines()[0]
                snapshot = root / ".web" / (sha + ".html")
                assert sha == hashlib.sha256(snapshot.read_bytes()).hexdigest()
            assert requests == ["/", "/article", "/", "/article", "/script.js"]
            urls.write_text(url + "invalid")
            try:
                await web_sources.capture(url + "invalid", False)
            except ValueError:
                pass
            else:
                raise AssertionError("réponse non HTML acceptée")
    finally:
        await runner.cleanup()


asyncio.run(test())
asyncio.run(test_isolation())
print("web : HTTP, redirection, HTML, JavaScript, captures et isolation du navigateur vérifiés")
