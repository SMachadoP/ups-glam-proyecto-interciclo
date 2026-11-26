ID = "media"
NAME = "Media"
DESCRIPTION = "Media aritmética; kernel original float32 y extensión con ceros."
PARAMETERS = {"mask": {"default": 9, "values": [3, 9, 21]}}


def execute(engine, image, params, threads):
    return engine.legacy(image, ID, int(params["mask"]), threads)
