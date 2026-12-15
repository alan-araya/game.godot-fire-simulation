#!/usr/bin/env bash
# Texturiza uma peça no TextureCraft (ArtCraft) e copia as texturas para assets/models/<peça>/.
#
#   bash tools/modelos/texturizar.sh tora
#   bash tools/modelos/texturizar.sh escudo
#   bash tools/modelos/texturizar.sh tocha
#
# Antes: o GLB (blender -b --python tools/modelos/<peça>.py) e, no escudo, os decalques
# (python tools/modelos/escudo_decalques.py). O roteiro de camadas está em
# tools/modelos/<peça>_texturecraft.json: assa os mapas da malha, monta as camadas e exporta
# com o preset "Godot 4 (ORM)". O projeto .tcraft e a exportação bruta ficam em build/modelos/
# (fora do git); aqui só renomeamos para <peça>_albedo/_normal/_orm.png e montamos a prévia.
#
# A tocha é diferente: são duas texturizações (Suporte + Cabo em tocha_texturecraft.json, a
# ponta que queima em tocha_ponta_texturecraft.json) e o GLB final, com as texturas do
# suporte e do cabo embutidas, e a prévia saem do Blender (tools/modelos/tocha_montar.py).
set -euo pipefail

PECA="${1:?uso: texturizar.sh tora|escudo|tocha}"
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TC="/d/Program Files/artcraft/TextureCraft/texturecraft-cli.exe"
BLENDER="/d/Program Files/Blender_5_2/client/blender.exe"
OUT="$RAIZ/build/modelos"
DEST="$RAIZ/assets/models/$PECA"
mkdir -p "$OUT"

if [[ "$PECA" == "tocha" ]]; then
  # antes: blender -b --python tools/modelos/tocha.py (gera build/modelos/tocha_base.glb e a ponta)
  python "$RAIZ/tools/modelos/tocha_pano.py"
  for parte in tocha tocha_ponta; do
    rm -rf "$OUT/${parte}_tex"
    "$TC" batch "$RAIZ/tools/modelos/${parte}_texturecraft.json" > "$OUT/${parte}_batch.log" 2>&1
    grep -q '"failed": null' "$OUT/${parte}_batch.log" || { echo "falhou: veja $OUT/${parte}_batch.log"; exit 1; }
  done
  for m in albedo normal orm; do
    cp "$OUT/tocha_ponta_tex/mesh_tocha_ponta_${m}.png" "$DEST/tocha_ponta_${m}.png"
  done
  "$BLENDER" -b --python "$RAIZ/tools/modelos/tocha_montar.py" > "$OUT/tocha_montar.log" 2>&1
  grep -q "^PREVIA" "$OUT/tocha_montar.log" || { echo "falhou: veja $OUT/tocha_montar.log"; exit 1; }
  echo "ok: $DEST"
  ls -la "$DEST"
  exit 0
fi
rm -rf "$OUT/${PECA}_tex"

"$TC" batch "$RAIZ/tools/modelos/${PECA}_texturecraft.json" > "$OUT/${PECA}_batch.log" 2>&1
grep -q '"failed": null' "$OUT/${PECA}_batch.log" || { echo "falhou: veja $OUT/${PECA}_batch.log"; exit 1; }

for m in albedo normal orm; do
  cp "$OUT/${PECA}_tex/mesh_${PECA}_${m}.png" "$DEST/${PECA}_${m}.png"
done

# prévia: três vistas lado a lado (yaw/pitch do visor do TextureCraft)
case "$PECA" in
  tora)   VISTAS="30:22 210:22 120:60" ;;
  escudo) VISTAS="270:8 215:15 90:12" ;;
  *)      VISTAS="0:15 120:15 240:15" ;;
esac
i=0
for v in $VISTAS; do
  rm -f "$OUT/${PECA}_vista$i.png"
  # o render às vezes cai ao fechar (pilha da thread WGL do wgpu) depois de gravar o PNG
  "$TC" render "$OUT/$PECA.tcraft" "$OUT/${PECA}_vista$i.png" --size 640x900 \
    --yaw "${v%%:*}" --pitch "${v##*:}" > /dev/null 2>&1 || true
  [[ -s "$OUT/${PECA}_vista$i.png" ]] || { echo "render da vista $i falhou"; exit 1; }
  i=$((i + 1))
done
python - "$OUT" "$PECA" "$DEST/${PECA}_preview.png" <<'EOF'
import sys
from PIL import Image
out, peca, dest = sys.argv[1:4]
ims = [Image.open(f"{out}/{peca}_vista{i}.png").convert("RGB") for i in range(3)]
w, h = ims[0].size
folha = Image.new("RGB", (w * 3, h))
for i, im in enumerate(ims):
    folha.paste(im, (w * i, 0))
folha.save(dest)
EOF
echo "ok: $DEST"
ls -la "$DEST"
