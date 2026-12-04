import time

import numpy as np

ID = "radial_zoom_blur"
NAME = "Desenfoque Zoom Radial"
DESCRIPTION = (
    "Convolución radial espacialmente variable: 9 muestras bilineales por canal "
    "hacia el centro, con intensidad fija 0.2."
)
PARAMETERS = {"strength": {"default": 0.2, "min": 0.05, "max": 0.5}}

CUDA_SOURCE = r"""
__global__ void radial_zoom_blur_kernel(
    const float *input, float *output, int width, int height, float strength
) {
    size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= (size_t)width * height) return;

    int y = (int)(i / width);
    int x = (int)(i - (size_t)y * width);
    float center_x = ((float)width - 1.0f) * 0.5f;
    float center_y = ((float)height - 1.0f) * 0.5f;
    const int samples = 9;

    for (int channel = 0; channel < 3; channel++) {
        float sum = 0.0f;
        for (int sample = 0; sample < samples; sample++) {
            float t = strength * ((float)sample / (float)(samples - 1));
            float sample_x = (float)x + (center_x - (float)x) * t;
            float sample_y = (float)y + (center_y - (float)y) * t;
            sample_x = fminf(fmaxf(sample_x, 0.0f), (float)(width - 1));
            sample_y = fminf(fmaxf(sample_y, 0.0f), (float)(height - 1));

            int x0 = (int)sample_x;
            int y0 = (int)sample_y;
            int x1 = min(x0 + 1, width - 1);
            int y1 = min(y0 + 1, height - 1);
            float fx = sample_x - (float)x0;
            float fy = sample_y - (float)y0;

            float top_left = input[3 * ((size_t)y0 * width + x0) + channel];
            float top_right = input[3 * ((size_t)y0 * width + x1) + channel];
            float bottom_left = input[3 * ((size_t)y1 * width + x0) + channel];
            float bottom_right = input[3 * ((size_t)y1 * width + x1) + channel];
            float top = top_left + (top_right - top_left) * fx;
            float bottom = bottom_left + (bottom_right - bottom_left) * fx;
            sum += top + (bottom - top) * fy;
        }
        output[3 * i + channel] = sum / (float)samples;
    }
}
"""


def execute(engine, image, params, threads):
    cuda = engine.cuda
    height, width = image.shape[:2]
    allocated = []
    try:
        start = time.perf_counter()
        source = cuda.mem_alloc(image.nbytes)
        allocated.append(source)
        destination = cuda.mem_alloc(image.nbytes)
        allocated.append(destination)
        allocation_ms = (time.perf_counter() - start) * 1000

        start = time.perf_counter()
        cuda.memcpy_htod(source, image)
        cuda.Context.synchronize()
        h2d_ms = (time.perf_counter() - start) * 1000

        start_event, end_event = cuda.Event(), cuda.Event()
        start_event.record()
        engine.new.get_function("radial_zoom_blur_kernel")(
            source,
            destination,
            np.int32(width),
            np.int32(height),
            np.float32(params["strength"]),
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
                engine.launch_info("radial_zoom_blur_kernel", image, threads, kernel_ms)
            ],
        }
    finally:
        for pointer in reversed(allocated):
            pointer.free()
