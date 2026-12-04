"""Servicio de IA de Agrosis (FastAPI).

Por ahora un solo uso: estimar el peso de un bovino con una foto de lado que
muestre la tarjeta de referencia. No guarda nada; el backend (Spring Boot) es
quien guarda la foto, la estimación y la calibración con pesajes de báscula.
Escucha solo en la red interna: el teléfono nunca le habla directo.
"""

from __future__ import annotations

import base64
import io
import os
from contextlib import asynccontextmanager

import cv2
import numpy as np
from fastapi import FastAPI, File, HTTPException, UploadFile
from PIL import Image, ImageOps, UnidentifiedImageError

from . import medicion, segmentacion

MAX_BYTES = 12 * 1024 * 1024

@asynccontextmanager
async def _ciclo(_app: FastAPI):
    # Carga el modelo al arrancar para que la primera foto no tarde de más.
    if os.environ.get("AGRO_IA_PRECARGAR", "1") == "1":
        segmentacion.precargar()
    yield


app = FastAPI(title="Agrosis IA", version="1", lifespan=_ciclo)


@app.get("/salud")
def salud() -> dict:
    return {"estado": "ok", "modelo": medicion.MODELO}


@app.post("/peso/foto")
async def peso_foto(foto: UploadFile = File(...)) -> dict:
    datos = await foto.read()
    if not datos:
        raise HTTPException(400, "La foto está vacía.")
    if len(datos) > MAX_BYTES:
        raise HTTPException(413, "La foto es demasiado grande.")
    return estimar(datos)


def estimar(datos: bytes, segmentar=segmentacion.silueta) -> dict:
    try:
        img = ImageOps.exif_transpose(Image.open(io.BytesIO(datos))).convert("RGB")
    except (UnidentifiedImageError, OSError):
        raise HTTPException(400, "No se pudo leer la imagen: sube una foto JPG o PNG.")
    rgb = np.asarray(img)

    # El marcador se busca en la resolución completa (en fotos lejanas es pequeño).
    marcador = medicion.detectar_marcador(cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY))
    if marcador is None:
        raise HTTPException(
            422,
            "No se encontró la tarjeta de referencia. Debe verse completa, plana y junto al costado del animal.",
        )

    escala = segmentacion.LADO_TRABAJO / min(rgb.shape[:2])
    escala = min(escala, 1.0)
    trabajo = cv2.resize(rgb, None, fx=escala, fy=escala, interpolation=cv2.INTER_AREA) if escala < 1 else rgb
    mascara, manchas = medicion.componente_principal(segmentar(trabajo))
    # Que la tarjeta no cuente como parte del animal.
    esq_trabajo = (marcador.esquinas * escala).astype(np.int32)
    cv2.fillPoly(mascara, [esq_trabajo], 0)
    mascara, _ = medicion.componente_principal(mascara)
    if mascara.sum() < 0.02 * mascara.size:
        raise HTTPException(422, "No se encontró un bovino en la foto. Tómala de lado, con el animal completo.")

    try:
        m = medicion.medir(mascara, marcador.px_por_cm * escala)
    except medicion.ErrorMedicion as e:
        raise HTTPException(422, str(e))

    avisos = list(m.avisos)
    if manchas > 1:
        avisos.insert(0, "Hay más de un animal en la foto: se midió el más grande.")
    if medicion.toca_borde(mascara):
        avisos.insert(0, "El animal sale cortado en la foto: el peso puede quedar bajo.")
    if marcador.lado_px < 40:
        avisos.append("La tarjeta se ve muy pequeña: acércate o usa una foto de más resolución.")
    if not 15 <= m.peso_kg <= 1500:
        avisos.insert(0, "El resultado está fuera de lo normal para un bovino: revisa la foto.")

    return {
        "pesoKg": m.peso_kg,
        "largoCm": m.largo_cm,
        "profundidadCm": m.profundidad_cm,
        "perimetroCm": m.perimetro_cm,
        "altoCm": m.alto_cm,
        "avisos": avisos,
        "modelo": medicion.MODELO,
        "vistaPrevia": _vista_previa(trabajo, mascara, esq_trabajo, m),
    }


def _vista_previa(rgb: np.ndarray, mascara: np.ndarray, esquinas: np.ndarray, m: medicion.Medidas) -> str:
    """JPEG (base64) con la silueta, la tarjeta y el tronco medido, para que el usuario vea qué se midió."""
    img = rgb.copy()
    verde = np.array([95, 163, 106], dtype=np.float32)
    sel = mascara.astype(bool)
    img[sel] = (img[sel] * 0.55 + verde * 0.45).astype(np.uint8)
    contornos, _ = cv2.findContours(mascara, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    cv2.drawContours(img, contornos, -1, (255, 255, 255), 2)
    cv2.polylines(img, [esquinas], True, (255, 200, 0), 3)
    ancho = img.shape[1]
    for y in (m.tronco_arriba, m.tronco_abajo):
        cv2.line(img, (0, int(y)), (ancho - 1, int(y)), (255, 255, 255), 1, cv2.LINE_AA)
    ok, jpg = cv2.imencode(".jpg", cv2.cvtColor(img, cv2.COLOR_RGB2BGR), [cv2.IMWRITE_JPEG_QUALITY, 80])
    return base64.b64encode(jpg.tobytes()).decode("ascii") if ok else ""
