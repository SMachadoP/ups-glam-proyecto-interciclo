ID = "nitidez"
NAME = "Nitidez"
DESCRIPTION = "Máscara [0,-1,0;-1,5,-1;0,-1,0], ceros fuera de la imagen."
PARAMETERS = {}


def execute(engine, image, params, threads):
    return engine.legacy(image, ID, 3, threads)
