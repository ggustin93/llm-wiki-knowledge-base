#!/usr/bin/env bash
# Lecteur du pilote AI Act, parcours A et B, par HTTP, avec une doublure de qmd et un wiki fictif.
# Ni réseau, ni vrai qmd, ni navigateur.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans le pilote.
if [[ ! -d docs/ai-act-ux/lecteur ]]; then
  echo "ignoré : lecteur AI Act absent (docs/ai-act-ux/lecteur)"
  exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux-lecteur.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

# La doublure note chaque appel et répond d'après le texte de la ligne « vec: ».
cat >"$tmp/bin/qmd" <<'PY'
#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

args = sys.argv[1:]
appel = {"args": args, "env": {k: v for k, v in os.environ.items()
                               if k.startswith("QMD_") or k == "INDEX_PATH"}}
if args[:2] == ["collection", "add"]:
    appel["indexes"] = {p.name: p.read_text(encoding="utf-8") for p in Path(args[2]).rglob("*") if p.is_file()}
with open(os.environ["DOUBLURE_JOURNAL"], "a", encoding="utf-8") as journal:
    journal.write(json.dumps(appel) + "\n")
if args[0] == "query":
    texte = args[1].split("vec: ")[1]
    if texte == "panne":
        sys.exit("qmd en panne")

    reponses = {"deployer": ["art_26.par_2", "art_3.pt_4", "art_16.pt_h", "anx_III.pt_5.pt_b"],
                "article 6(3)": ["art_26.par_2", "art_6.par_3"]}
    print(json.dumps([{"file": f"qmd://ai-act/{nom}.md"} for nom in reponses.get(texte, [])]))
PY
chmod +x "$tmp/bin/qmd"

python3 -I - "$tmp" <<'PY'
import http.client
import json
import os
import re
import subprocess
import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlencode, urlsplit

tmp = Path(sys.argv[1])
extrait = json.loads(Path("docs/ai-act-ux/extrait.json").read_text(encoding="utf-8"))
passages = {p["id"]: p for u in extrait["unites"] for p in u["passages"]}
SEULS = {"meta", "link", "input", "br"}


class Page(HTMLParser):
    """Texte de chaque élément, avec ses attributs et la chaîne de ses ancêtres."""

    def __init__(self, source):
        super().__init__()
        self.source, self.elements, self.pile = source, [], []
        self.feed(source)
        assert not self.pile, "balises non fermées : " + str([e["tag"] for e in self.pile])

    def handle_starttag(self, tag, attrs):
        e = {"tag": tag, "attrs": dict(attrs), "texte": "", "parents": list(self.pile)}
        self.elements.append(e)
        if tag not in SEULS:
            self.pile.append(e)

    def handle_endtag(self, tag):
        assert self.pile.pop()["tag"] == tag, tag

    def handle_data(self, data):
        for e in self.pile:
            e["texte"] += data

    def id(self, ident):
        trouves = [e for e in self.elements if e["attrs"].get("id") == ident]
        assert len(trouves) == 1, f"{ident} : {len(trouves)} élément(s)"
        return trouves[0]

    def dans(self, parent, classe=None, tag=None):
        return [e for e in self.elements if parent in e["parents"] and (tag is None or e["tag"] == tag)
                and (classe is None or classe in e["attrs"].get("class", "").split())]

    @property
    def texte(self):
        """Le texte de la page tel qu'il s'affiche : suites de blancs réduites, sauf l'insécable."""
        return re.sub(r"[ \n]+", " ", self.elements[0]["texte"])


journal = tmp / "journal.jsonl"
env = {**os.environ, "PATH": f"{tmp / 'bin'}{os.pathsep}{os.environ['PATH']}",
       "DOUBLURE_JOURNAL": str(journal), "HOME": str(tmp),
       # Des réglages de la machine que le lecteur ne doit pas transmettre à qmd.
       "INDEX_PATH": "/index/global.sqlite", "QMD_EMBED_API_URL": "https://exemple.invalid"}


def demarrer(*options):
    """Le serveur lancé et son adresse, lue dans sa sortie."""
    processus = subprocess.Popen([sys.executable, "-I", "docs/ai-act-ux/lecteur/serve.py", "--port", "0", *options],
                                 env=env, stdout=subprocess.PIPE, stderr=(tmp / "stderr").open("w"), text=True)
    for ligne in processus.stdout:
        trouve = re.search(r"http://(127\.0\.0\.1:\d+)", ligne)
        if trouve:
            return processus, trouve.group(1)
    raise AssertionError((tmp / "stderr").read_text())


