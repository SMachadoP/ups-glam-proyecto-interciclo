import atexit, hmac, json, logging, os, shutil, threading, time, uuid
from pathlib import Path
from concurrent.futures import TimeoutError
from flask import Flask, jsonify, request, send_file
from werkzeug.exceptions import HTTPException
from .core import Limits, InputError
from .filters import catalog, validate
from .worker import GPUWorker, BusyError, UnavailableError
from .engine import Engine


def create_app(config=None, factory=Engine):
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    logging.getLogger().setLevel(logging.INFO)
    app = Flask(__name__)
    app.config.update(
        INTERNAL_KEY=os.getenv("GPU_INTERNAL_KEY", ""),
        RESULT_ROOT=os.getenv("RESULT_ROOT", "/tmp/upsglam"),
        MAX_CONTENT_LENGTH=21 * 1024 * 1024,
        MAX_IMAGE_BYTES=int(os.getenv("MAX_IMAGE_BYTES", str(20 * 1024 * 1024))),
        MAX_PIXELS=int(os.getenv("MAX_PIXELS", "16000000")),
        GPU_CAPACITY=int(os.getenv("GPU_CAPACITY", "2")),
        RESULT_TTL=int(os.getenv("RESULT_TTL", "3600")),
        MAX_RESULTS=24,
    )
    if config:
        app.config.update(config)
    if len(app.config["INTERNAL_KEY"]) < 24:
        raise RuntimeError("GPU_INTERNAL_KEY debe tener al menos 24 caracteres.")
    root = Path(app.config["RESULT_ROOT"])
    root.mkdir(parents=True, exist_ok=True)
    worker = GPUWorker(
        Limits(app.config["MAX_IMAGE_BYTES"], app.config["MAX_PIXELS"]),
        app.config["GPU_CAPACITY"],
        factory,
    )
    app.extensions["worker"] = worker
    atexit.register(worker.close)
    lock = threading.RLock()
    active = set()

    def clean():
        with lock:
            folders = sorted(
                (x for x in root.iterdir() if x.is_dir() and x.name not in active),
                key=lambda x: x.stat().st_mtime,
            )
            now = time.time()
            for i, p in enumerate(folders):
                if (
                    now - p.stat().st_mtime > app.config["RESULT_TTL"]
                    or i < len(folders) - app.config["MAX_RESULTS"]
                ):
                    shutil.rmtree(p, ignore_errors=True)

    @app.before_request
    def authenticate():
        if request.path == "/health":
            return
        if not hmac.compare_digest(
            request.headers.get("X-Internal-Key", ""), app.config["INTERNAL_KEY"]
        ):
            return jsonify(status="error", error="Acceso interno no autorizado."), 401
        clean()

    @app.errorhandler(Exception)
    def error(e):
        status = 400 if isinstance(e, (ValueError, InputError)) else 500
        if isinstance(e, BusyError):
            status = 429
        elif isinstance(e, UnavailableError):
            status = 503
        elif isinstance(e, MemoryError):
            status = 507
        elif isinstance(e, TimeoutError):
            status = 504
        elif isinstance(e, HTTPException):
            status = e.code
        return (
            jsonify(
                status="error", error=str(e), request_id=getattr(request, "rid", None)
            ),
            status,
        )

    @app.get("/health")
    def health():
        ready = worker.ready.is_set() and worker.error is None
        return jsonify(
            status="ready" if ready else "unavailable",
            **worker.info,
            error=worker.error
        ), (200 if ready else 503)

    @app.get("/filters")
    def filters():
        return jsonify(catalog())

    @app.post("/process")
    def submit():
        rid = str(uuid.UUID(request.form["request_id"]))
        uid = str(uuid.UUID(request.form["user_id"]))
        request.rid = rid
        fid = request.form.get("filter", "")
        params = validate(fid, json.loads(request.form.get("parameters", "{}")))
        threads = int(request.form.get("threads", 256))
        if threads not in (128, 256, 512):
            raise ValueError("Hilos permitidos: 128,256,512.")
        if "image" not in request.files:
            raise ValueError("Falta image.")
        data = request.files["image"].read(app.config["MAX_IMAGE_BYTES"] + 1)
        validation = request.form.get("validation", "false") == "true"
        folder = root / rid
        with lock:
            if folder.exists():
                return jsonify(error="ID ya utilizado."), 409
            folder.mkdir()
            active.add(rid)
        try:
            future = worker.submit(
                (data, fid, params, threads, validation), folder, rid, uid
            )
            metrics = future.result(timeout=165)
            return jsonify(metrics=metrics, request_id=rid, status="completed")
        except Exception:
            # El trabajador puede seguir activo al expirar HTTP; no borrar sus buffers/archivos.
            raise
        finally:
            with lock:
                active.discard(rid)

    @app.get("/files/<rid>/<kind>")
    def file(rid, kind):
        rid = str(uuid.UUID(rid))
        mapping = {"original": "original.png", "result": "result.png", "raw": "raw.npy"}
        if kind not in mapping:
            raise ValueError("Recurso desconocido.")
        with lock:
            p = root / rid / mapping[kind]
            if not p.is_file():
                return jsonify(error="Archivo expirado o inexistente."), 404
            from io import BytesIO

            return send_file(
                BytesIO(p.read_bytes()),
                mimetype="application/octet-stream" if kind == "raw" else "image/png",
            )

    return app
