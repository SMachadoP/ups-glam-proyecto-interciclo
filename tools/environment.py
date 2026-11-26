"""No imprime variables de entorno ni claves."""

import psutil
import json, platform, subprocess, sys
from pathlib import Path

out = Path("results/environment")
out.mkdir(parents=True, exist_ok=True)
data = dict(
    platform=platform.platform(),
    python=sys.version,
    cpu=platform.processor(),
    physical_cores=psutil.cpu_count(logical=False),
    logical_cores=psutil.cpu_count(logical=True),
    ram_bytes=psutil.virtual_memory().total,
)
for name, cmd in dict(
    gpu=["nvidia-smi"],
    docker=["docker", "version"],
    compose=["docker", "compose", "version"],
    java=["java", "-version"],
    flutter=["flutter", "--version"],
    commit=["git", "rev-parse", "HEAD"],
    gpu_service=[
        "docker",
        "compose",
        "exec",
        "-T",
        "gpu",
        "python",
        "-c",
        "import requests,json; print(json.dumps(requests.get('http://localhost:5000/health').json()))",
    ],
).items():
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        data[name] = dict(code=r.returncode, output=r.stdout + r.stderr)
    except Exception as e:
        data[name] = dict(error=str(e))
(out / "environment.json").write_text(json.dumps(data, indent=2), encoding="utf-8")
print(out / "environment.json")
