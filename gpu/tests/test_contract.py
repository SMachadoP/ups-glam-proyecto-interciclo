from io import BytesIO
import uuid, time
import numpy as np
import pytest
from PIL import Image
from app.core import decode, Limits, png, InputError
from app.filters import validate, catalog
from app.api import create_app


def image_bytes():
    a = np.zeros((17, 19, 3), np.uint8)
    a[:, :, 0] = 200
    a[:, :, 1] = 50
    a[:, :, 2] = 10
    b = BytesIO()
    Image.fromarray(a).save(b, format="PNG")
    return b.getvalue()


class TestEngine:
    __test__ = False
    info = {"backend": "test_only"}

    def run(self, image, fid, params, threads):
        n = (image.shape[0] * image.shape[1] + threads - 1) // threads
        return image.copy(), dict(
            kernel_ms=1,
            h2d_ms=1,
            d2h_ms=1,
            launches=[
                dict(
                    block=[threads, 1, 1],
                    grid=[n, 1, 1],
                    total_threads=n * threads,
                    kernel_ms=1,
                )
            ],
        )

    def close(self):
        pass


@pytest.fixture
def client(tmp_path):
    app = create_app(
        dict(
            TESTING=True,
            RESULT_ROOT=str(tmp_path),
            INTERNAL_KEY="test-internal-key-1234567890",
        ),
        TestEngine,
    )
    app.extensions["worker"].ready.wait(5)
    yield app.test_client()
    app.extensions["worker"].close()


def headers():
    return {"X-Internal-Key": "test-internal-key-1234567890"}


def form():
    return dict(
        request_id=str(uuid.uuid4()),
        user_id=str(uuid.uuid4()),
        filter="media",
        parameters='{"mask":3}',
        image=(BytesIO(image_bytes()), "input.png"),
    )


def test_rgb_preserved():
    a = decode(image_bytes(), Limits())
    assert a.shape == (17, 19, 3)
    assert list(a[0, 0]) == [200, 50, 10]


def test_invalid_image():
    with pytest.raises(InputError):
        decode(b"not an image", Limits())


def test_dimensions_limit():
    with pytest.raises(InputError):
        decode(image_bytes(), Limits(max_pixels=10))


def test_numeric_before_visual():
    a = np.array([[[-20.0, 128.0, 300.0]]], np.float32)
    visual = np.array(Image.open(BytesIO(png(a, "laplaciano"))))
    assert visual.tolist() == [[[20, 128, 255]]]


def test_radial_zoom_blur_visual_does_not_shift_rgb():
    a = np.array([[[10.0, 128.0, 250.0]]], np.float32)
    visual = np.array(Image.open(BytesIO(png(a, "radial_zoom_blur"))))
    assert visual.tolist() == [[[10, 128, 250]]]


@pytest.mark.parametrize(
    "fid,params",
    [
        ("bad", {}),
        ("media", {"mask": 5}),
        ("radial_zoom_blur", {"strength": 0.6}),
        ("ups_ilustrado", {"edge_strength": 99}),
        ("nitidez", {"mask": 9}),
        ("media", {"mask": True}),
    ],
)
def test_bad_parameters(fid, params):
    with pytest.raises(ValueError):
        validate(fid, params)


def test_seven_filters():
    ids = {item["id"] for item in catalog()}
    assert ids == {
        "media",
        "nitidez",
        "laplaciano",
        "relieve",
        "radial_zoom_blur",
        "ups_ilustrado",
        "goku_overlay",
    }
    assert validate("radial_zoom_blur", {}) == {"strength": 0.2}
    assert validate("goku_overlay", {}) == {}
    with pytest.raises(ValueError):
        validate("gabor", {})


def test_goku_overlay_is_sized_and_anchored_on_the_right():
    from app.filters.goku_overlay import prepare_overlay

    image_width, image_height = 180, 120
    overlay, left, top = prepare_overlay((image_height, image_width, 3))
    overlay_height, overlay_width = overlay.shape[:2]
    assert overlay.shape[2] == 4
    assert overlay_width > 0 and overlay_height > 0
    assert left + overlay_width <= image_width
    assert top + overlay_height <= image_height
    assert left > 0 and top > 0
    assert overlay[:, :, 3].max() == 255


def test_auth_required(client):
    assert client.get("/filters").status_code == 401


def test_invalid_then_valid(client):
    f = form()
    f["image"] = (BytesIO(b"bad"), "bad.png")
    assert client.post("/process", data=f, headers=headers()).status_code == 400
    r = client.post("/process", data=form(), headers=headers())
    assert r.status_code == 200
    m = r.json["metrics"]
    assert m["width"] == 19 and m["height"] == 17 and m["unit"] == "ms"


def test_unique_results(client):
    a = client.post("/process", data=form(), headers=headers()).json
    b = client.post("/process", data=form(), headers=headers()).json
    assert a["request_id"] != b["request_id"]
    assert (
        client.get(
            "/files/" + a["request_id"] + "/result", headers=headers()
        ).status_code
        == 200
    )


def test_queue_capacity_and_recovery(tmp_path):
    import threading
    from app.worker import GPUWorker, BusyError

    gate = threading.Event()

    class SlowEngine(TestEngine):
        def run(self, *args):
            gate.wait(5)
            return super().run(*args)

    worker = GPUWorker(Limits(), capacity=2, factory=SlowEngine)
    worker.ready.wait(5)
    try:
        args = (image_bytes(), "media", {"mask": 3}, 256, False)
        dirs = [tmp_path / str(i) for i in range(3)]
        for d in dirs:
            d.mkdir()
        first = worker.submit(args, dirs[0], str(uuid.uuid4()), str(uuid.uuid4()))
        second = worker.submit(args, dirs[1], str(uuid.uuid4()), str(uuid.uuid4()))
        with pytest.raises(BusyError):
            worker.submit(args, dirs[2], str(uuid.uuid4()), str(uuid.uuid4()))
        gate.set()
        assert first.result(timeout=5)["status"] == "completed"
        assert second.result(timeout=5)["status"] == "completed"
        assert (
            worker.submit(args, dirs[2], str(uuid.uuid4()), str(uuid.uuid4())).result(
                timeout=5
            )["status"]
            == "completed"
        )
    finally:
        gate.set()
        worker.close()
