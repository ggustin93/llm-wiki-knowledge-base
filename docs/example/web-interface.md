# Reproduce the Quartz screenshot

From the repository root, serve the example wiki in a temporary base. For Search, Wiki and Network in one interface, use the [Atlas demo](../atlas-search/README.md).

```sh
kb="$(mktemp -d)/atlas"
scripts/new-kb.sh "$kb" atlas
cp -R docs/example/wiki/. "$kb/wiki/"
cd "$kb"
scripts/site.sh --prepare
scripts/site.sh
```

Open [the Atlas project page](http://127.0.0.1:8080/projets/atlas) in Chromium in light mode. Capture the top of the page at 1120 × 510 CSS pixels with a device scale factor of 2. Save the unedited PNG as [web-interface.png](../assets/web-interface.png) in the original repository. Stop the server with Ctrl+C.
