#!/bin/bash
# Refaz docs/media/anyfire-prefabs.jpg: fotografa cada item da galeria, a bola de fogo, a explosão
# e o barril, e monta a folha (folha_prefabs.py).
#   bash tools/cenas/folha_prefabs.sh            todas as fotos
#   bash tools/cenas/folha_prefabs.sh explosao   só essas (as outras ficam em shots/pref)
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/d/Godot Global/Godot_4.8_Engine/Godot_v4.8-stable_win64_console.exe}"
RAIZ="$(cygpath -m "$PWD" 2>/dev/null || pwd)"
SO="$*"
mkdir -p shots/pref
foto() { # nome, segundo, argumentos da cena
	n=$1; t=$2; shift 2
	[ -n "$SO" ] && [[ " $SO " != *" $n "* ]] && return
	"$GODOT" --path . ${TELA:+--screen $TELA} -- --hud=0 --shot="$RAIZ/shots/pref/$n.png" --shot-after=$t --quit-after-shot "$@" > shots/pref/$n.log 2>&1
	grep "SCRIPT ERROR\|ERROR:" shots/pref/$n.log | grep -v "still in use" | head -3
	echo "$n"
}
for n in Tocha Vela Braseiro Fogueira Tambor Arcano Fogareiro FogoRasteiro LancaChamas Foguete Fumaca; do
	foto $n 6 --cena=galeria --item=$n
done
foto bola 1.56 --cena=bola --auto --cam=2.6,1.35,1.2,-2.2,1.15,-0.8
foto explosao 1.6 --cena=explosao --auto --cam=-4,1.7,13,0.4,2.7,-1
foto Barril 2 --cena=explosao --cam=5.6,1.3,0.6,4.1,0.55,-2.3
python tools/cenas/folha_prefabs.py
