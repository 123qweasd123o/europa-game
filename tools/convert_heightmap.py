"""Карта высот: 16-битный PNG -> data/seabed.png, где старший байт в красном канале, младший в зелёном.

Godot читает PNG по 8 бит на канал, и обычная 16-битная картинка дала бы ступеньки по полметра.
python3 tools/convert_heightmap.py <heightmap.png>   (нужны pillow и numpy)
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

src = np.asarray(Image.open(sys.argv[1])).astype(np.uint32)
rgb = np.zeros((*src.shape, 3), np.uint8)
rgb[..., 0] = src >> 8
rgb[..., 1] = src & 255
Image.fromarray(rgb).save(Path(__file__).parent.parent / "data" / "seabed.png")
