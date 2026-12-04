import base64

import cv2
import numpy as np
import pytest
from fastapi import HTTPException

from app import main, medicion

PX_CM = 4.0  # escala de la foto sintética


def _vaca_sintetica(con_marcador=True, cortada=False):
    """Foto 2000x1400 con un 'bovino' de tronco 160 x 70 cm y la tarjeta de 18 cm al lado."""
    h, w = 1400, 2000
    img = np.full((h, w, 3), 235, np.uint8)
    mascara = np.zeros((h, w), np.uint8)

    x0 = 300 if not cortada else -100
    y0 = 400
    tronco_l, tronco_p = int(160 * PX_CM), int(70 * PX_CM)
    cv2.rectangle(mascara, (x0, y0), (x0 + tronco_l, y0 + tronco_p), 1, -1)
    for dx in (20, 90, tronco_l - 110, tronco_l - 40):  # patas de 12 cm de ancho y 60 de alto
        cv2.rectangle(mascara, (x0 + dx, y0 + tronco_p), (x0 + dx + 48, y0 + tronco_p + 240), 1, -1)
    cv2.rectangle(mascara, (x0 + tronco_l, y0 - 60), (x0 + tronco_l + 120, y0 + 60), 1, -1)  # cabeza
    img[mascara > 0] = (90, 60, 40)

    if con_marcador:
        lado = int(medicion.LADO_MARCADOR_CM * PX_CM)
        dic = cv2.aruco.getPredefinedDictionary(medicion.DICCIONARIO_ARUCO)
        marca = cv2.aruco.generateImageMarker(dic, medicion.ID_MARCADOR, lado)
        my, mx = 900, 1300
        img[my : my + lado, mx : mx + lado] = cv2.cvtColor(marca, cv2.COLOR_GRAY2RGB)

    ok, jpg = cv2.imencode(".jpg", cv2.cvtColor(img, cv2.COLOR_RGB2BGR), [cv2.IMWRITE_JPEG_QUALITY, 95])
    assert ok

    def segmentar(trabajo):
        return cv2.resize(mascara, (trabajo.shape[1], trabajo.shape[0]), interpolation=cv2.INTER_NEAREST)

    return jpg.tobytes(), segmentar


def test_mide_el_tronco_y_aplica_schaeffer():
    datos, segmentar = _vaca_sintetica()
    r = main.estimar(datos, segmentar=segmentar)

    assert r["largoCm"] == pytest.approx(160, rel=0.04)
    assert r["profundidadCm"] == pytest.approx(70, rel=0.04)
    perimetro = 70 * medicion.FACTOR_PERIMETRO
    esperado = perimetro**2 * 160 / medicion.DIVISOR_SCHAEFFER  # ~508 kg
    assert r["pesoKg"] == pytest.approx(esperado, rel=0.1)
    assert r["avisos"] == []
    assert base64.b64decode(r["vistaPrevia"])[:2] == b"\xff\xd8"  # es un JPEG


def test_sin_tarjeta_pide_la_referencia():
    datos, segmentar = _vaca_sintetica(con_marcador=False)
    with pytest.raises(HTTPException) as e:
        main.estimar(datos, segmentar=segmentar)
    assert e.value.status_code == 422
    assert "tarjeta" in e.value.detail


def test_animal_cortado_avisa():
    datos, segmentar = _vaca_sintetica(cortada=True)
    r = main.estimar(datos, segmentar=segmentar)
    assert any("cortado" in a for a in r["avisos"])


def test_sin_animal():
    datos, _ = _vaca_sintetica()
    with pytest.raises(HTTPException) as e:
        main.estimar(datos, segmentar=lambda t: np.zeros(t.shape[:2], np.uint8))
    assert e.value.status_code == 422


def test_imagen_invalida():
    with pytest.raises(HTTPException) as e:
        main.estimar(b"no es una imagen")
    assert e.value.status_code == 400


def test_bloque_mas_largo():
    assert medicion._bloque_mas_largo(np.array([0, 1, 1, 0, 1, 1, 1, 0], bool)) == (4, 6)
    assert medicion._bloque_mas_largo(np.array([1, 1], bool)) == (0, 1)
