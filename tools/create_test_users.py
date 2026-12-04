"""Crea cuentas sintéticas sin enviar correos. Ejecutar SOLO en su proyecto de pruebas."""

import argparse, json, secrets, string, time
from pathlib import Path
import requests

p = argparse.ArgumentParser()
p.add_argument("--count", type=int, default=16)
p.add_argument("--api-url", default="http://localhost:8080")
p.add_argument("--out", default="tests/users.json")
p.add_argument("--resume", action="store_true")
a = p.parse_args()
out = Path(a.out)
if out.exists() and not a.resume:
    raise SystemExit(
        "El archivo de cuentas ya existe; se conserva. Use otro --out para una nueva campaña."
    )
env = {}
for line in Path(".env").read_text(encoding="utf-8-sig").splitlines():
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
if out.exists():
    config = json.loads(out.read_text(encoding="utf-8"))
    if (
        config.get("api_url") != a.api_url
        or config.get("supabase_url") != env["SUPABASE_URL"].rstrip("/")
        or config.get("publishable_key") != env["SUPABASE_PUBLISHABLE_KEY"]
    ):
        raise SystemExit("La configuración existente pertenece a otro entorno.")
    if not isinstance(config.get("users"), list) or len(config["users"]) > a.count:
        raise SystemExit("La lista existente no coincide con la cantidad solicitada.")
tag = secrets.token_hex(3)
alphabet = string.ascii_letters + string.digits + "!@#$%^&*()_+-=[]{};':\"|<>?,./`~"
for i in range(len(config["users"]), a.count):
    password = [
        secrets.choice(string.ascii_lowercase),
        secrets.choice(string.ascii_uppercase),
        secrets.choice(string.digits),
        secrets.choice("!@#$%^&*()_+-=[]{};':\"|<>?,./`~"),
    ]
    password.extend(secrets.choice(alphabet) for _ in range(28))
    secrets.SystemRandom().shuffle(password)
    user = dict(
        email=f"upsglam-{tag}-{i+1:02}@example.invalid",
        password="".join(password),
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
        response = r.json()
        code = response.get("error_code", response.get("code", "unknown"))
        message = response.get("msg", response.get("message", "Sin detalle del servidor."))
        raise SystemExit(
            "No se pudo crear la cuenta "
            + str(i + 1)
            + " (HTTP "
            + str(r.status_code)
            + ", "
            + str(code)
            + "): "
            + str(message)
            + " Las cuentas anteriores se conservan."
        )
    config["users"].append(user)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(config, indent=2), encoding="utf-8")
    out.chmod(0o600)
    print("Cuenta sintética creada:", i + 1)
    time.sleep(0.2)
print("Configuración privada guardada en", out, "; no subir a GitHub.")
