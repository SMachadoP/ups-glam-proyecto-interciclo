"""Referencia escalar SOLO para matrices pequeñas de pruebas; no se importa en producción."""

import numpy as np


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


def radial_zoom_blur(image, strength, samples=9):
    height, width, _ = image.shape
    center_x = np.float32((width - 1) * 0.5)
    center_y = np.float32((height - 1) * 0.5)
    strength = np.float32(strength)
    output = np.empty_like(image)
    for y in range(height):
        for x in range(width):
            accumulated = np.zeros(3, dtype=np.float32)
            for sample in range(samples):
                t = np.float32(
                    strength * np.float32(sample / (samples - 1))
                )
                sample_x = np.float32(
                    np.float32(x)
                    + np.float32(center_x - np.float32(x)) * t
                )
                sample_y = np.float32(
                    np.float32(y)
                    + np.float32(center_y - np.float32(y)) * t
                )
                sample_x = np.clip(sample_x, 0, width - 1)
                sample_y = np.clip(sample_y, 0, height - 1)
                x0, y0 = int(sample_x), int(sample_y)
                x1, y1 = min(x0 + 1, width - 1), min(y0 + 1, height - 1)
                fx = np.float32(sample_x - np.float32(x0))
                fy = np.float32(sample_y - np.float32(y0))
                top = image[y0, x0] + (image[y0, x1] - image[y0, x0]) * fx
                bottom = image[y1, x0] + (image[y1, x1] - image[y1, x0]) * fx
                accumulated += top + (bottom - top) * fy
            output[y, x] = accumulated / np.float32(samples)
    return output


def expected(image, fid, params):
    if fid == "goku_overlay":
        from app.filters.goku_overlay import prepare_overlay

        overlay, left, top = prepare_overlay(image.shape)
        height, width = overlay.shape[:2]
        result = image.copy()
        alpha = overlay[:, :, 3:4] / np.float32(255)
        result[top : top + height, left : left + width] = (
            overlay[:, :, :3] * alpha
            + result[top : top + height, left : left + width] * (1 - alpha)
        )
        return result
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
    if fid == "radial_zoom_blur":
        return radial_zoom_blur(image, params.get("strength", 0.2))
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
