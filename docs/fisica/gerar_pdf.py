"""Gera docs/FISICA.pdf e docs/PHYSICS.pdf a partir de docs/FISICA.md e docs/PHYSICS.md.

O Markdown vira HTML (python-markdown), as fórmulas são desenhadas pelo KaTeX e o
Chrome sem janela imprime o PDF.

    python docs/fisica/gerar_pdf.py
"""
import html
import os
import posixpath
import re
import subprocess
import sys
import tempfile

import markdown

DOCS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# (Markdown, PDF, idioma da página, título)
DOCUMENTOS = [
    ("FISICA.md", "FISICA.pdf", "pt-BR", "A Física por trás do AnyFire"),
    ("PHYSICS.md", "PHYSICS.pdf", "en", "The Physics Behind AnyFire"),
]

CHROMES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    "google-chrome",
    "chromium",
]

# No PDF, link para outro arquivo do projeto aponta para o repositório (relativo, ele viraria o
# caminho desta máquina).
REPOSITORIO = "https://github.com/alan-araya/game.godot-fire-simulation/blob/master/"

KATEX = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist"

CSS = """
@page { size: A4; margin: 16mm 15mm 16mm 15mm; }
:root { --ink: #2b2118; --muted: #7a6a5c; --fire: #c2410c; --line: #eadfd3; --soft: #fff7ed; }
html { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { font-family: "Segoe UI", "Inter", Arial, sans-serif; color: var(--ink); font-size: 10.6pt;
       line-height: 1.55; margin: 0; }
h1 { font-size: 30pt; line-height: 1.1; margin: 0 0 6pt; letter-spacing: -0.5pt; }
h1 + p { font-size: 13pt; color: var(--fire); margin-top: 0; }
h2 { font-size: 17pt; color: var(--fire); margin: 20pt 0 6pt; padding-bottom: 4pt;
     border-bottom: 2px solid var(--line); break-after: avoid; }
h3 { font-size: 12.5pt; margin: 14pt 0 4pt; break-after: avoid; }
p, li { orphans: 3; widows: 3; }
hr { display: none; }
img { max-width: 100%; max-height: 100mm; width: auto; display: block; margin: 8pt auto; break-inside: avoid; }
img[src$=".svg"] { max-height: 170mm; width: 100%; }
p:has(> img) { break-inside: avoid; text-align: center; }
table { border-collapse: collapse; width: 100%; margin: 8pt 0 10pt; font-size: 9.8pt; break-inside: avoid; }
th, td { border-bottom: 1px solid var(--line); padding: 4pt 6pt; text-align: left; vertical-align: top; }
th { background: var(--soft); }
code { font-family: Consolas, "Cascadia Mono", monospace; font-size: 9.2pt; background: #f6f1eb;
       padding: 0 3pt; border-radius: 3pt; }
pre { background: #1f1712; color: #fde6c8; padding: 10pt 12pt; border-radius: 6pt; font-size: 8.6pt;
      line-height: 1.45; break-inside: avoid; white-space: pre-wrap; }
pre code { background: none; color: inherit; padding: 0; font-size: inherit; }
em { color: var(--muted); }
blockquote { margin: 8pt 0; padding: 6pt 12pt; background: var(--soft); border-left: 3px solid var(--fire); border-radius: 4pt; }
blockquote p { margin: 2pt 0; }
a { color: var(--fire); text-decoration: none; }
.math-display { margin: 8pt 0; overflow: hidden; break-inside: avoid; }
.katex { font-size: 1.08em; }
"""

SCRIPT = """
<script>
document.querySelectorAll('[data-tex]').forEach(function (el) {
  katex.render(el.getAttribute('data-tex'), el, {
    displayMode: el.classList.contains('math-display'), throwOnError: false, strict: false });
});
document.body.setAttribute('data-ready', '1');
</script>
"""


def convert(md_text):
    maths = []

    def keep(tex, display):
        maths.append((tex.strip(), display))
        return f"MATHX{len(maths) - 1}X"

    md_text = re.sub(r"\$\$(.+?)\$\$", lambda m: "\n\n" + keep(m.group(1), True) + "\n\n", md_text, flags=re.S)
    md_text = re.sub(r"(?<!\\)\$(?!\s)([^$\n]+?)(?<!\s)\$", lambda m: keep(m.group(1), False), md_text)

    body = markdown.markdown(md_text, extensions=["tables", "fenced_code", "sane_lists"])

    def put(m):
        tex, display = maths[int(m.group(1))]
        cls = "math-display" if display else "math-inline"
        tag = "div" if display else "span"
        return f'<{tag} class="{cls}" data-tex="{html.escape(tex, quote=True)}"></{tag}>'

    body = re.sub(r"<p>MATHX(\d+)X</p>", put, body)
    body = re.sub(r"MATHX(\d+)X", put, body)
    return re.sub(r'<a href="(?!https?:|#)([^"]+)"', no_repositorio, body)


def no_repositorio(m):
    return f'<a href="{REPOSITORIO}{posixpath.normpath(posixpath.join("docs", m.group(1)))}"'


def gerar(src, out, lang, title):
    with open(os.path.join(DOCS, src), encoding="utf-8") as f:
        body = convert(f.read())
    out = os.path.join(DOCS, out)
    base = "file:///" + DOCS.replace("\\", "/") + "/"
    page = f"""<!doctype html><html lang="{lang}"><head><meta charset="utf-8">
<title>{title}</title>
<base href="{base}">
<link rel="stylesheet" href="{KATEX}/katex.min.css">
<script src="{KATEX}/katex.min.js"></script>
<style>{CSS}</style></head><body>{body}{SCRIPT}</body></html>"""

    pasta = tempfile.mkdtemp(prefix="fisica_pdf_")
    tmp = os.path.join(pasta, "doc.html")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(page)

    chrome = next((c for c in CHROMES if os.path.exists(c)), None) or CHROMES[-1]
    cmd = [chrome, "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
           "--allow-file-access-from-files", "--virtual-time-budget=20000",
           f"--user-data-dir={os.path.join(pasta, 'perfil')}",  # não mexe no Chrome aberto
           f"--print-to-pdf={out}", "file:///" + tmp.replace("\\", "/")]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(out, os.path.getsize(out), "bytes")


def main():
    for doc in DOCUMENTOS:
        gerar(*doc)


if __name__ == "__main__":
    sys.exit(main())
