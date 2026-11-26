import numpy as np

ID = "relieve"
NAME = "Relieve"
DESCRIPTION = "Convolución direccional [-2,-1,0;-1,1,1;0,1,2], más 128 para visualizar."
PARAMETERS = {}


def execute(engine, image, params, threads):
    mask = np.array([[-2, -1, 0], [-1, 1, 1], [0, 1, 2]], np.float32)
    return engine.convolution(image, mask, threads)
