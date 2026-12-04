"""Prueba REAL con dos cuentas de prueba existentes. No crea usuarios ni usa service_role."""

import argparse, hashlib, io, json, sys, time
from pathlib import Path
import requests, numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "gpu"), str(ROOT / "gpu/tests")]
from reference import expected

p = argparse.ArgumentParser()
p.add_argument("--config", default="tests/users.json")
p.add_argument("--out", default="results/functional")
a = p.parse_args()
config = json.loads(Path(a.config).read_text())
out = Path(a.out)
out.mkdir(parents=True, exist_ok=True)
api = config["api_url"].rstrip("/")
sb = config["supabase_url"].rstrip("/")
key = config["publishable_key"]
records = []


def record(name, **values):
    records.append(dict(test=name, **values))
    (out / "functional.json").write_text(
        json.dumps(records, indent=2), encoding="utf-8"
    )


def login(user):
    r = requests.post(
        sb + "/auth/v1/token?grant_type=password",
        headers={"apikey": key},
        json=user,
        timeout=30,
    )
    r.raise_for_status()
    b = r.json()
    return dict(uid=b["user"]["id"], token=b["access_token"])


def call(user, method, path, **kwargs):
    r = requests.request(
        method,
        api + path,
        headers={"Authorization": "Bearer " + user["token"]},
        timeout=60,
        **kwargs
    )
    return r


def run(user, image, fid, params):
    start = time.perf_counter()
    r = call(
        user,
        "POST",
        "/api/process",
        data=dict(filter=fid, parameters=json.dumps(params), threads="256"),
        files={"image": ("rgb.png", image, "image/png")},
    )
    assert r.status_code == 202, r.text
    rid = r.json()["request_id"]
    for _ in range(420):
        r = call(user, "GET", "/api/jobs/" + rid)
        r.raise_for_status()
        j = r.json()
        assert j["user_id"] == user["uid"] and j["request_id"] == rid
        if j["status"] in ["completed", "failed", "rejected"]:
            break
        time.sleep(0.7)
    else:
        raise AssertionError("Tarea incompleta " + rid)
    assert j["status"] == "completed", j
    r = requests.get(j["result_url"], timeout=60)
    r.raise_for_status()
    actual = np.array(Image.open(io.BytesIO(r.content)))
    assert actual.ndim == 3 and actual.shape[2] == 3
    assert hashlib.sha256(r.content).hexdigest() == j["sha256_result"]
    m = j["metrics"]
    assert m["user_id"] == user["uid"] and m["details"]["backend"] == "pycuda_real"
    assert m["total_threads"] == sum(
        np.prod(x["block"]) * np.prod(x["grid"]) for x in m["details"]["launches"]
    )
    return j, actual, (time.perf_counter() - start) * 1000


