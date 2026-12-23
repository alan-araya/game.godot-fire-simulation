#!/usr/bin/env bash
# Gera os props do AnyFire: bash tools/modelos/anyfire/gerar.sh [prop...] [--rapido|--so-previa]
cd "$(dirname "${BASH_SOURCE[0]}")" && mkdir -p build
B="${BLENDER:-/d/Program Files/Blender_5_2/client/blender.exe}"
LOG="build/$(echo "${1:-todos}" | tr -d '-').log"
"$B" -b --python-exit-code 1 --python gerar.py -- "$@" > "$LOG" 2>&1
R=$?
grep -E "Error|Traceback|line [0-9]+, in|MALHA|BAKE|CONFERIDO|PREVIA" "$LOG" | grep -v "HIP" | cut -c1-900
exit $R
