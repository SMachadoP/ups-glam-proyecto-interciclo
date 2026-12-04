"""Requiere el servicio real. No usa simulación ni resultados de CPU como backend."""

import os, uuid, io, hashlib
import numpy as np
import pytest, requests
from PIL import Image
from reference import expected

URL = os.getenv("GPU_TEST_URL", "")
pytestmark = pytest.mark.skipif(not URL, reason="Requiere GPU_TEST_URL y NVIDIA real.")


@pytest.mark.parametrize(
    "fid,params",
    [
        ("media", {"mask": 3}),
        ("media", {"mask": 9}),
        ("media", {"mask": 21}),
        ("nitidez", {}),
        ("laplaciano", {}),
        ("relieve", {}),
        ("radial_zoom_blur", {"strength": 0.2}),
        ("ups_ilustrado", {"edge_strength": 1.5}),
        ("goku_overlay", {}),
    ],
)
@pytest.mark.parametrize("shape", [(1, 1), (3, 3), (17, 19)])
@pytest.mark.parametrize("threads", [128, 256, 512])
def test_real_values_rgb(fid, params, shape, threads):
    import json

    a = np.arange(shape[0] * shape[1] * 3, dtype=np.uint32).reshape(*shape, 3)
    a = ((a * 17 + 13) % 256).astype(np.uint8)
    b = io.BytesIO()
    Image.fromarray(a).save(b, format="PNG")
    h = {"X-Internal-Key": os.environ["GPU_INTERNAL_KEY"]}
    rid = str(uuid.uuid4())
    uid = str(uuid.uuid4())
    r = requests.post(
        URL + "/process",
        headers=h,
        data=dict(
            request_id=rid,
            user_id=uid,
            filter=fid,
            parameters=json.dumps(params),
            threads=threads,
            validation="true",
        ),
        files={"image": ("rgb.png", b.getvalue())},
        timeout=180,
    )
    assert r.status_code == 200, r.text
    m = r.json()["metrics"]
    assert (
        m["backend"] == "pycuda_real" and m["request_id"] == rid and m["user_id"] == uid
    )
    raw = requests.get(URL + "/files/" + rid + "/raw", headers=h, timeout=30)
    raw.raise_for_status()
    actual = np.load(io.BytesIO(raw.content), allow_pickle=False)
    reference = expected(a.astype(np.float32), fid, params)
    assert actual.shape == reference.shape == (*shape, 3)
    np.testing.assert_allclose(actual, reference, atol=1e-3, rtol=0)
    assert m["total_threads"] == sum(
        np.prod(x["block"]) * np.prod(x["grid"]) for x in m["launches"]
    )
    print(
        json.dumps(
            dict(
                request_id=rid,
                filter=fid,
                shape=shape,
                threads=threads,
                error_max=float(np.abs(actual - reference).max()),
                error_mean=float(np.abs(actual - reference).mean()),
                metrics=m,
            )
        )
    )
