-- =====================================================================
-- V20 — Partir un lote: parte de los animales sale (DIVISION) y entra a un
-- lote nuevo (su INGRESO lleva datos.origenLoteId), en la misma finca o en
-- otra propia. Así se traslada una parte: el lote nuevo nace en el destino.
-- =====================================================================

ALTER TABLE evento_lote DROP CONSTRAINT evento_lote_tipo_check;
ALTER TABLE evento_lote ADD CONSTRAINT evento_lote_tipo_check CHECK (tipo IN (
    'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
    'PRODUCCION_HUEVOS', 'VENTA_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION',
    'TRASLADO', 'DIVISION'));
