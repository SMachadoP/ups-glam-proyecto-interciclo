from dataclasses import dataclass
from io import BytesIO
import hashlib, warnings, time
import numpy as np
from PIL import Image, ImageOps, UnidentifiedImageError


@dataclass
class Limits:
    max_bytes: int = 20 * 1024 * 1024
    max_pixels: int = 16_000_000
    max_side: int = 6000


class InputError(ValueError):
    pass


def decode(data, limits):
    if not data or len(data) > limits.max_bytes:
        raise InputError("Archivo vacío o demasiado grande.")
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(data)) as im:
                if im.format not in ("JPEG", "PNG", "PPM", "BMP", "TIFF"):
                    raise InputError("Formato real no permitido.")
                if (
                    im.width * im.height > limits.max_pixels
                    or max(im.size) > limits.max_side
                ):
                    raise InputError("Dimensiones no permitidas.")
                if getattr(im, "n_frames", 1) != 1 or im.mode not in (
                    "1",
                    "L",
                    "LA",
                    "P",
                    "RGB",
                    "RGBA",
                    "CMYK",
                ):
                    raise InputError("Use una imagen estática de 8 bits por canal.")
                im.verify()
            with Image.open(BytesIO(data)) as im:
                im = ImageOps.exif_transpose(im)
                if im.mode in ("RGBA", "LA", "P"):
                    rgba = im.convert("RGBA")
                    im = Image.alpha_composite(
                        Image.new("RGBA", rgba.size, "white"), rgba
                    )
                return np.ascontiguousarray(im.convert("RGB"), dtype=np.float32)
    except (
        UnidentifiedImageError,
        OSError,
        Image.DecompressionBombError,
        Image.DecompressionBombWarning,
    ) as e:
        raise InputError("El contenido no es una imagen válida.") from e


def png(array, fid=""):
    v = (
        np.abs(array)
        if fid == "laplaciano"
        else (array + 128 if fid in ("gabor", "relieve") else array)
    )
    v = np.floor(np.clip(v, 0, 255) + 0.5).astype(np.uint8)
    out = BytesIO()
    Image.fromarray(v).save(out, format="PNG")
    return out.getvalue()


def process(data, fid, params, threads, engine, limits, validation=False):
    start = time.perf_counter()
    image = decode(data, limits)
    if validation and image.shape[0] * image.shape[1] > 4096:
        raise InputError("Validación float32 limitada a 4096 píxeles.")
    prepare = (time.perf_counter() - start) * 1000
    result, metrics = engine.run(image, fid, params, threads)
    if not np.isfinite(result).all():
        raise RuntimeError("Salida GPU no finita.")
    t = time.perf_counter()
    files = {"original": png(image), "result": png(result, fid)}
    if validation:
        out = BytesIO()
        np.save(out, result, allow_pickle=False)
        files["raw"] = out.getvalue()
    metrics.update(
        filter=fid,
        filter_version=1,
        parameters=params,
        width=image.shape[1],
        height=image.shape[0],
        block=metrics["launches"][0]["block"],
        grid=metrics["launches"][0]["grid"],
        total_threads=sum(x["total_threads"] for x in metrics["launches"]),
        sha256_input=hashlib.sha256(data).hexdigest(),
        sha256_float32=hashlib.sha256(result.tobytes()).hexdigest(),
        sha256_result=hashlib.sha256(files["result"]).hexdigest(),
        backend=engine.info["backend"],
        unit="ms",
        decode_prepare_ms=prepare,
        encode_ms=(time.perf_counter() - t) * 1000,
    )
    return files, metrics
