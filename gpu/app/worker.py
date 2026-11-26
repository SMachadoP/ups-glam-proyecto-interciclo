from concurrent.futures import Future
import queue, threading, time, json, logging
from .engine import Engine
from .core import process


class BusyError(Exception):
    pass


class UnavailableError(Exception):
    pass


class GPUWorker:
    def __init__(self, limits, capacity=2, factory=Engine):
        self.limits = limits
        self.factory = factory
        self.jobs = queue.Queue()
        self.slots = threading.BoundedSemaphore(capacity)
        self.ready = threading.Event()
        self.error = None
        self.info = {}
        self.closed = False
        self.thread = threading.Thread(target=self.loop, daemon=True, name="cuda-owner")
        self.thread.start()

    def loop(self):
        backend = None
        try:
            backend = self.factory()
            self.info = backend.info
            logging.info(json.dumps(dict(event="gpu_init", **self.info)))
        except Exception as e:
            self.error = str(e)
        finally:
            self.ready.set()
        if backend is None:
            return
        try:
            while True:
                job = self.jobs.get()
                if job is None:
                    break
                future, submitted, args, folder, rid, uid = job
                try:
                    start = time.perf_counter()
                    files, metrics = process(
                        *args[:4], backend, self.limits, validation=args[4]
                    )
                    for name, content in files.items():
                        (
                            folder / ({"raw": "raw.npy"}.get(name, name + ".png"))
                        ).write_bytes(content)
                    metrics.update(
                        request_id=rid,
                        user_id=uid,
                        status="completed",
                        queue_ms=(start - submitted) * 1000,
                        server_processing_ms=(time.perf_counter() - start) * 1000,
                    )
                    (folder / "metrics.json").write_text(
                        json.dumps(metrics), encoding="utf-8"
                    )
                    logging.info(json.dumps(metrics))
                    future.set_result(metrics)
                except Exception as e:
                    logging.exception("request_id=%s user_id=%s", rid, uid)
                    future.set_exception(e)
                finally:
                    self.slots.release()
        finally:
            backend.close()

    def submit(self, args, folder, rid, uid):
        if not self.ready.is_set() or self.error or self.closed:
            raise UnavailableError(self.error or "GPU inicializando.")
        if not self.slots.acquire(False):
            raise BusyError("GPU ocupada: capacidad alcanzada.")
        f = Future()
        self.jobs.put((f, time.perf_counter(), args, folder, rid, uid))
        return f

    def close(self):
        if not self.closed:
            self.closed = True
            self.jobs.put(None)
            self.thread.join(timeout=5)
