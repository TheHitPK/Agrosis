-- =====================================================================
-- V16 — Traslado de un lote entero a otra finca del mismo cliente.
-- Como en los animales: el evento TRASLADO se guarda con la finca de
-- origen y datos.destinoId; lote.establecimiento_id pasa a ser proyección
-- (finca del INGRESO o destino del último traslado vigente).
-- La ubicación (galpón) también: la del alta queda en ubicacion_alta y
-- lote.ubicacion es la actual (la del último traslado, si hubo).
-- =====================================================================

ALTER TABLE evento_lote DROP CONSTRAINT evento_lote_tipo_check;
ALTER TABLE evento_lote ADD CONSTRAINT evento_lote_tipo_check CHECK (tipo IN (
    'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
    'PRODUCCION_HUEVOS', 'VENTA_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION',
    'TRASLADO'));

ALTER TABLE lote ADD COLUMN ubicacion_alta varchar(80);
UPDATE lote SET ubicacion_alta = ubicacion;
