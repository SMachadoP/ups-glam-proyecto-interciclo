"""Genera entradas RGB deterministas; no transforma fotografías del usuario."""

from pathlib import Path
import hashlib, json
import numpy as np
from PIL import Image

root = Path(__file__).resolve().parents[1] / "tests/data"
root.mkdir(parents=True, exist_ok=True)
manifest = {}
for n in [19, 256, 1024]:
    y, x = np.mgrid[:n, :n]
    a = np.stack(
        [
            (x * 7 + y * 3) % 256,
            (x * 2 + y * 5 + 80) % 256,
            (x * 11 + y * 13 + 160) % 256,
        ],
        axis=2,
    ).astype(np.uint8)
    p = root / f"rgb_{n}.png"
    Image.fromarray(a).save(p)
    manifest[p.name] = dict(
        width=n, height=n, sha256=hashlib.sha256(p.read_bytes()).hexdigest()
    )
(root / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
print(root)
