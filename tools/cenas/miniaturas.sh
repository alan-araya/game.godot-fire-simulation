#!/bin/bash
# Refaz as miniaturas do menu (assets/ui/menu/<id>.jpg), uma cena por vez.
#   bash tools/cenas/miniaturas.sh [id ...]
#   TELA=1 bash tools/cenas/miniaturas.sh   (abre no monitor 1)
# T: segundo da foto e argumentos da cena. C: corte (centro x, centro y e largura, em fração da
# foto); sem corte, a largura inteira.
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/d/Godot Global/Godot_4.8_Engine/Godot_v4.8-stable_win64_console.exe}"
declare -A T=(
	[galeria]="4 --cam=5.9,1.55,2.3,13.5,0.95,-0.3"
	[tocha]="4.3 --auto --cam=0,1.75,1.75,0,1.72,0"
	[fogueira]="5 --auto --cam=1.15,0.75,1.75,0,0.55,0"
	[bola]="1.56 --auto --cam=2.6,1.35,1.2,-2.2,1.15,-0.8"
	[explosao]="1.9 --auto --cam=-5.2,2.2,11.5,1.6,2.9,-1"
	[objetos]="9 --auto --cam=-3.9,1.5,6.2,-1.3,2.3,-1.2"
	[casa]="13 --auto --cam=-5.4,1.9,9.4,-0.2,3.1,0"
	[lanca]="4.2 --auto --cam=-1.7,1.6,3.7,-0.4,1.0,-2"
	[cem]="8 --auto"
	[dragao]="8 --autofire=1 --cam=ref --q=inferno"
	[corredor]="6 --cam=corredor --luz=2.4"
)
declare -A C=(
	[galeria]="0.36 0.52 0.7"
	[tocha]="0.52 0.5 0.8"
	[fogueira]="0.5 0.5 0.7"
	[bola]="0.52 0.47 0.86"
	[explosao]="0.54 0.42 0.78"
	[objetos]="0.5 0.44 0.94"
	[casa]="0.5 0.46 0.8"
	[lanca]="0.45 0.5 0.86"
	[dragao]="0.5 0.52 1"
	[corredor]="0.47 0.42 0.62"
)
ORDEM="${*:-galeria tocha fogueira bola explosao objetos casa lanca cem dragao corredor}"
mkdir -p assets/ui/menu shots/menu
RAIZ="$(cygpath -m "$PWD" 2>/dev/null || pwd)"
for id in $ORDEM; do
	set -- ${T[$id]}
	t=$1; shift
	"$GODOT" --path . ${TELA:+--screen $TELA} -- --cena=$id --hud=0 --shot="$RAIZ/shots/menu/$id.png" --shot-after=$t --quit-after-shot "$@" > shots/menu/$id.log 2>&1
	grep "SCRIPT ERROR\|ERROR:" shots/menu/$id.log | grep -v "still in use" | head -3
	python - "$id" ${C[$id]:-0.5 0.5 1} <<'PY'
import sys
from PIL import Image
i, x, y, z = sys.argv[1], *map(float, sys.argv[2:])
im = Image.open(f"shots/menu/{i}.png").convert("RGB")
w, h = im.size
cw = w * z
ch = min(cw / (540 / 245), h)
l = min(max(w * x - cw / 2, 0), w - cw)
t = min(max(h * y - ch / 2, 0), h - ch)
im.crop((round(l), round(t), round(l + cw), round(t + ch))).resize((540, 245), Image.LANCZOS).save(f"assets/ui/menu/{i}.jpg", quality=88)
PY
	echo "$id"
done
