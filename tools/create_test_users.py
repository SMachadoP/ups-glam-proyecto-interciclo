"""Crea cuentas sintéticas sin enviar correos. Ejecutar SOLO en su proyecto de pruebas."""

import argparse, json, secrets, time
from pathlib import Path
import requests

p = argparse.ArgumentParser()
p.add_argument("--count", type=int, default=16)
p.add_argument("--api-url", default="http://localhost:8080")
p.add_argument("--out", default="tests/users.json")
a = p.parse_args()
out = Path(a.out)
if out.exists():
    raise SystemExit(
        "El archivo de cuentas ya existe; se conserva. Use otro --out para una nueva campaña."
    )
env = {}
for line in Path(".env").read_text().splitlines():
    if line.strip() and not line.lstrip().startswith("#") and "=" in line:
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip().strip('"').strip("'")
key = env["SUPABASE_SECRET_KEY"]
headers = {"apikey": key, "Content-Type": "application/json"}
if key.startswith("eyJ"):
    headers["Authorization"] = "Bearer " + key
config = dict(
    api_url=a.api_url,
    supabase_url=env["SUPABASE_URL"].rstrip("/"),
    publishable_key=env["SUPABASE_PUBLISHABLE_KEY"],
    users=[],
)
tag = secrets.token_hex(3)
for i in range(a.count):
    user = dict(
        email=f"upsglam-{tag}-{i+1:02}@example.invalid",
        password=secrets.token_urlsafe(24),
    )
    r = requests.post(
        config["supabase_url"] + "/auth/v1/admin/users",
        headers=headers,
        json=dict(
            **user,
            email_confirm=True,
            user_metadata={"display_name": f"Prueba UPS {i+1}"},
        ),
        timeout=30,
    )
    if r.status_code not in (200, 201):
        raise SystemExit(
            "No se pudo crear la cuenta "
            + str(i + 1)
            + " (HTTP "
            + str(r.status_code)
            + "). Revise la clave secreta; las cuentas anteriores se conservan."
        )
    config["users"].append(user)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(config, indent=2), encoding="utf-8")
    out.chmod(0o600)
    print("Cuenta sintética creada:", i + 1)
    time.sleep(0.2)
print("Configuración privada guardada en", out, "; no subir a GitHub.")
