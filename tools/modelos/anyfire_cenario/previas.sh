#!/usr/bin/env bash
# Refaz todas as prévias de previews/ (Cycles na CPU, ~15 s cada).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
P=previews; mkdir -p $P
bash ver.sh cottage cottage $P/cottage.png az=33 el=4 alvo_z=2.2 dist=11.5 chao=meadow
bash ver.sh oak_tree oak_tree $P/oak_tree.png az=-20 el=2 chao=meadow
bash ver.sh dead_tree dead_tree $P/dead_tree.png az=20 el=2 chao=dirt
bash ver.sh crates crates $P/crates.png az=30 el=14 dist=2.5 chao=dirt
bash ver.sh crates crate_small $P/crate_small.png az=30 el=14 dist=1.7 chao=dirt
bash ver.sh woodpile woodpile $P/woodpile.png az=24 el=10 dist=2.9 chao=dirt
bash ver.sh haystack haystack $P/haystack.png az=30 el=5 chao=meadow
bash ver.sh cart cart $P/cart.png az=35 el=14 dist=4 chao=dirt
bash ver.sh fence fence $P/fence.png az=20 el=8 dist=3.4 chao=meadow
bash ver.sh target_dummy target_dummy $P/target_dummy.png az=25 el=4 chao=dirt
bash ver.sh ruin_pillar ruin_pillar $P/ruin_pillar.png az=25 el=8 chao=meadow
bash ver.sh rocks rocks $P/rocks.png az=20 el=14 dist=6 alvo_x=0.05 alvo_y=0.4 chao=meadow
bash ver.sh grass grass_tuft $P/grass_tuft.png az=20 el=14 dist=1.3 chao=meadow
for g in meadow dirt concrete; do bash ver.sh rocks rocks $P/ground_$g.png so_chao=1 chao=$g az=0 el=32 dist=11 alvo_z=0 lente=35; done
python - <<'P'
import glob
from PIL import Image
for f in glob.glob("previews/*.png"):
    im = Image.open(f)
    if im.mode != "P":
        im.convert("RGB").quantize(160, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).save(f, optimize=True)
P
