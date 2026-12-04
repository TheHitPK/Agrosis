-- =====================================================================
-- V7 — Peso estimado con una foto (servicio de IA).
-- Cada estimación queda guardada con su foto y sus medidas. Cuando el
-- animal además se pesa en báscula cerca de esa fecha, el par
-- (estimación, peso real) sirve para calibrar las siguientes.
-- =====================================================================

ALTER TABLE archivo DROP CONSTRAINT archivo_proposito_check;
ALTER TABLE archivo ADD CONSTRAINT archivo_proposito_check
    CHECK (proposito IN ('FOTO_ANIMAL', 'FACTURA', 'FOTO_PESO'));

CREATE TABLE estimacion_peso (
    id                 uuid          PRIMARY KEY,
    cliente_id         uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    establecimiento_id uuid          NOT NULL REFERENCES establecimiento (id),
    animal_id          uuid          NOT NULL,
    archivo_id         uuid          NOT NULL REFERENCES archivo (id),
    creado_en          timestamptz   NOT NULL DEFAULT now(),
    creado_por         uuid          REFERENCES usuario (id),
    -- Medidas de la silueta (cm) y peso según la fórmula, antes de calibrar.
    largo_cm           numeric(6,1)  NOT NULL,
    profundidad_cm     numeric(6,1)  NOT NULL,
    perimetro_cm       numeric(6,1)  NOT NULL,
    alto_cm            numeric(6,1),
    peso_formula_kg    numeric(7,2)  NOT NULL CHECK (peso_formula_kg > 0),
    -- Resultado calibrado y su rango.
    peso_kg            numeric(7,2)  NOT NULL,
    peso_min_kg        numeric(7,2)  NOT NULL,
    peso_max_kg        numeric(7,2)  NOT NULL,
    pares_calibracion  integer       NOT NULL DEFAULT 0,
    modelo             varchar(60)   NOT NULL,
    avisos             jsonb         NOT NULL DEFAULT '[]',
    FOREIGN KEY (animal_id, cliente_id) REFERENCES animal (id, cliente_id)
);
CREATE INDEX ix_estimacion_peso_cliente ON estimacion_peso (cliente_id, creado_en DESC);
CREATE INDEX ix_estimacion_peso_animal ON estimacion_peso (animal_id, creado_en DESC);

ALTER TABLE estimacion_peso ENABLE ROW LEVEL SECURITY;
ALTER TABLE estimacion_peso FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON estimacion_peso
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Una estimación es un registro histórico: no se edita ni se borra.
REVOKE UPDATE, DELETE ON estimacion_peso FROM ${appRole};
