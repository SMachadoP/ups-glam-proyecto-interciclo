"""Referencia escalar SOLO para matrices pequeñas de pruebas; no se importa en producción."""

import numpy as np
from app.filters.gabor import coefficients


def convolution(image, k):
    h, w, c = image.shape
    r = len(k) // 2
    out = np.zeros_like(image)
    for y in range(h):
        for x in range(w):
            for ch in range(c):
                s = np.float32(0)
                for dy in range(-r, r + 1):
                    for dx in range(-r, r + 1):
                        yy, xx = y - dy, x - dx
                        if 0 <= yy < h and 0 <= xx < w:
                            s = np.float32(
                                s + np.float32(image[yy, xx, ch] * k[dy + r, dx + r])
                            )
                out[y, x, ch] = s
    return out


def expected(image, fid, params):
    if fid == "media":
        n = int(params.get("mask", 9))
        return convolution(
            image, np.full((n, n), np.float32(1) / np.float32(n * n), np.float32)
        )
    if fid == "nitidez":
        return convolution(
            image, np.array([[0, -1, 0], [-1, 5, -1], [0, -1, 0]], np.float32)
        )
    if fid == "laplaciano":
        return convolution(
            image, np.array([[0, 1, 0], [1, -4, 1], [0, 1, 0]], np.float32)
        )
    if fid == "relieve":
        return convolution(
            image, np.array([[-2, -1, 0], [-1, 1, 1], [0, 1, 2]], np.float32)
        )
    if fid == "gabor":
        return convolution(
            image,
            coefficients(
                dict(
                    angle=params.get("angle", 45),
                    wavelength=params.get("wavelength", 4),
                )
            ),
        )
    smooth = convolution(
        image, np.array([[1, 2, 1], [2, 4, 2], [1, 2, 1]], np.float32) / 16
    )
    x = convolution(smooth, np.array([[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]], np.float32))
    y = convolution(smooth, np.array([[-1, -2, -1], [0, 0, 0], [1, 2, 1]], np.float32))
    edge = np.sqrt(x * x + y * y)
    q = np.floor(np.clip(smooth / 255, 0, 1) * 4) / 4
    ink = 1 - np.minimum(0.9, edge * np.float32(params.get("edge_strength", 1.5)) / 255)
    out = np.empty_like(image)
    out[:, :, 0] = (12 + 231 * q[:, :, 0]) * ink[:, :, 0]
    out[:, :, 1] = (48 + 150 * q[:, :, 1]) * ink[:, :, 1]
    out[:, :, 2] = (100 + 100 * q[:, :, 2]) * ink[:, :, 2]
    h, w = image.shape[:2]
    band = max(1, h // 8)
    scale = max(1, min(w // 24, band // 9))
    glyphs = [
        [17, 17, 17, 17, 17, 17, 14],
        [30, 17, 17, 30, 16, 16, 16],
        [15, 16, 16, 14, 1, 1, 30],
    ]
    for yy in range(h - band, h):
        for xx in range(w):
            rgb = [12, 48, 100]
            a, b = xx - scale, yy - (h - band + (band - 7 * scale) // 2)
            # CUDA divide enteros hacia cero; banda pequeña puede dar numerador negativo.
            b = yy - (h - band + int((band - 7 * scale) / 2))
            if a >= 0 and 0 <= b < 7 * scale:
                cell, col = a // (6 * scale), (a // scale) % 6
                if cell < 3 and col < 5 and glyphs[cell][b // scale] & (1 << (4 - col)):
                    rgb = [243, 198, 37]
            if yy >= h - max(1, scale):
                rgb = [243, 198, 37]
            out[yy, xx] = rgb
    return out
