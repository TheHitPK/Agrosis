-- =====================================================================
-- V25 — Reproducción de aves.
-- Propósitos nuevos del lote: REPRODUCTORAS (gallos y gallinas que dan
-- huevo fértil) y PATIO (criollas de patio, doble propósito).
-- INCUBACION (huevos puestos en incubadora o bajo una clueca) y ECLOSION
-- (los nacidos pasan a un lote nuevo, a uno abierto o al mismo lote).
-- Los gallos (datos.machos) y los huevos para incubar (datos.incubables)
-- van en los datos de los eventos: no hacen falta columnas nuevas.
-- =====================================================================

ALTER TABLE lote DROP CONSTRAINT lote_proposito_check;
ALTER TABLE lote ALTER COLUMN proposito TYPE varchar(15);
ALTER TABLE lote ADD CONSTRAINT lote_proposito_check
    CHECK (proposito IN ('ENGORDE', 'LEVANTE', 'POSTURA', 'REPRODUCTORAS', 'PATIO'));

ALTER TABLE evento_lote DROP CONSTRAINT evento_lote_tipo_check;
ALTER TABLE evento_lote ADD CONSTRAINT evento_lote_tipo_check CHECK (tipo IN (
    'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
    'PRODUCCION_HUEVOS', 'VENTA_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION',
    'TRASLADO', 'DIVISION', 'INCORPORACION', 'INCUBACION', 'ECLOSION'));
