from pathlib import Path
import time

import numpy as np
from PIL import Image

ID = "goku_overlay"
NAME = "Goku"
DESCRIPTION = (
    "Composición RGB con transparencia de Goku en el costado inferior derecho; "
    "se desbloquea al publicar tres posts."
)
PARAMETERS = {}

ASSET = Path(__file__).parent / "assets" / "goku.png"


def prepare_overlay(image_shape):
    height, width = image_shape[:2]
    margin_x = max(1, round(width * 0.03))
    margin_y = max(1, round(height * 0.03))
    available_width = max(1, width - 2 * margin_x)
    available_height = max(1, height - 2 * margin_y)

    with Image.open(ASSET) as source:
        source = source.convert("RGBA")
        scale = min(
            available_width / source.width,
            min(0.4 * height, available_height) / source.height,
        )
        target_size = (
            max(1, round(source.width * scale)),
            max(1, round(source.height * scale)),
        )
        overlay = np.asarray(
            source.resize(target_size, Image.Resampling.LANCZOS),
            dtype=np.float32,
        )

    overlay_height, overlay_width = overlay.shape[:2]
    left = max(0, width - margin_x - overlay_width)
    top = max(0, height - margin_y - overlay_height)
    return np.ascontiguousarray(overlay), left, top


def execute(engine, image, params, threads):
    overlay, left, top = prepare_overlay(image.shape)
    height, width = image.shape[:2]
    overlay_height, overlay_width = overlay.shape[:2]
    cuda = engine.cuda
    allocated = []
    try:
        start = time.perf_counter()
        source = cuda.mem_alloc(image.nbytes)
        allocated.append(source)
        stamp = cuda.mem_alloc(overlay.nbytes)
        allocated.append(stamp)
        destination = cuda.mem_alloc(image.nbytes)
        allocated.append(destination)
        allocation_ms = (time.perf_counter() - start) * 1000

        start = time.perf_counter()
        cuda.memcpy_htod(source, image)
        cuda.memcpy_htod(stamp, overlay)
        cuda.Context.synchronize()
        h2d_ms = (time.perf_counter() - start) * 1000

        start_event, end_event = cuda.Event(), cuda.Event()
        start_event.record()
        engine.new.get_function("goku_overlay_kernel")(
            source,
            stamp,
            destination,
            np.int32(width),
            np.int32(height),
            np.int32(overlay_width),
            np.int32(overlay_height),
            np.int32(left),
            np.int32(top),
            block=(threads, 1, 1),
            grid=((height * width + threads - 1) // threads, 1, 1),
        )
        end_event.record()
        end_event.synchronize()
        kernel_ms = start_event.time_till(end_event)

        result = np.empty_like(image)
        start = time.perf_counter()
        cuda.memcpy_dtoh(result, destination)
        d2h_ms = (time.perf_counter() - start) * 1000

        return result, {
            "allocation_ms": allocation_ms,
            "h2d_ms": h2d_ms,
            "d2h_ms": d2h_ms,
            "kernel_ms": kernel_ms,
            "launches": [
                engine.launch_info("goku_overlay_kernel", image, threads, kernel_ms)
            ],
        }
    finally:
        for pointer in reversed(allocated):
            pointer.free()


CUDA_SOURCE = r"""
__global__ void goku_overlay_kernel(
    const float *input, const float *overlay, float *output,
    int width, int height, int overlay_width, int overlay_height,
    int left, int top
) {
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= (size_t)width * height) return;

    int x = (int)(i % width);
    int y = (int)(i / width);
    bool inside = x >= left && x < left + overlay_width &&
                  y >= top && y < top + overlay_height;
    size_t overlay_index = 0;
    float alpha = 0.0f;
    if (inside) {
        int overlay_x = x - left;
        int overlay_y = y - top;
        overlay_index = 4 * ((size_t)overlay_y * overlay_width + overlay_x);
        alpha = overlay[overlay_index + 3] / 255.0f;
    }

    for (int channel = 0; channel < 3; channel++) {
        float base = input[3 * i + channel];
        output[3 * i + channel] = inside
            ? overlay[overlay_index + channel] * alpha + base * (1.0f - alpha)
            : base;
    }
}
"""
