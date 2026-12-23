#!/bin/bash
# Refaz docs/media/anyfire.webp, a animação do README: um trecho de cada cena, sem o HUD.
#   bash tools/cenas/filme.sh                 grava as cenas e monta
#   bash tools/cenas/filme.sh bola explosao   grava só essas e monta com as gravações que já existem
#   bash tools/cenas/filme.sh monta           só monta de novo (as gravações ficam em shots/filme)
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-/d/Godot Global/Godot_4.8_Engine/Godot_v4.8-stable_win64_console.exe}"
RAIZ="$(cygpath -m "$PWD" 2>/dev/null || pwd)"
mkdir -p shots/filme
# cena | início do trecho | duração | argumentos
TRECHOS=(
	"tocha|3.0|2.4|--auto --cam=0,1.75,1.75,0,1.72,0"
	"bola|1.25|2.0|--auto --cam=2.6,1.35,1.2,-2.2,1.15,-0.8"
	"explosao|1.35|1.9|--auto --cam=-5.2,2.2,11.5,1.6,2.9,-1"
	"lanca|2.6|2.6|--auto --cam=-1.7,1.6,3.7,-0.4,1.0,-2"
	"casa|12.5|2.4|--auto --cam=-5.4,1.9,9.4,-0.2,3.1,0"
	"dragao|1.0|3.0|--autofire=1 --cam=ref --q=inferno"
)
entradas=(); filtro=""; k=0
for linha in "${TRECHOS[@]}"; do
	IFS="|" read -r id ini dur extra <<< "$linha"
	if [ $# -eq 0 ] || [[ " $* " == *" $id "* ]]; then
		fim=$(python -c "print($ini+$dur+0.3)")
		"$GODOT" --path . ${TELA:+--screen $TELA} --resolution 1280x720 --write-movie "$RAIZ/shots/filme/$id.avi" --fixed-fps 60 -- --cena=$id --hud=0 --quit-after=$fim $extra > shots/filme/$id.log 2>&1
		grep "SCRIPT ERROR\|ERROR:" shots/filme/$id.log | grep -v "still in use" | head -3
		echo "$id"
	fi
	entradas+=(-ss "$ini" -t "$dur" -i "shots/filme/$id.avi")
	filtro+="[$k:v]fps=20,scale=720:-2:flags=lanczos,setsar=1[v$k];"
	k=$((k + 1))
done
for ((i = 0; i < k; i++)); do filtro+="[v$i]"; done
ffmpeg -y -loglevel error "${entradas[@]}" -filter_complex "${filtro}concat=n=$k:v=1:a=0[v]" -map "[v]" -c:v libwebp_anim -quality "${QUALIDADE:-58}" -compression_level 6 -loop 0 docs/media/anyfire.webp
ls -la docs/media/anyfire.webp
