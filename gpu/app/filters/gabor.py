import numpy as np

ID = "gabor"
NAME = "Gabor artístico"
DESCRIPTION = "Gabor real 9×9, sigma=2, gamma=.5, fase=0; media cero y norma L1=1."
PARAMETERS = {
    "angle": {"default": 45, "values": [0, 45, 90, 135]},
    "wavelength": {"default": 4, "min": 2, "max": 8},
}


def coefficients(params):
    y, x = np.mgrid[-4:5, -4:5].astype(np.float64)
    theta = np.deg2rad(params["angle"])
    u, v = x * np.cos(theta) + y * np.sin(theta), -x * np.sin(theta) + y * np.cos(theta)
    k = np.exp(-(u * u + 0.25 * v * v) / 8) * np.cos(
        2 * np.pi * u / params["wavelength"]
    )
    k -= k.mean()
    return np.ascontiguousarray(k / np.abs(k).sum(), dtype=np.float32)


def execute(engine, image, params, threads):
    return engine.convolution(image, coefficients(params), threads)
