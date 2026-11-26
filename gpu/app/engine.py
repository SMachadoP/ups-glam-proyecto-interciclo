"""El contexto CUDA pertenece exclusivamente al hilo GPUWorker."""

from pathlib import Path
from time import perf_counter
import numpy as np
from .legacy.filtros_gpu import crear_modulo, crear_filtro
from .filters import FILTERS


class Engine:
    def __init__(self):
        import pycuda, pycuda.driver as cuda
        from pycuda.compiler import SourceModule

        self.cuda, self.context = cuda, None
        t = perf_counter()
        cuda.init()
        if not cuda.Device.count():
            raise RuntimeError("No hay GPU NVIDIA visible. Use --gpus all.")
        dev = cuda.Device(0)
        self.context = dev.make_context()
        try:
            init = (perf_counter() - t) * 1000
            t = perf_counter()
            self.old = crear_modulo()
            self.new = SourceModule(
                Path(__file__).with_name("kernels.cu").read_text()
                + "".join(getattr(f, "CUDA_SOURCE", "") for f in FILTERS.values()),
                options=["-std=c++17", "--fmad=false", "-O3"],
            )
            self.info = dict(
                backend="pycuda_real",
                gpu=dev.name(),
                vram_bytes=dev.total_memory(),
                pycuda=pycuda.VERSION_TEXT,
                cuda_headers=cuda.get_version(),
                driver_api=cuda.get_driver_version(),
                context_init_ms=init,
                compile_load_ms=(perf_counter() - t) * 1000,
                memory="NumPy paginable; copias síncronas",
            )
        except Exception:
            self.close()
            raise

    def close(self):
        self.old = self.new = None
        if self.context is not None:
            self.context.pop()
            self.context.detach()
            self.context = None

    def run(self, image, fid, params, threads):
        free, _ = self.cuda.mem_get_info()
        if image.nbytes * 10 + 128 * 1024 * 1024 > free:
            raise MemoryError("Memoria GPU insuficiente.")
        try:
            return FILTERS[fid].execute(self, image, params, threads)
        except self.cuda.MemoryError as exc:
            raise MemoryError("No se pudo reservar memoria en la GPU.") from exc

    def launch_info(self, name, image, threads, ms):
        blocks = (image.shape[0] * image.shape[1] + threads - 1) // threads
        return dict(
            kernel=name,
            block=[threads, 1, 1],
            grid=[blocks, 1, 1],
            total_threads=blocks * threads,
            kernel_ms=ms,
        )

    def legacy(self, image, fid, mask, threads):
        # Kernels originales se invocan por canal; nunca se calcula luminancia.
        results = []
        metrics = dict(
            allocation_ms=0, h2d_ms=0, d2h_ms=0, kernel_ms=0, total_ms=0, launches=[]
        )
        for channel in range(3):
            entry = np.ascontiguousarray(image[:, :, channel])
            f = None
            try:
                t = perf_counter()
                f = crear_filtro(self.old, entry, fid, mask, threads)
                metrics["allocation_ms"] += (perf_counter() - t) * 1000
                times = f.ejecutar()
                for key, value in times.items():
                    metrics[key] += value
                results.append(f.salida.copy())
                launch = self.launch_info(
                    f.nombre_kernel, entry, threads, times["kernel_ms"]
                )
                launch["channel"] = ["R", "G", "B"][channel]
                metrics["launches"].append(launch)
            finally:
                if f is not None:
                    f.cerrar()
        return np.stack(results, axis=2), metrics

    def pipeline(self, image, kernel, threads, institutional=False, strength=1.5):
        cuda = self.cuda
        allocated = []
        launches = []
        t = perf_counter()

        def alloc(n):
            p = cuda.mem_alloc(n)
            allocated.append(p)
            return p

        def launch(name, args):
            a, b = cuda.Event(), cuda.Event()
            a.record()
            self.new.get_function(name)(
                *args,
                block=(threads, 1, 1),
                grid=((image.shape[0] * image.shape[1] + threads - 1) // threads, 1, 1)
            )
            b.record()
            b.synchronize()
            launches.append(self.launch_info(name, image, threads, a.time_till(b)))

        try:
            a = alloc(image.nbytes)
            b = alloc(image.nbytes)
            k = alloc(kernel.nbytes)
            edge = alloc(image.nbytes) if institutional else None
            out = alloc(image.nbytes) if institutional else b
            allocation_ms = (perf_counter() - t) * 1000
            t = perf_counter()
            cuda.memcpy_htod(a, image)
            cuda.memcpy_htod(k, kernel)
            cuda.Context.synchronize()
            h2d = (perf_counter() - t) * 1000
            h, w = image.shape[:2]
            wh = (np.int32(w), np.int32(h))
            launch("convolution", (a, b, k, *wh, np.int32(kernel.shape[0])))
            if institutional:
                launch("sobel", (b, edge, *wh))
                launch("ups", (b, edge, out, *wh, np.float32(strength)))
            result = np.empty_like(image)
            t = perf_counter()
            cuda.memcpy_dtoh(result, out)
            d2h = (perf_counter() - t) * 1000
            return result, dict(
                allocation_ms=allocation_ms,
                h2d_ms=h2d,
                d2h_ms=d2h,
                kernel_ms=sum(x["kernel_ms"] for x in launches),
                launches=launches,
            )
        finally:
            for ptr in reversed(allocated):
                ptr.free()

    def convolution(self, image, kernel, threads):
        return self.pipeline(image, kernel, threads)

    def institutional(self, image, kernel, strength, threads):
        return self.pipeline(image, kernel, threads, True, strength)
