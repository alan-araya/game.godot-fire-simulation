#!/usr/bin/env bash
# Modela, exporta e renderiza a prévia de um ou mais modelos: bash faz.sh cottage oak_tree ...
# Antes: python texturas.py
set -euo pipefail
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
B="/d/Program Files/Blender_5_2/client/blender.exe"
WD="$(cygpath -m "$D")"
for m in "$@"; do
  echo "== $m"
  "$B" -b --python-exit-code 1 --python "$WD/$m.py" > "$D/build/$m.log" 2>&1 || { tail -30 "$D/build/$m.log"; exit 1; }
  grep -E "^(GLB|  |PORTA|JANELA|AVISO|Traceback|.*Error)" "$D/build/$m.log" || true
done
rm -rf "$D/__pycache__"