serveur, hote = demarrer()
try:

    def brut(chemin, **entetes):
        connexion = http.client.HTTPConnection(hote, timeout=20)
        connexion.request("GET", chemin, headers=entetes)
        reponse = connexion.getresponse()
        corps = reponse.read().decode("utf-8")
        connexion.close()
        return reponse, corps

    def page(chemin, statut=200):
        reponse, corps = brut(chemin)
        assert reponse.status == statut, (chemin, reponse.status, corps)
        return Page(corps)

    def suivre(lien):
        """Ouvre un lien comme le navigateur : la page, puis l'élément visé par le fragment."""
        url = urlsplit(lien)
        p = page(url.path + ("?" + url.query if url.query else ""))
        return p, p.id(url.fragment)

    # Lecture : version, limites, table des matières et texte complet, au caractère près.
    vus = []
    for chemin in ["/"] + ["/" + u["id"] for u in extrait["unites"]]:
        p = page(chemin)
        for attendu in ("27 July 2026", "02024R1689-20260727", "Regulation (EU) 2024/1689", "30 December 2026",
                        "contains Articles 3, 6, 16, 26 and 27 and Annex III", "▼M1 marks an amended passage",
                        "Absence from the extract says nothing about the rest of the law",
                        "only the text published in the Official Journal is authentic"):
            assert attendu in p.texte, (chemin, attendu)
        assert p.elements[0]["attrs"]["lang"] == "en-GB"
        # L'interface est en anglais : le texte figé et elle n'ont ni guillemets français ni accents.
        assert not re.search("[«»àâçéèêëîïôùû]", p.source), (chemin, re.findall("[^ ]*[«»àâçéèêëîïôùû][^ ]*", p.source))
        sommaire = p.id("sommaire")
        liens = [e["attrs"]["href"] for e in p.dans(sommaire, tag="a")]
        for u in extrait["unites"]:
            assert f"/{u['id']}#{u['id']}" in liens, (chemin, u["id"])
            for passage in u["passages"]:
                if passage["parent"] == u["id"]:
                    assert f"/{u['id']}#{passage['id']}" in liens, (chemin, passage["id"])
    for u in extrait["unites"]:
        p = page("/" + u["id"])
        assert u["titre"] in p.id(u["id"])["texte"]
        affiches = [e for e in p.elements if "passage" in e["attrs"].get("class", "").split()]
        assert [e["attrs"]["id"] for e in affiches] == [q["id"] for q in u["passages"]]
        for e in affiches:
            q = passages[e["attrs"]["id"]]
            assert [t["texte"] for t in p.dans(e, "texte")] == [q["texte"]], q["id"]
            assert [t["texte"] for t in p.dans(e, "numero")] == ([q["numero"]] if "numero" in q else []), q["id"]
            vus.append(q["id"])
    assert len(vus) == 179
    print("lecture : version, limites, table des matières et 179 passages conformes")

    # Recherche : seuls les textes des passages sont indexés, dans un index jetable.
    appels = [json.loads(ligne) for ligne in journal.read_text(encoding="utf-8").splitlines()]
    assert [a["args"][0] for a in appels] == ["collection", "embed"], appels
    assert appels[0]["indexes"] == {i + ".md": q["texte"] + "\n" for i, q in passages.items()}

    def requetes():
        """Les recherches passées à qmd, dont chaque appel vise l'index jetable."""
        appels = [json.loads(ligne) for ligne in journal.read_text(encoding="utf-8").splitlines()]
        for a in appels:
            assert set(a["env"]) == {"INDEX_PATH", "QMD_CONFIG_DIR"}, a["env"]
            assert a["env"]["INDEX_PATH"] != "/index/global.sqlite"
            for chemin in a["env"].values():
                assert not Path(chemin).is_relative_to(tmp / ".cache"), chemin
        return [a["args"] for a in appels if a["args"][0] == "query"]

    def classement(p):
        return [e["attrs"]["href"].split("#")[1] for e in p.elements
                if "resultat" in e["attrs"].get("class", "").split()]

    # L'ordre est celui de qmd, qui rend toujours les passages les plus proches : la page le dit.
    p = page("/?q=deployer")
    attendu = ["art_26.par_2", "art_3.pt_4", "art_16.pt_h", "anx_III.pt_5.pt_b"]
    assert classement(p) == attendu, classement(p)
    assert "4 passages for ‘deployer’" in p.id("resultats")["texte"]
    assert "even when none of them answers the question" in p.texte
    assert p.id("r1")["texte"] == "Article 26(2)"
    for ident in attendu:
        assert passages[ident]["texte"] in [e["texte"] for e in p.elements], ident
    assert requetes() == [["query", "lex: deployer\nvec: deployer", "--no-rerank", "-c", "ai-act",
                           "-n", "10", "--json"]]
    champ = [e for e in p.elements if e["attrs"].get("name") == "q"]
    assert champ[0]["attrs"]["value"] == "deployer"
    # La même requête rend le même classement sans nouvel appel.
    assert classement(page("/?q=++deployer+")) == attendu and len(requetes()) == 1

    # Aucun résultat : la page le dit, et la table des matières reste là.
    p = page("/?q=apple+pie+recipe")
    assert classement(p) == [] and "No passage found" in p.id("resultats")["texte"]
    p.id("sommaire")
    avant = len(requetes())
    assert "No passage found" in page("/?q=%3F%21").id("resultats")["texte"]
    assert len(requetes()) == avant
    # Une espace insécable copiée du texte et des guillemets ne cassent pas la requête.
    page("/?q=article%C2%A06+%22high+risk")
    assert requetes()[-1][1] == "lex: article 6 high risk\nvec: article 6 high risk"
    # Un tiret en début de mot serait une exclusion, que qmd refuse ; dans un mot, il reste.
    page("/?q=-article+%22-6+high-risk")
    assert requetes()[-1][1] == "lex: article 6 high risk\nvec: article 6 high-risk"
    # qmd en panne : l'erreur est dite, la lecture reste possible.
    p = page("/?q=panne", 503)
    assert "Search unavailable" in p.texte
    p.id("sommaire")
    for refusee in ("a" * 241, "a%00b"):
        assert "Request refused" in page("/?q=" + refusee, 400).texte
    print("recherche : index isolé, ordre de qmd, absence de résultat et pannes conformes")

    # Du résultat au passage exact, à ses voisins, à un renvoi, puis retour au même résultat.
    def liens(p, element, classe=None):
        return [e["attrs"]["href"] for e in p.dans(element, classe, "a")]

    resultats = page("/?q=deployer")
    p, vise = suivre(resultats.id("r2")["attrs"]["href"])
    assert vise["attrs"]["id"] == "art_3.pt_4" and vise["attrs"]["tabindex"] == "-1"
    p.id("art_3.pt_3"), p.id("art_3.pt_5")
    # De l'article 3 à l'article 6 puis à l'annexe III, par les liens des pages : la recherche suit.
    p, vise = suivre([h for h in liens(p, p.id("sommaire")) if h.endswith("#art_6.par_1b")][0])
    renvoi = p.dans(vise, "renvoi", "a")
    assert [e["texte"] for e in renvoi] == ["Article 6(1a)"]
    p, vise = suivre([h for h in liens(p, p.id("art_6.par_2"), "renvoi") if h.endswith("#anx_III")][0])
    assert vise["tag"] == "h1" and "ANNEX" in vise["texte"]
    # Le titre de l'annexe III renvoie lui-même à l'article 6.
    p, vise = suivre([h for h in (e["attrs"]["href"] for e in p.elements if "renvoi" in e["attrs"].get("class", "").split()
                                  and e["tag"] == "a") if h.endswith("#art_6.par_2")][0])
    retours = {e["attrs"]["href"] for e in p.elements if "retour" in e["attrs"].get("class", "").split()}
    assert len(retours) == 1, retours
    p, vise = suivre(retours.pop())
    assert vise["attrs"]["id"] == "r2" and "resultat" in vise["attrs"]["class"]
    assert classement(p) == attendu
    assert [e for e in p.elements if e["attrs"].get("name") == "q"][0]["attrs"]["value"] == "deployer"

    # Un lien direct sans recherche ouvre le même passage, sans lien de retour.
    p, vise = suivre("/art_3#art_3.pt_4")
    assert [e["texte"] for e in p.dans(vise, "texte")] == [passages["art_3.pt_4"]["texte"]]
    assert not [e for e in p.elements if "retour" in e["attrs"].get("class", "").split()]
    assert liens(p, vise, "direct") == ["/art_3#art_3.pt_4"]
    # Le passage visé mène à la version et aux limites, que le saut a fait sortir de l'écran.
    assert "#avis" in liens(p, vise) and "27 July 2026" in p.id("avis")["texte"]
    # Au clavier, une nouvelle recherche part du passage, sans remonter tout l'article.
    assert "/#q" in liens(p, vise) and page("/").id("q")["tag"] == "input"
    # Un rang inventé dans l'adresse n'est pas repris.
    assert "%3Cb%3E" not in brut("/art_3?q=x&r=%3Cb%3E")[1]

    # Chaque renvoi est montré une fois : un lien vers sa cible, ou « outside the extract » sans lien.
    for u in extrait["unites"]:
        p = page("/" + u["id"])
        for q in u["passages"]:
            e = p.id(q["id"])
            internes = {r["cible"] for r in q["renvois"] if r["statut"] == "interne"}
            montres = [h.split("#")[1] for h in liens(p, e, "renvoi")]
            assert sorted(montres) == sorted(internes), q["id"]
            for lien in liens(p, e, "renvoi"):
                assert urlsplit(lien).path[1:] in {v["id"] for v in extrait["unites"]}
            dehors = {r["texte"] for r in q["renvois"] if r["statut"] != "interne"}
            assert sorted(x["texte"] for x in p.dans(e, "hors")) == sorted(
                t + " (outside the extract)" for t in dehors), q["id"]
    p = page("/art_49", 404)
    assert "art_49" in p.texte and "is not in the extract" in p.texte
    p.id("sommaire")
    print("parcours : passage exact, renvois, liens directs et retour au résultat conformes")

    # Une disposition citée par son numéro s'ouvre directement ; les résultats restent ceux de qmd.
    def acces(requete):
        """Les liens directs, puis les mentions sans lien, au-dessus des résultats."""
        p = page("/?" + urlencode({"q": requete}))
        blocs = [e for e in p.elements if e["attrs"].get("id") == "acces"]
        if not blocs:
            return [], []
        return ([h.split("#")[1] for h in liens(p, blocs[0], "disposition")],
                [e["texte"] for c in ("hors", "non-resolu") for e in p.dans(blocs[0], c)])

    p = page("/?" + urlencode({"q": "article 6(3)"}))
    assert classement(p) == ["art_26.par_2", "art_6.par_3"]
    ids = [e["attrs"].get("id") for e in p.elements]
    assert ids.index("resultats") < ids.index("acces") < ids.index("r1")
    assert "Provision cited: Article 6(3)" in p.id("acces")["texte"]
    p, vise = suivre(liens(p, p.id("acces"), "disposition")[0])
    assert vise["attrs"]["id"] == "art_6.par_3"
    p, vise = suivre(p.dans(vise, "retour", "a")[0]["attrs"]["href"])
    assert vise["attrs"]["id"] == "resultats" and classement(p) == ["art_26.par_2", "art_6.par_3"]
    for requete, attendus in {
        "Article 6(3)": ["art_6.par_3"],
        "Art. 6 (3)": ["art_6.par_3"],
        "art 6(3)": ["art_6.par_3"],
        "article 6.3": ["art_6.par_3"],
        "article 6 paragraph 3": ["art_6.par_3"],
        "Article 6, para. 3": ["art_6.par_3"],
        "art. 6 § 3": ["art_6.par_3"],
        "paragraph 3 of Article 6": ["art_6.par_3"],
        "what does paragraph 3 of article 6 say?": ["art_6.par_3"],
        "article 6(1a)": ["art_6.par_1a"],
        "Article 6(3), first subparagraph": ["art_6.par_3"],
        "second subparagraph of Article 6(3)": ["art_6.par_3.al_2"],
        "the second subparagraph of paragraph 3 of Article 6": ["art_6.par_3.al_2"],
        "article 6 paragraph 3 2nd sub-paragraph": ["art_6.par_3.al_2"],
        "article 6(3) subparagraph 2": ["art_6.par_3.al_2"],
        "Article 6(3), second subparagraph, point (a)": ["art_6.par_3.al_2.pt_a"],
        # Usage courant : l'alinéa qui porte la liste est souvent omis.
        "Art. 6(3)(a)": ["art_6.par_3.al_2.pt_a"],
        "article 6 paragraph 3 point a": ["art_6.par_3.al_2.pt_a"],
        "point (a) of Article 6(3)": ["art_6.par_3.al_2.pt_a"],
        "point a of article 6(3)": ["art_6.par_3.al_2.pt_a"],
        "article 3 point 4": ["art_3.pt_4"],
        "Article 3(4)": ["art_3.pt_4"],
        "Article 3, point (14a)": ["art_3.pt_14a"],
        "article 3(61)(a)(iii)": ["art_3.pt_61.pt_a.pt_iii"],
        "article 16, first subparagraph": ["art_16.al_1"],
        "ARTICLE 16 POINT H": ["art_16.pt_h"],
        "article 16 point h CE marking": ["art_16.pt_h"],
        "annex III": ["anx_III"],
        "annex 3": ["anx_III"],
        "Annex III point 5(b)": ["anx_III.pt_5.pt_b"],
        "Annex III, point 5, point (b)": ["anx_III.pt_5.pt_b"],
        "annex III 5 b": ["anx_III.pt_5.pt_b"],
        "annex III 5b": ["anx_III.pt_5.pt_b"],
        "Annex III(5)(b)": ["anx_III.pt_5.pt_b"],
        "point 5 (b) of Annex III": ["anx_III.pt_5.pt_b"],
        "point (b) of point 5 of annex III": ["anx_III.pt_5.pt_b"],
        "article 6 and annex III, point 2": ["art_6", "anx_III.pt_2"],
        "Article 26 of Regulation (EU) 2024/1689": ["art_26"],
        "article 26 of the AI Act": ["art_26"],
        "AI Act article 26": ["art_26"],
        "article 26 of this Regulation": ["art_26"],
        "article 26 of the Regulation on artificial intelligence": ["art_26"],
        "automated decision, article 26": ["art_26"],
        "article 26 obligations under national law": ["art_26"],
        "article 26 of the obligations under national law": ["art_26"],
        "article 6 points to check": ["art_6"],
        "article 6 from the point of view of a provider": ["art_6"],
        "article 6 point a provider must know": ["art_6"],
    }.items():
        assert acces(requete) == (attendus, []), (requete, acces(requete))
    # La désignation affichée par le lecteur, recopiée dans la recherche, rouvre le même passage.
    libelles = {}
    for unite in extrait["unites"]:
        p = page("/" + unite["id"])
        for e in [e for e in p.elements if "passage" in e["attrs"].get("class", "").split()]:
            libelles[e["attrs"]["id"]] = e["attrs"]["aria-label"]
            assert acces(e["attrs"]["aria-label"]) == ([e["attrs"]["id"]], []), e["attrs"]["aria-label"]
    assert libelles["art_6.par_3.al_2.pt_a"] == "Article 6(3), second subparagraph, point\xa0(a)"
    assert libelles["anx_III.pt_5.pt_b"] == "ANNEX III, point\xa05(b)"
    # Une énumération sans autre acte garde son premier passage, celui-ci nommé ou non.
    for requete in ("Article 6(1) and (2)", "Article 6(1) and (2) of this Regulation",
                    "Article 6(1) and (2) of Regulation (EU) 2024/1689"):
        assert acces(requete) == (["art_6.par_1"], []), (requete, acces(requete))
    # Hors de l'extrait : les mots des renvois hors extrait. L'article 6 du RGPD n'est pas celui-ci.
    for requete, mention in {
        "article 5": "article 5", "obligations of Article 50(2)": "Article 50(2)", "annex I": "annex I",
        "Article 6 GDPR": "Article 6 GDPR", "article 6 of the GDPR": "article 6 of the GDPR",
        "GDPR article 6": "GDPR article 6", "Article 6(1)(f) GDPR": "Article 6(1)(f) GDPR",
        "Article 6 of Regulation (EU) 2016/679": "Article 6 of Regulation (EU) 2016/679",
        "Article 3(4) of Directive (EU) 2016/680": "Article 3(4) of Directive (EU) 2016/680",
        "article 6 of the General Data Protection Regulation": "article 6 of the General Data Protection Regulation",
        "article 16 of the Digital Services Act": "article 16 of the Digital Services Act",
        "article 6 of the Charter of Fundamental Rights": "article 6 of the Charter of Fundamental Rights",
        "article 6 of the AI Liability Directive": "article 6 of the AI Liability Directive",
        # L'acte nommé à la fin d'une énumération vaut pour toute l'énumération.
        "Article 6(1) and (2) of Regulation (EU) 2016/679": "Article 6(1) and (2) of Regulation (EU) 2016/679",
        "Article 6(1), (2) and (3) GDPR": "Article 6(1), (2) and (3) GDPR",
        "Article 6(3)(a) or (b) of the GDPR": "Article 6(3)(a) or (b) of the GDPR",
        "Article 6(1), and paragraph 2, of the GDPR": "Article 6(1), and paragraph 2, of the GDPR",
        "Article 6 and 7 of the GDPR": "Article 6 and 7 of the GDPR",
    }.items():
        assert acces(requete) == ([], [mention + " (outside the extract)"]), (requete, acces(requete))
    # L'article est là, pas ce paragraphe : ni lien trompeur, ni « outside the extract ».
    assert acces("article 6(99)") == ([], ["article 6(99) (not found in the extract)"])
    # Sans article ni annexe, rien n'est deviné.
    for requete in ("paragraph 3", "point (a)", "deployer", "annex it to the file", "smart 6", "article"):
        assert acces(requete) == ([], []), requete
    # L'accès direct reste proposé quand la recherche ne rend rien.
    p = page("/?q=article+26")
    assert classement(p) == [] and liens(p, p.id("acces"), "disposition") == ["/art_26?q=article+26#art_26"]
    print("dispositions : numéros reconnus, hors extrait et introuvables distingués")

    # Boucle locale : ni ressource distante, ni script, ni autre hôte, ni saisie interprétée.
    reponse, corps = brut("/?q=%3Cscript%3Ealert(1)%3C/script%3E%22%27")
    assert "<script" not in corps and "&lt;script&gt;" in corps
    assert "default-src 'none'" in reponse.getheader("Content-Security-Policy")
    assert reponse.getheader("Referrer-Policy") == "no-referrer"
    assert brut("/", Host="exemple.invalid")[0].status == 403
    for chemin in ("/../extrait.json", "/serve.py", "/art_3.pt_4"):
        assert brut(chemin)[0].status == 404, chemin
    reponse, corps = brut("/style.css")
    assert reponse.status == 200 and "url(" not in corps and "@import" not in corps
    print("serveur : hôte, échappement et ressources conformes")

    # Parcours B : le même lecteur, avec les synthèses d'une base fictive.
    base = tmp / "base"

    def ecrire(nom, corps, racine=base):
        fichier = racine / "wiki" / (nom + ".md")
        fichier.parent.mkdir(parents=True, exist_ok=True)
        fichier.write_text('---\ntitle: "In the frontmatter"\nsources: []\n---\n' + corps, encoding="utf-8")

    ecrire("roles/deployer", """# Deployer & co

> A remark: see [[extract-and-limits|the limits]].

A **deployer** uses a system ([[raw/md/article-3#art_3.pt_4|Article 3, point (4)]]).

## Duties

- **Oversight.** Assign it ([[raw/md/article-26#art_26.par_2|Article 26(2)]]).
- Assign it well ([[raw/md/article-26#art_26.par_2|Article 26(2)]]; [[raw/md/article-6#art_6.par_3.al_2.pt_a|Article 6(3)(a)]]).

1. First.
2. Second ([[raw/md/annex-iii#anx_III.pt_5.pt_b|Annex III, point 5(b)]]).

### Elsewhere

All of [[raw/md/article-16|Article 16]]. See [[topics/oversight|Oversight]], [[sources/article-27|Article 27]] and
[[roles/absent|an absent page]].
""")
    ecrire("topics/oversight", """# Oversight

By natural persons ([[raw/md/article-26#art_26.par_2|Article 26(2)]]; [[raw/md/article-27#art_27.par_3|Article 27(3)]]).
""")
    ecrire("topics/hostile", """# Hostile <b onclick="x">"title"</b>

<script>alert(1)</script> <img src=x onerror=alert(1)> **<i onclick=x>bold</i>**
[click](javascript:alert(1)) ![pixel](https://exemple.invalid/x.png) <https://exemple.invalid>

- [[raw/md/article-6#art_6.par_1|<b onclick=x>label</b>]]
  - nested item

| a | b |

```
[[raw/md/article-6#art_6.par_2"><script>|broken anchor]]
```

[[../../dehors|escape]] [[raw/md/article-9#art_9.par_1|Article 9(1)]] [[raw/md/article-3#art_6.par_1|wrong file]]
[[raw/md/article-6#art_6.par_99|Article 6(99)]] <!-- [[raw/md/article-6#art_6.par_4|Article 6(4)]] -->
""")
    ecrire("extract-and-limits", "# The limits\n\nOpen point ([[raw/md/article-6#art_6.par_5|Article 6(5)]]).\n")
    ecrire("sources/article-27", "# Article 27\n\nSource page text ([[raw/md/article-27#art_27.par_4|Article 27(4)]]).\n")
    ecrire("index", "# Index\n\nIndex text.\n")

    CHEMINS = ["/", "/?q=deployer", "/?q=article+6%283%29", "/?q=apple+pie", "/art_49", "/art_3?q=deployer&r=2"]
    CHEMINS += ["/" + u["id"] for u in extrait["unites"]]
    pages_a = {c: brut(c)[1] for c in CHEMINS}
    # A ne laisse voir ni synthèse, ni lien, ni feuille de style de B.
    for chemin, corps in pages_a.items():
        assert not re.search(r"synthes[ie]s|/roles|/topics|extract-and-limits", corps, re.IGNORECASE), chemin
    for chemin in ("/roles/deployer", "/topics/oversight", "/extract-and-limits", "/syntheses.css"):
        assert brut(chemin)[0].status == 404, chemin
    print("parcours A : aucune trace des synthèses")

    serveur.terminate()
    serveur.wait()
    recherches_a = requetes()
    avant = len(journal.read_text(encoding="utf-8").splitlines())
    serveur, hote = demarrer("--base", str(base))

    # B n'indexe que les passages, comme A, et passe les mêmes recherches à qmd.
    indexation = [json.loads(ligne) for ligne in journal.read_text(encoding="utf-8").splitlines()[avant:]]
    assert [a["args"][0] for a in indexation] == ["collection", "embed"]
    assert indexation[0]["indexes"] == appels[0]["indexes"]
    for chemin, corps in pages_a.items():
        p = brut(chemin)[1]
        # Hors des ajouts de B, la page est celle de A : version, limites, texte, résultats et leur ordre.
        for ajout in (r'\n<link rel="stylesheet" href="/syntheses.css">', r' <a href="#syntheses">Syntheses</a>',
                      r'<div class="lateral">\n<nav id="syntheses".*?</nav>\n', r'<p class="citee[^"]*">.*?</p>\n'):
            p = re.sub(ajout, "", p, flags=re.DOTALL)
        assert p.replace("</nav>\n</div>\n</div>", "</nav>\n</div>") == corps, chemin
    assert classement(page("/?q=deployer")) == attendu
    recherches_b = requetes()[len(recherches_a):]
    assert len(recherches_b) == 3 and all(r in recherches_a for r in recherches_b), recherches_b
    assert brut("/syntheses.css")[0].status == 200 and "url(" not in brut("/syntheses.css")[1]
    print("parcours B : mêmes pages et même classement que A, synthèses non indexées")

    def citee(p, ident):
        """Les synthèses annoncées sous un passage : (titre, adresse)."""
        return [(e["texte"], e["attrs"]["href"]) for bloc in p.dans(p.id(ident), "citee") for e in p.dans(bloc, tag="a")]

    # Du passage aux synthèses : une fois chacune, et le lien atteint la citation elle-même.
    p = page("/art_26")
    assert citee(p, "art_26.par_2") == [("Deployer & co", "/roles/deployer#c-art_26.par_2"),
                                        ("Oversight", "/topics/oversight#c-art_26.par_2")]
    # Même numéro dans un autre article, passage voisin : rien. La page le dit au lieu de se taire.
    for ident in ("art_26.par_1", "art_26.par_3"):
        assert citee(p, ident) == [] and "No synthesis cites this passage" in p.id(ident)["texte"], ident
    for unite, ident in (("art_27", "art_27.par_2"), ("art_6", "art_6.par_2"), ("art_6", "art_6.par_3"),
                         ("art_6", "art_6.par_3.al_2")):
        assert citee(page("/" + unite), ident) == [], ident
    assert citee(page("/art_6"), "art_6.par_3.al_2.pt_a") == [("Deployer & co", "/roles/deployer#c-art_6.par_3.al_2.pt_a")]
    # Ni la page des limites, ni les pages de sources ne sont des synthèses.
    assert citee(page("/art_6"), "art_6.par_5") == [] and citee(page("/art_27"), "art_27.par_4") == []
    # Une unité citée en entier ne vaut pour aucun de ses paragraphes.
    p = page("/art_16")
    for q in [u for u in extrait["unites"] if u["id"] == "art_16"][0]["passages"]:
        assert citee(p, q["id"]) == [], q["id"]
    entete = [e for e in p.elements if "citee" in e["attrs"].get("class", "").split()][0]
    assert "whole" in entete["texte"] and liens(p, entete) == ["/roles/deployer#c-art_16"]

    # Chaque citation ouvre son passage. Les ancres sont stables, et uniques dans la page.
    p = page("/roles/deployer")
    citations = [(e["attrs"]["id"], e["texte"], e["attrs"]["href"]) for e in p.elements
                 if "citation" in e["attrs"].get("class", "").split()]
    assert citations == [
        ("c-art_3.pt_4", "Article 3, point (4)", "/art_3#art_3.pt_4"),
        ("c-art_26.par_2", "Article 26(2)", "/art_26#art_26.par_2"),
        ("c-art_26.par_2-2", "Article 26(2)", "/art_26#art_26.par_2"),
        ("c-art_6.par_3.al_2.pt_a", "Article 6(3)(a)", "/art_6#art_6.par_3.al_2.pt_a"),
        ("c-anx_III.pt_5.pt_b", "Annex III, point 5(b)", "/anx_III#anx_III.pt_5.pt_b"),
        ("c-art_16", "Article 16", "/art_16#art_16")], citations
    for _, _, lien in citations:
        assert suivre(lien)[1]["attrs"]["tabindex"] == "-1"
    # Titre, listes, remarque et gras. Le frontmatter ne s'affiche pas.
    assert p.id("titre")["texte"] == "Deployer & co" and "frontmatter" not in p.texte
    corps = p.dans(p.elements[0], "synthese")[0]
    assert [e["tag"] for e in p.dans(corps) if e["parents"][-1] is corps] == [
        "blockquote", "p", "h2", "ul", "ol", "h3", "p"]
    assert [len(p.dans(corps, tag=t)) for t in ("li", "strong")] == [4, 2]
    # Un lien interne mène à une page servie ; une page de source, à l'unité ; une page absente reste du texte.
    for texte, lien in {"the limits": "/extract-and-limits#titre", "Oversight": "/topics/oversight#titre",
                        "Article 27": "/art_27#art_27"}.items():
        assert [e["attrs"]["href"] for e in p.dans(corps, tag="a") if e["texte"] == texte] == [lien]
        suivre(lien)
    assert "an absent page (not in the reader)" in p.texte
    assert brut("/sources/article-27")[0].status == 404 and brut("/index")[0].status == 404
    # Chaque synthèse dit d'où elle vient, avec la version et les limites de A.
    for chemin in ("/roles/deployer", "/topics/oversight", "/topics/hostile", "/extract-and-limits"):
        p = page(chemin)
        for attendu_ in ("language model", "No human has reviewed", "legal text prevails"):
            assert attendu_ in p.id("origine")["texte"], (chemin, attendu_)
        assert p.id("avis")["texte"] == Page(pages_a["/"]).id("avis")["texte"]
        p.id("sommaire")
    # Le menu des synthèses est sur chaque page, celle des limites à part.
    p = page("/")
    menu = liens(p, p.id("syntheses"))
    assert menu == ["/roles/deployer#titre", "/topics/hostile#titre", "/topics/oversight#titre",
                    "/extract-and-limits#titre"], menu
    print("parcours B : citations, liens retour, ancres et pages conformes")

    # Recherche, passage, synthèse, autre disposition, puis retour au même résultat.
    p, vise = suivre(page("/?q=deployer").id("r2")["attrs"]["href"])
    lien = citee(p, "art_3.pt_4")[0][1]
    assert lien == "/roles/deployer?q=deployer&r=2#c-art_3.pt_4"
    p, vise = suivre(lien)
    assert vise["tag"] == "a" and vise["texte"] == "Article 3, point (4)"
    for e in p.elements:
        if e["tag"] == "a" and e["attrs"]["href"].startswith("/") and e["attrs"]["href"] != "/":
            assert "q=deployer" in e["attrs"]["href"], e["attrs"]["href"]
    p, vise = suivre(p.id("c-art_26.par_2-2")["attrs"]["href"])
    assert vise["attrs"]["id"] == "art_26.par_2"
    p, _ = suivre(citee(p, "art_26.par_2")[1][1])
    retours = {e["attrs"]["href"] for e in p.elements if "retour" in e["attrs"].get("class", "").split()}
    assert retours == {"/?q=deployer#r2"}, retours
    p, vise = suivre(retours.pop())
    assert vise["attrs"]["id"] == "r2" and classement(p) == attendu
    print("parcours B : recherche, rang et focus conservés d'une synthèse à l'autre")

    # Une page hostile : tout s'affiche en texte. Seuls les liens du lecteur sont cliquables.
    p = page("/topics/hostile")
    corps = p.dans(p.elements[0], "synthese")[0]
    assert {e["tag"] for e in p.dans(corps)} <= {"p", "ul", "li", "strong", "a", "span"}
    for e in p.elements:
        assert not [a for a in e["attrs"] if a.startswith("on")], e["attrs"]
    assert liens(p, corps) == ["/art_6#art_6.par_1", "/art_6#art_6.par_4"]
    for texte in ("<script>alert(1)</script>", "onerror=alert(1)", "<i onclick=x>bold</i>", "[click](javascript:alert(1))",
                  "![pixel](https://exemple.invalid/x.png)", "<b onclick=x>label</b>", "- nested item", "| a | b |", "```",
                  "escape (not in the reader)", "Article 9(1) (not in the reader)", "wrong file (not in the reader)",
                  "Article 6(99) (not in the reader)"):
        assert texte in corps["texte"], texte
    assert p.id("titre")["texte"] == 'Hostile <b onclick="x">"title"</b>'
    assert citee(page("/art_6"), "art_6.par_1") == [('Hostile <b onclick="x">"title"</b>', "/topics/hostile#c-art_6.par_1")]
    for chemin in ("/roles/../roles/deployer", "/roles/deployer.md", "/roles/", "/roles%2Fdeployer%00"):
        assert brut(chemin)[0].status == 404, chemin
    print("parcours B : Markdown et HTML hostiles affichés en texte")

    # Un lien symbolique, une page sans titre ou une base sans synthèse : refus au démarrage.
    (tmp / "dehors").mkdir()
    (tmp / "dehors/secret.md").write_text("# SECRET\n", encoding="utf-8")

    def refuser(nom, motif):
        refus = subprocess.run([sys.executable, "-I", "docs/ai-act-ux/lecteur/serve.py", "--port", "0", "--base",
                                str(tmp / nom)], env=env, capture_output=True, text=True, timeout=60)
        assert refus.returncode != 0 and motif in refus.stderr, (nom, refus.stderr)
        assert "SECRET" not in refus.stderr and "Traceback" not in refus.stderr, refus.stderr

    for nom, lien, cible in (("lien1", "roles/lien.md", "secret.md"), ("lien2", "topics", ""),
                             ("lien3", "extract-and-limits.md", "secret.md")):
        ecrire("roles/deployer", "# Deployer\n", tmp / nom)
        (tmp / nom / "wiki" / lien).symlink_to(tmp / "dehors" / cible)
        refuser(nom, "lien symbolique refusé")
    ecrire("roles/deployer", "Text without a heading.\n", tmp / "sans-titre")
    refuser("sans-titre", "titre")
    ecrire("index", "# Index\n", tmp / "sans-synthese")
    refuser("sans-synthese", "aucune synthèse")
    refuser("absente", "aucune synthèse")
    print("parcours B : liens symboliques, page sans titre et base vide refusés")

    # Un autre extrait, fictif : la notice en vient, un neuvième alinéa et un renvoi non résolu s'affichent.
    def alinea(n):
        return {"id": f"art_8.al_{n}", "type": "alinéa", "parent": "art_8", "texte": f"Fictitious text {n}.",
                "renvois": []}

    alineas = [alinea(n) for n in range(1, 10)]
    alineas[0]["renvois"] = [
        {"texte": "paragraph 7", "cible": "art_8.par_7", "statut": "non_resolu"},
        {"texte": "Article 40", "cible": "art_40", "statut": "hors_extrait"}]
    fictif = tmp / "extrait.json"
    fictif.write_text(json.dumps({
        "source": {"url": "https://exemple.invalid/acte/eng", "celex": "02031R0042-20330201",
                   "date_collecte": "2033-03-04", "langue": "en", "sha256": "0" * 64},
        "unites": [{"id": "art_8", "numero": "Article 8", "titre": "Fictitious heading", "renvois": [],
                    "passages": alineas}]}), encoding="utf-8")
    serveur.terminate()
    serveur.wait()
    serveur, hote = demarrer("--extrait", str(fictif))
    p = page("/art_8")
    avis = p.id("avis")["texte"]
    for attendu in ("1 February 2033", "Regulation (EU) 2031/42", "4 March 2033", "contains Article 8."):
        assert attendu in avis, (attendu, avis)
    assert "▼" not in avis and "Annex" not in avis, avis
    premier = p.id("art_8.al_1")
    assert [e["texte"] for e in p.dans(premier, "hors")] == ["Article 40 (outside the extract)"]
    assert [e["texte"] for e in p.dans(premier, "non-resolu")] == ["paragraph 7 (unresolved reference)"]
    assert p.id("art_8.al_8")["attrs"]["aria-label"] == "Article 8, eighth subparagraph"
    assert p.id("art_8.al_9")["attrs"]["aria-label"] == "Article 8, 9th subparagraph"
    assert acces("article 8, 9th subparagraph") == (["art_8.al_9"], [])
    assert "six units" not in page("/art_49", 404).texte
    print("autre extrait : notice, neuvième alinéa et renvoi non résolu conformes")

    # Un identifiant sert de nom de fichier dans l'index et d'ancre dans la page : hors norme, il est refusé.
    for mauvais in ("../../sorti", 'art_8.al_1" onfocus="x', "art_8/al_1"):
        piege = json.loads(fictif.read_text(encoding="utf-8"))
        piege["unites"][0]["passages"][0]["id"] = mauvais
        (tmp / "piege.json").write_text(json.dumps(piege), encoding="utf-8")
        refus = subprocess.run([sys.executable, "-I", "docs/ai-act-ux/lecteur/serve.py", "--port", "0",
                                "--extrait", str(tmp / "piege.json")], env=env, capture_output=True, text=True, timeout=60)
        assert refus.returncode != 0 and "identifiant hors norme" in refus.stderr, (mauvais, refus.stderr)
    assert not list(tmp.parent.glob("sorti.md")) and not list(tmp.glob("**/sorti.md"))
    print("identifiants hors norme : extrait refusé avant toute écriture")

finally:
    serveur.terminate()
    serveur.wait()
PY
