-- =====================================================================
-- V6 — Costo y ganancia por animal.
-- =====================================================================

-- Lo que costó el animal al entrar a la finca: precio de compra, o el valor
-- asignado en el inventario inicial. Null en los nacidos en la finca.
ALTER TABLE animal ADD COLUMN costo_inicial_usd numeric(12,2) CHECK (costo_inicial_usd >= 0);

-- Precio de referencia del kilo en pie, por categoría (BECERRO, NOVILLO, VACA…)
-- o GENERAL para las que no tengan uno propio. Sirve para estimar el valor del animal.
CREATE TABLE precio_referencia (
    cliente_id       uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    categoria        varchar(20)   NOT NULL CHECK (categoria IN (
                         'GENERAL', 'BECERRO', 'BECERRA', 'MAUTE', 'MAUTA', 'NOVILLO', 'NOVILLA', 'TORO', 'VACA')),
    usd_kg           numeric(8,3)  NOT NULL CHECK (usd_kg > 0 AND usd_kg < 100),
    actualizado_en   timestamptz   NOT NULL DEFAULT now(),
    actualizado_por  uuid          REFERENCES usuario (id),
    PRIMARY KEY (cliente_id, categoria)
);

ALTER TABLE precio_referencia ENABLE ROW LEVEL SECURITY;
ALTER TABLE precio_referencia FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON precio_referencia
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Para repartir los gastos de una finca por mes.
CREATE INDEX ix_comprobante_finca_compra ON comprobante (establecimiento_id, fecha)
    WHERE tipo = 'COMPRA' AND estado = 'REGISTRADO';
