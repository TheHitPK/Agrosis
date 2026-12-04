package com.tuempresa.agro.ia;

import java.math.BigDecimal;
import java.util.List;

/**
 * Puerto hacia el servicio de IA (Python/FastAPI) para medir un bovino en una
 * foto de lado con la tarjeta de referencia. El backend no se acopla al
 * servicio: hoy lo implementa {@link EstimadorPesoHttp}; en los tests, uno falso.
 */
public interface EstimadorPesoFoto {

    /**
     * Mide el animal de la foto. Lanza {@code ResponseStatusException} 422 si
     * la foto no sirve (sin tarjeta, sin animal) y 503 si el servicio no responde.
     */
    MedicionFoto medir(byte[] foto, String nombreArchivo);

    /**
     * Resultado crudo del servicio: medidas en cm y peso según la fórmula, sin
     * calibrar. {@code vistaPrevia} es un JPEG en base64 con la silueta medida.
     */
    record MedicionFoto(BigDecimal pesoKg, BigDecimal largoCm, BigDecimal profundidadCm, BigDecimal perimetroCm,
                        BigDecimal altoCm, List<String> avisos, String modelo, String vistaPrevia) {
    }
}
