ID = "laplaciano"
NAME = "Laplaciano"
DESCRIPTION = "Máscara [0,1,0;1,-4,1;0,1,0]. Valor absoluto solo al visualizar."
PARAMETERS = {}


def execute(engine, image, params, threads):
    return engine.legacy(image, ID, 3, threads)
