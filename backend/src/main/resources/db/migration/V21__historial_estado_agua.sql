-- =====================================================================
-- V21 — Historial del estado de las fuentes de agua: cada cambio (se secó,
-- bajó el nivel, se dañó, volvió a estar operativa) queda registrado para
-- saber cuántos días estuvo seca en el año. fuente_agua.estado sigue siendo
-- el estado actual (el último cambio).
-- =====================================================================

CREATE TABLE cambio_estado_agua (
    id              uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id      uuid         NOT NULL,
    fuente_id       uuid         NOT NULL REFERENCES fuente_agua (id),
    estado          varchar(10)  NOT NULL CHECK (estado IN ('OPERATIVA', 'BAJA', 'SECA', 'DANADA')),
    desde           timestamptz  NOT NULL,
    observacion     text,
    usuario_id      uuid,
    registrado_en   timestamptz  NOT NULL DEFAULT now()
);
CREATE INDEX ix_cambio_estado_agua_fuente ON cambio_estado_agua (fuente_id, desde);
CREATE INDEX ix_cambio_estado_agua_cliente ON cambio_estado_agua (cliente_id);

-- El estado que tiene hoy cada fuente es su primer registro.
INSERT INTO cambio_estado_agua (cliente_id, fuente_id, estado, desde)
SELECT cliente_id, id, estado, estado_desde FROM fuente_agua;

ALTER TABLE cambio_estado_agua ENABLE ROW LEVEL SECURITY;
ALTER TABLE cambio_estado_agua FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON cambio_estado_agua
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Inmutable: un cambio equivocado se corrige con otro cambio.
REVOKE UPDATE, DELETE ON cambio_estado_agua FROM ${appRole};
