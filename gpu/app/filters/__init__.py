"""Catálogo: cada efecto define sus parámetros y su secuencia de kernels."""

from . import (
    goku_overlay,
    laplaciano,
    media,
    nitidez,
    radial_zoom_blur,
    relieve,
    ups_ilustrado,
)

FILTERS = {
    f.ID: f
    for f in (
        media,
        nitidez,
        laplaciano,
        relieve,
        radial_zoom_blur,
        ups_ilustrado,
        goku_overlay,
    )
}


def catalog():
    return [
        dict(
            id=f.ID,
            name=f.NAME,
            version=1,
            description=f.DESCRIPTION,
            parameters=f.PARAMETERS,
        )
        for f in FILTERS.values()
    ]


def validate(filter_id, parameters):
    if filter_id not in FILTERS:
        raise ValueError("Filtro desconocido.")
    spec = FILTERS[filter_id].PARAMETERS
    if not isinstance(parameters, dict) or set(parameters) - set(spec):
        raise ValueError("Parámetros no permitidos para este filtro.")
    result = {}
    for name, rule in spec.items():
        value = parameters.get(name, rule["default"])
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError(f"{name} debe ser numérico.")
        if "values" in rule and value not in rule["values"]:
            raise ValueError(f'{name}: valores permitidos {rule["values"]}.')
        if not rule.get("min", float("-inf")) <= value <= rule.get("max", float("inf")):
            raise ValueError(f"{name} fuera del rango permitido.")
        result[name] = value
    return result
