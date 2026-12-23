#!/usr/bin/env bash
# Prévia: bash ver.sh <pasta> <arquivo sem .glb> <saida.png> [opções de previa.py]
set -euo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$D/../../.." && pwd)"
B="/d/Program Files/Blender_5_2/client/blender.exe"
p="$1"; n="$2"; s="$3"; shift 3
"$B" -b --python-exit-code 1 --python "$(cygpath -m "$D/previa.py")" -- "$(cygpath -m "$R/assets/models/anyfire/$p/$n.glb")" "$(cygpath -m "$s")" "$@" > "$D/build/ver_$n.log" 2>&1 || { tail -20 "$D/build/ver_$n.log"; exit 1; }
grep PREVIA "$D/build/ver_$n.log"
