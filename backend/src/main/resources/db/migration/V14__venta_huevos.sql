-- Venta de huevos de un lote de postura: cantidad = huevos vendidos,
-- datos.precioUsd = precio total, datos.comprador. No saca animales del lote.
ALTER TABLE evento_lote DROP CONSTRAINT evento_lote_tipo_check;
ALTER TABLE evento_lote ADD CONSTRAINT evento_lote_tipo_check CHECK (tipo IN (
    'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
    'PRODUCCION_HUEVOS', 'VENTA_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION'));

-- Ventas para finanzas: las de lotes se buscan por tipo y fecha en todo el cliente.
CREATE INDEX ix_evento_lote_cliente_tipo ON evento_lote (cliente_id, tipo, fecha DESC);
