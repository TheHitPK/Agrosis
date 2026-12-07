-- Ajuste de la cuenta: con true, toda VENTA de animales o de un lote necesita
-- la guía de movilización SIGMAV (registrada o su número). La venta de huevos no.
ALTER TABLE cliente ADD COLUMN exigir_guia_venta boolean NOT NULL DEFAULT false;
