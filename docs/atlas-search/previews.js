// Previews use the content already served. No model calls or external link requests.
(() => {
  const card = select("#link-preview");
  const targets = "#page a, .citation, #breadcrumbs a, #page-list a, #map a, #neighbours a, #open-page";
  let active, showTimer, hideTimer;

  async function excerpt(link) {
    if (link.classList.contains("citation")) {
      const doc = documents.find(d => d.slug === link.dataset.document);
      const part = doc.sections.find(s => s.id === link.dataset.section) || doc.sections[0];
      return {source: true, title: part.title, label: doc.title, text: part.body.split("\n\n")[0]};
    }
    const slug = link.hash.slice("#wiki/".length);
    if (!Object.hasOwn(pages, slug)) return;
    const body = await readPage(slug);
    // Headings and reader's notes come before the subject itself.
    const [first = "", next = ""] = body.split("\n\n").filter(block => !/^(#|>)/.test(block));
    // An opening that only announces a list needs its first item.
    const opening = first.endsWith(":") ? first + "\n" + next.split("\n")[0] : first;
    const text = opening.replace(/ \((\[\[raw\/md\/[^\]]+\]\](; )?)+\)/g, "")
      .replace(/\[\[[^|\]]+\|([^\]]+)\]\]/g, "$1").replace(/\*\*|\x60|^- /gm, "")
      .replaceAll(" \u2014 ", " · ");
    const page = pages[slug];
    return {title: page.title, label: "Wiki · " + corpus.kinds[page.kind].group, text};
  }

  function dismiss() {
    clearTimeout(showTimer);
    clearTimeout(hideTimer);
    active?.removeAttribute("aria-describedby");
    active = null;
    card.hidden = true;
  }

  function position(link) {
    const node = link.closest(".node");
    const rect = link.getBoundingClientRect();
    const width = document.documentElement.clientWidth;
    // Keep the circle available for exploring connections while the link is previewed.
    const circle = node?.getBoundingClientRect();
    const bottom = Math.max(rect.bottom, circle?.bottom ?? rect.bottom);
    const above = Math.min(rect.top, circle?.top ?? rect.top);
    const below = innerHeight - bottom;
    card.classList.toggle("node-preview", Boolean(node));
    const centre = rect.left + rect.width / 2;
    const inset = Math.max(12, (width - 720) / 2);
    const left = Math.min(centre - card.offsetWidth / 2, width - card.offsetWidth - inset);
    card.style.left = Math.max(inset, left) + "px";
    if (pageList.contains(link) && rect.right + card.offsetWidth + 32 <= width) {
      card.style.left = rect.right + 18 + "px";
      card.style.maxHeight = innerHeight - 24 + "px";
      card.style.top = Math.min(rect.top, innerHeight - card.offsetHeight - 12) + "px";
      return;
    }
    card.style.maxHeight = Math.max(0, Math.max(above, below) - 24) + "px";
    const preferAbove = node?.dataset.kind === "acteurs" && above >= card.offsetHeight + 24;
    const top = !preferAbove && (below >= card.offsetHeight + 24 || below >= above)
      ? bottom + 10 : above - card.offsetHeight - 10;
    card.style.top = top + "px";
  }

  function schedule(link, delay) {
    clearTimeout(hideTimer);
    if (active === link) return;
    dismiss();
    active = link;
    showTimer = setTimeout(async () => {
      let data;
      try {
        data = await excerpt(link);
      } catch {
        return; // A preview failure should never interrupt navigation.
      }
      if (!data || active !== link || !link.isConnected) return;
      (link.closest("dialog") || document.body).append(card);
      card.querySelector("use").setAttribute("href", data.source ? "#file" : "#book");
      const label = card.querySelector("span");
      label.lang = data.source ? corpus.lang : "en";
      label.textContent = data.label;
      card.querySelector("strong").textContent = data.title;
      card.querySelector("p").textContent = data.text;
      card.hidden = false;
      position(link);
      link.setAttribute("aria-describedby", card.id);
    }, delay);
  }

  document.addEventListener("pointerover", event => {
    if (event.pointerType === "touch") return;
    const link = event.target.closest(targets);
    if (link) schedule(link, 300);
  });
  document.addEventListener("pointerout", event => {
    if (!active?.contains(event.target) || active.contains(event.relatedTarget)) return;
    if (card.hidden) dismiss();
    else hideTimer = setTimeout(dismiss, 160);
  });
  card.onpointerenter = () => clearTimeout(hideTimer);
  card.onpointerleave = dismiss;
  document.addEventListener("focusin", event => {
    if (event.target.matches(targets) && event.target.matches(":focus-visible")) {
      schedule(event.target, 120);
    } else dismiss();
  });
  document.addEventListener("focusout", dismiss);
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && active) {
      if (!card.hidden) event.preventDefault();
      dismiss();
    }
  });
  document.addEventListener("pointerdown", event => {
    if (!card.contains(event.target)) dismiss();
  });
  document.addEventListener("scroll", event => {
    if (event.target !== card && !card.hidden) dismiss();
  }, true);
  window.addEventListener("resize", dismiss);
  window.addEventListener("hashchange", dismiss);
})();
