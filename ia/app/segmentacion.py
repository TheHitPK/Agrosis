"""Silueta del animal con un modelo libre (torchvision, licencia BSD).

DeepLabV3 + MobileNetV3 entrenado con las 20 clases de Pascal VOC, que incluyen
"cow" (vaca). Es liviano (~45 MB) y corre en CPU en uno o dos segundos.
Los pesos se descargan la primera vez a la caché de torch (~/.cache/torch).
"""

from __future__ import annotations

import threading

import numpy as np

CLASE_VACA = 10
# A veces el modelo confunde un bovino con caballo u oveja: si casi no ve "vaca", se aceptan.
CLASES_PARECIDAS = (10, 13, 17)
LADO_TRABAJO = 520  # lado menor de la imagen que entra al modelo

_modelo = None
_cerrojo = threading.Lock()


def _cargar():
    global _modelo
    with _cerrojo:
        if _modelo is None:
            import torch
            from torchvision.models.segmentation import (
                DeepLabV3_MobileNet_V3_Large_Weights,
                deeplabv3_mobilenet_v3_large,
            )

            torch.set_num_threads(max(1, min(4, torch.get_num_threads())))
            pesos = DeepLabV3_MobileNet_V3_Large_Weights.COCO_WITH_VOC_LABELS_V1
            m = deeplabv3_mobilenet_v3_large(weights=pesos)
            m.eval()
            _modelo = m
    return _modelo


def precargar() -> None:
    _cargar()


def silueta(rgb: np.ndarray) -> np.ndarray:
    """Máscara uint8 (1 = bovino) del mismo tamaño que la imagen de entrada (RGB, ya en LADO_TRABAJO)."""
    import torch

    modelo = _cargar()
    x = torch.from_numpy(rgb).permute(2, 0, 1).float().div(255.0)
    media = torch.tensor([0.485, 0.456, 0.406]).view(3, 1, 1)
    desvio = torch.tensor([0.229, 0.224, 0.225]).view(3, 1, 1)
    x = ((x - media) / desvio).unsqueeze(0)
    with torch.inference_mode():
        salida = modelo(x)["out"][0]  # 21 x H x W
    clases = salida.argmax(0).numpy()
    vaca = clases == CLASE_VACA
    if vaca.sum() < 0.01 * vaca.size:
        vaca = np.isin(clases, CLASES_PARECIDAS)
    return vaca.astype(np.uint8)