try:
    users = [login(u) for u in config["users"][:2]]
    assert len(users) == 2 and users[0]["uid"] != users[1]["uid"]
    assert requests.get(api + "/api/history", timeout=10).status_code == 401
    record("auth_and_two_sessions", status="passed")
    img = (ROOT / "tests/data/rgb_19.png").read_bytes()
    original = np.array(Image.open(io.BytesIO(img))).astype(np.float32)
    jobs = []
    filters = [
        ("media", {"mask": 9}),
        ("nitidez", {}),
        ("laplaciano", {}),
        ("relieve", {}),
        ("radial_zoom_blur", {"strength": 0.2}),
        ("ups_ilustrado", {"edge_strength": 1.5}),
    ]
    for fid, params in filters:
        j, actual, ms = run(users[0], img, fid, params)
        raw = expected(original, fid, params)
        v = (
            np.abs(raw)
            if fid == "laplaciano"
            else raw + 128 if fid == "relieve" else raw
        )
        visual = np.floor(np.clip(v, 0, 255) + 0.5).astype(np.uint8)
        assert np.abs(actual.astype(int) - visual.astype(int)).max() <= 1
        record(
            "filter_" + fid,
            status="passed",
            request_id=j["request_id"],
            client_ms=ms,
            max_visual_error=int(np.abs(actual.astype(int) - visual.astype(int)).max()),
        )
        jobs.append(j)
    # Dos usuarios con imágenes distintas y solicitudes simultáneas.
    from concurrent.futures import ThreadPoolExecutor

    alt = io.BytesIO()
    Image.fromarray(255 - original.astype(np.uint8)).save(alt, format="PNG")
    with ThreadPoolExecutor(2) as pool:
        f1 = pool.submit(run, users[0], img, "media", {"mask": 9})
        f2 = pool.submit(run, users[1], alt.getvalue(), "media", {"mask": 9})
        j1, _, _ = f1.result()
        j2, _, _ = f2.result()
    assert (
        j1["request_id"] != j2["request_id"]
        and j1["sha256_result"] != j2["sha256_result"]
    )
    assert call(users[1], "GET", "/api/jobs/" + j1["request_id"]).status_code == 404
    record(
        "isolation_and_ownership",
        status="passed",
        requests=[j1["request_id"], j2["request_id"]],
    )
    # RLS también protege historial consultado directamente en Supabase.
    r = requests.get(
        sb + "/rest/v1/processing_jobs?id=eq." + j1["request_id"],
        headers={"apikey": key, "Authorization": "Bearer " + users[1]["token"]},
        timeout=30,
    )
    assert r.status_code == 200 and r.json() == []
    record("database_rls", status="passed")
    # Errores diferenciados y recuperación, antes del lanzamiento no se inventan métricas.
    for label, payload, parameters in [
        ("invalid_file", b"not image", {"mask": 9}),
    ]:
        r = call(
            users[0],
            "POST",
            "/api/process",
            data=dict(filter="media", parameters=json.dumps(parameters)),
            files={"image": ("input.png", payload)},
        )
        assert r.status_code == 202, r.text
        rid = r.json()["request_id"]
        for _ in range(90):
            bad = call(users[0], "GET", "/api/jobs/" + rid).json()
            if bad["status"] in ["failed", "rejected"]:
                break
            time.sleep(0.5)
        assert bad["status"] == "failed" and bad["metrics"] is None
        record(label, status="passed", request_id=rid)
    invalid_parameters = call(
        users[0],
        "POST",
        "/api/process",
        data=dict(filter="media", parameters=json.dumps({"mask": 5}), threads="256"),
        files={"image": ("rgb.png", img, "image/png")},
    )
    assert invalid_parameters.status_code == 400
    invalid_threads = call(
        users[0],
        "POST",
        "/api/process",
        data=dict(filter="media", parameters=json.dumps({"mask": 9}), threads="512"),
        files={"image": ("rgb.png", img, "image/png")},
    )
    assert invalid_threads.status_code == 400
    record("invalid_fixed_options", status="passed", http_statuses=[400, 400])
    unknown = call(
        users[0],
        "POST",
        "/api/process",
        data=dict(filter="unknown", parameters="{}"),
        files={"image": ("rgb.png", img)},
    )
    assert unknown.status_code == 400
    oversize = call(
        users[0],
        "POST",
        "/api/process",
        data=dict(
            filter="media",
            parameters=json.dumps({"mask": 9}),
            threads="256",
        ),
        files={"image": ("large.png", b"x" * (20 * 1024 * 1024 + 1))},
    )
    assert oversize.status_code == 202, oversize.text
    oversize_id = oversize.json()["request_id"]
    for _ in range(90):
        oversized_job = call(users[0], "GET", "/api/jobs/" + oversize_id)
        oversized_job.raise_for_status()
        oversized_job = oversized_job.json()
        if oversized_job["status"] in ["failed", "rejected"]:
            break
        time.sleep(0.5)
    assert oversized_job["status"] == "failed" and oversized_job["metrics"] is None
    assert "tamaño máximo" in oversized_job["error"].lower()
    record("oversized_file", status="passed", request_id=oversize_id)
    run(users[0], img, "media", {"mask": 9})
    record("invalid_limits_and_recovery", status="passed")
    r = call(
        users[0],
        "POST",
        "/api/posts",
        json=dict(job_id=jobs[-1]["request_id"], caption="Prueba funcional UPSGlam"),
    )
    assert r.status_code == 200, r.text
    post = r.json()["id"]
    r = call(users[1], "PATCH", "/api/posts/" + post, json=dict(caption="No permitido"))
    assert r.status_code == 404
    assert call(users[1], "PUT", "/api/posts/" + post + "/like").status_code == 200
    r = call(
        users[1],
        "POST",
        "/api/posts/" + post + "/comments",
        json={"body": "Resultado RGB verificado"},
    )
    assert r.status_code == 200
    feed = call(users[0], "GET", "/api/posts").json()
    item = next(x for x in feed if x["id"] == post)
    assert item["likes_count"] == 1 and item["comments_count"] == 1
    call(
        users[0], "PATCH", "/api/posts/" + post, json={"caption": "Prueba editada"}
    ).raise_for_status()
    call(users[0], "DELETE", "/api/posts/" + post).raise_for_status()
    record("social_and_permissions", status="passed")
    # Referencia del escenario principal: imagen 1024 RGB, media9.
    image = (ROOT / "tests/data/rgb_1024.png").read_bytes()
    j, actual, ms = run(users[0], image, "media", {"mask": 9})
    source = np.array(Image.open(io.BytesIO(image))).astype(np.float32)
    # Verifica píxeles de borde e interiores con sumas float32 en orden del kernel original.
    for y, x in [(0, 0), (1, 1023), (511, 513), (1023, 1023)]:
        for c in range(3):
            acc = np.float32(0)
            for dy in range(-4, 5):
                for dx in range(-4, 5):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < 1024 and 0 <= xx < 1024:
                        acc = np.float32(acc + source[yy, xx, c] * np.float32(1 / 81))
            assert (
                abs(int(actual[y, x, c]) - int(np.floor(np.clip(acc, 0, 255) + 0.5)))
                <= 1
            )
    reference = dict(
        sha256=j["sha256_result"],
        filter="media",
        parameters={"mask": 9},
        width=1024,
        height=1024,
        request_id=j["request_id"],
    )
    (ROOT / "tests/load/reference.json").write_text(json.dumps(reference, indent=2))
    record("load_reference", status="passed", **reference)
    print(
        "Pruebas funcionales completas. Realtime debe comprobarse además entre dos APK; ver docs/PRUEBAS.md."
    )
except Exception as e:
    record("failure", status="failed", error=str(e))
    raise
