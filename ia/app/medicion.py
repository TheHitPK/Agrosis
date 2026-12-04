"""Medidas del animal a partir de su silueta y de la tarjeta de referencia.

Todo lo de este módulo es geometría pura (numpy + OpenCV), sin el modelo de
segmentación, para poder probarlo con siluetas sintéticas.

Método (v1):
1. La tarjeta trae un marcador ArUco de lado conocido -> centímetros por píxel.
2. De la silueta se toma el "tronco": las filas donde el animal es más ancho
   (las patas, el cuello y la cola son angostos y quedan fuera).
   - profundidad = alto de ese bloque de filas (pecho/barriga),
   - largo = ancho mediano de esas filas.
3. Perímetro torácico ~= profundidad x FACTOR_PERIMETRO.
4. Peso (fórmula de Schaeffer, métrica) = perímetro² x largo / 10840.

Es una aproximación: la calibración con pesajes de báscula (en el backend)
corrige el sesgo propio de cada ganadería.
"""

from __future__ import annotations

from dataclasses import dataclass, field

import cv2
import numpy as np

# Tarjeta de referencia: DICT_4X4_50, id 0, impresa con 18 cm de lado (borde negro incluido).
DICCIONARIO_ARUCO = cv2.aruco.DICT_4X4_50
ID_MARCADOR = 0
LADO_MARCADOR_CM = 18.0

# Perímetro del pecho / profundidad lateral del tronco en bovinos (~2,6-2,8).
FACTOR_PERIMETRO = 2.65
DIVISOR_SCHAEFFER = 10840.0
UMBRAL_TRONCO = 0.55  # fila "de tronco" si su ancho >= 55 % del ancho máximo

MODELO = "silueta-schaeffer-v1"


class ErrorMedicion(Exception):
    """La foto no sirve para medir (el mensaje se le muestra al usuario)."""


@dataclass
class Marcador:
    esquinas: np.ndarray  # 4x2, en píxeles
    lado_px: float

    @property
    def px_por_cm(self) -> float:
        return self.lado_px / LADO_MARCADOR_CM


@dataclass
class Medidas:
    largo_cm: float
    profundidad_cm: float
    perimetro_cm: float
    alto_cm: float
    peso_kg: float
    # Para dibujar la vista previa (en píxeles de la silueta).
    tronco_arriba: int = 0
    tronco_abajo: int = 0
    avisos: list[str] = field(default_factory=list)


def detectar_marcador(gris: np.ndarray) -> Marcador | None:
    """Busca el marcador de la tarjeta. None si no aparece."""
    detector = cv2.aruco.ArucoDetector(
        cv2.aruco.getPredefinedDictionary(DICCIONARIO_ARUCO), cv2.aruco.DetectorParameters()
    )
    esquinas, ids, _ = detector.detectMarkers(gris)
    if ids is None:
        return None
    candidatos = [e.reshape(4, 2) for e, i in zip(esquinas, ids.flatten()) if i == ID_MARCADOR]
    if not candidatos:
        return None
    # Si hubiera más de uno, el más grande (el más cercano a la cámara).
    mejor = max(candidatos, key=_lado_medio)
    return Marcador(mejor.astype(np.float32), _lado_medio(mejor))


def _lado_medio(esq: np.ndarray) -> float:
    return float(np.mean([np.linalg.norm(esq[i] - esq[(i + 1) % 4]) for i in range(4)]))


def componente_principal(mascara: np.ndarray) -> tuple[np.ndarray, int]:
    """Se queda con la mancha más grande. Devuelve (máscara, número de manchas grandes)."""
    m = (mascara > 0).astype(np.uint8)
    nucleo = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, nucleo)
    n, etiquetas, stats, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    if n <= 1:
        return np.zeros_like(m), 0
    areas = stats[1:, cv2.CC_STAT_AREA]
    mayor = int(np.argmax(areas)) + 1
    grandes = int(np.sum(areas >= 0.3 * areas.max()))
    return (etiquetas == mayor).astype(np.uint8), grandes


def medir(silueta: np.ndarray, px_por_cm: float) -> Medidas:
    """Medidas a partir de una silueta binaria (1 = animal) ya en la escala de px_por_cm."""
    if px_por_cm <= 0:
        raise ValueError("px_por_cm debe ser positivo")
    filas = silueta.sum(axis=1).astype(float)
    if filas.max() <= 0:
        raise ErrorMedicion("No se encontró el animal en la foto.")

    ancho_max = filas.max()
    es_tronco = filas >= UMBRAL_TRONCO * ancho_max
    arriba, abajo = _bloque_mas_largo(es_tronco)
    anchos = filas[arriba : abajo + 1]

    largo_px = float(np.median(anchos))
    profundidad_px = float(abajo - arriba + 1)
    ys = np.nonzero(filas)[0]
    alto_px = float(ys.max() - arriba + 1)  # desde el lomo hasta las pezuñas

    largo = largo_px / px_por_cm
    profundidad = profundidad_px / px_por_cm
    perimetro = profundidad * FACTOR_PERIMETRO
    peso = perimetro**2 * largo / DIVISOR_SCHAEFFER

    avisos = []
    if profundidad_px < 25:
        avisos.append("El animal se ve muy pequeño en la foto: acércate un poco.")
    if not 0.9 <= largo / profundidad <= 3.2:
        avisos.append("La forma no parece un animal de lado: tómala de perfil, con el animal completo.")
    return Medidas(
        largo_cm=round(largo, 1),
        profundidad_cm=round(profundidad, 1),
        perimetro_cm=round(perimetro, 1),
        alto_cm=round(alto_px / px_por_cm, 1),
        peso_kg=round(peso, 1),
        tronco_arriba=arriba,
        tronco_abajo=abajo,
        avisos=avisos,
    )


def _bloque_mas_largo(bandera: np.ndarray) -> tuple[int, int]:
    """Índices (inicio, fin) del tramo continuo de True más largo."""
    mejor = (0, -1)
    inicio = None
    for i, v in enumerate(list(bandera) + [False]):
        if v and inicio is None:
            inicio = i
        elif not v and inicio is not None:
            if i - 1 - inicio > mejor[1] - mejor[0]:
                mejor = (inicio, i - 1)
            inicio = None
    return mejor


def toca_borde(silueta: np.ndarray, margen: int = 2) -> bool:
    return bool(
        silueta[:margen].any() or silueta[-margen:].any() or silueta[:, :margen].any() or silueta[:, -margen:].any()
    )
