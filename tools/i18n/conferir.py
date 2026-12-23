"""Confere as traduções: todo texto que aparece na tela tem de existir em translations/*.po.

    python tools/i18n/conferir.py          acusa o que falta e o que sobra (sai com 1 se faltar)
    python tools/i18n/conferir.py --lista  imprime os textos encontrados, um por linha

O texto em inglês, como está no código ou na cena, é a chave da tradução. Este script junta os
textos dos lugares onde a interface é montada; texto novo num lugar novo entra em FONTES.
"""
import glob
import os
import re
import sys

RAIZ = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
STR = r'"((?:[^"\\]|\\.)*)"'

# (arquivos, expressão regular): cada grupo capturado é um texto
FONTES = [
    ("scripts/**/*.gd", r'\btr\(' + STR),
    ("scripts/**/*.gd", r'Estilo\.label\(' + STR),
    ("scripts/**/*.gd", r'Estilo\.label\("[^\n]*? else ' + STR),
    ("scripts/ui/scene_catalog.gd", r'"(?:title|text)": ' + STR),
    # atalhos: [["Tecla", "o que faz"], ...]
    ("scripts/demos/*.gd", r'\[' + STR + r', ' + STR + r'\]'),
    ("scripts/ui/menu.gd", r'\[' + STR + r', ' + STR + r'\]'),
    ("scripts/ui/hud.gd", r'\[' + STR + r', ' + STR + r'\]'),
    ("scripts/demos/fire_demo.gd", r'const QUALITY[^\n]*?= \[(.*?)\]'),
    ("scripts/core/fire_config.gd", r'const ORDER[^\n]*?= \[(.*?)\]'),
    ("scripts/ui/hud.gd", r'for k: String in \[(.*?)\]'),
    ("scripts/burn/burnable_part.gd", r'const STATE_NAMES[^\n]*?= \[(.*?)\]'),
    ("scripts/**/*.gd", r'add_section\(' + STR),
    ("scripts/**/*.gd", r'"label": ' + STR),
    ("scripts/sim/*.gd", r'\["\w+", ' + STR + r', [\d.]+, [\d.]+\]'),
    ("assets/burnables/*.tres", r'^(?:hud_name|done_message) = ' + STR),
    ("scenes/burnables/*.tscn", r'^label = ' + STR),
    ("scenes/anyfire/*.tscn", r'^(?:title|text) = ' + STR),
    ("scripts/demos/*.gd", r'var space_hint := ' + STR),
    ("scenes/anyfire/*.tscn", r'^space_hint = ' + STR),
    ("scenes/anyfire/*.tscn", r'^metadata/(?:titulo|texto) = ' + STR),
    ("scenes/menu.tscn", r'^text = ' + STR),
]
## não se traduzem: nome do projeto, teclas que são símbolo ou nome igual nas três línguas
FORA = {"", "ANYFIRE", "Esc", "Tab", "Enter", "F11", "WASD", "Q E", "Shift", "Scroll", "·", "%d fps", "2D", "3D"}


def textos():
    achados = {}
    for padrao, regra in FONTES:
        for arq in sorted(glob.glob(os.path.join(RAIZ, padrao), recursive=True)):
            with open(arq, encoding="utf-8") as f:
                corpo = f.read()
            for m in re.finditer(regra, corpo, re.M | re.S):
                for g in m.groups():
                    itens = re.findall(STR, g) if '"' in g and re.match(r'\s*"', g) else [g]
                    for t in itens:
                        t = t.replace('\\"', '"').replace("\\n", "\n")
                        # tecla solta, número ou símbolo: nada a traduzir
                        if t in FORA or re.fullmatch(r"[A-Z0-9]|[\d\s%.,·×←→↑↓+−/°C-]*", t):
                            continue
                        achados.setdefault(t, os.path.relpath(arq, RAIZ).replace("\\", "/"))
    return achados


def le_po(arq):
    """msgid → msgstr (o suficiente para os nossos arquivos: sem plural nem contexto)"""
    with open(arq, encoding="utf-8") as f:
        corpo = f.read()
    pares = {}
    for bloco in re.split(r"\n\s*\n", corpo):
        campos = {}
        for nome, valor in re.findall(r'^(msgid|msgstr)((?:\s*"(?:[^"\\]|\\.)*"\s*?)+)$', bloco, re.M):
            campos[nome] = "".join(re.findall(STR, valor)).replace("\\n", "\n").replace('\\"', '"')
        if campos.get("msgid"):
            pares[campos["msgid"]] = campos.get("msgstr", "")
    return pares


def formatos(t):
    return sorted(re.findall(r"%(?:\.\d+)?[dsf%]", t))


if __name__ == "__main__":
    achados = textos()
    if "--lista" in sys.argv:
        for t, arq in achados.items():
            print("%s\t%s" % (arq, t.replace("\n", "\\n")))
        sys.exit()
    falhou = False
    for arq in sorted(glob.glob(os.path.join(RAIZ, "translations", "*.po"))):
        po = le_po(arq)
        nome = os.path.basename(arq)
        falta = [t for t in achados if not po.get(t)]
        sobra = [t for t in po if t not in achados]
        troca = [t for t, v in po.items() if v and formatos(t) != formatos(v)]
        print("%s: %d textos, faltam %d, sobram %d" % (nome, len(po), len(falta), len(sobra)))
        for t in falta:
            print("  FALTA  (%s) %s" % (achados[t], t.replace("\n", "\\n")))
        for t in sobra:
            print("  sobra  %s" % t.replace("\n", "\\n"))
        for t in troca:
            print("  FORMATO diferente: %s → %s" % (t, po[t]))
        falhou = falhou or bool(falta) or bool(troca)
    sys.exit(1 if falhou else 0)
