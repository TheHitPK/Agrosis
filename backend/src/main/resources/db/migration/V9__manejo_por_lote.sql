-- =====================================================================
-- V9 — Manejo por lote: porcinos de levante/engorde, aves y patos.
-- lote (con columnas de proyección) + evento_lote (hypertable, inmutable).
-- Mismo modelo que animal/evento_animal: el estado del lote se deriva del
-- historial completo y las correcciones son eventos ANULACION.
-- =====================================================================

CREATE TABLE lote (
    id                  uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id          uuid         NOT NULL,
    establecimiento_id  uuid         NOT NULL,
    especie_id          smallint     NOT NULL REFERENCES especie (id),
    raza_id             integer      REFERENCES raza (id),
    codigo              varchar(40)  NOT NULL,           -- "Galpón 2 · L-14"
    proposito           varchar(10)  NOT NULL CHECK (proposito IN ('ENGORDE', 'LEVANTE', 'POSTURA')),
    ubicacion           varchar(80),                      -- galpón, corral, jaula
    fecha_ingreso       timestamptz  NOT NULL,
    edad_ingreso_dias   smallint     NOT NULL DEFAULT 0 CHECK (edad_ingreso_dias >= 0),
    creado_en           timestamptz  NOT NULL DEFAULT now(),

    -- Proyección derivada de evento_lote (la recalcula ProyeccionLote).
    estado              varchar(10)  NOT NULL DEFAULT 'ACTIVO' CHECK (estado IN ('ACTIVO', 'CERRADO')),
    fecha_cierre        timestamptz,
    cantidad_inicial    integer      NOT NULL DEFAULT 0,
    cantidad_actual     integer      NOT NULL DEFAULT 0 CHECK (cantidad_actual >= 0),
    muertes             integer      NOT NULL DEFAULT 0,
    descartes           integer      NOT NULL DEFAULT 0,
    vendidos            integer      NOT NULL DEFAULT 0,
    peso_promedio_kg    numeric(9,3),
    fecha_ultimo_peso   timestamptz,
    alimento_kg         numeric(12,2) NOT NULL DEFAULT 0,
    huevos              bigint       NOT NULL DEFAULT 0,
    retiro_carne_hasta  date,

    UNIQUE (id, cliente_id),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id)
);
CREATE UNIQUE INDEX ux_lote_codigo ON lote (establecimiento_id, upper(codigo));
CREATE INDEX ix_lote_cliente ON lote (cliente_id);
CREATE INDEX ix_lote_establecimiento_estado ON lote (establecimiento_id, estado);

-- ---------------------------------------------------------------------
-- Evento de lote. Significado de las columnas tipadas según el tipo:
--   cantidad: animales que entran/salen (INGRESO, MORTALIDAD, DESCARTE, VENTA),
--             huevos (PRODUCCION_HUEVOS) o tamaño de la muestra (PESADA).
--   kg:       peso promedio por animal (INGRESO, PESADA), alimento consumido
--             (ALIMENTO) o peso total vendido (VENTA).
-- ---------------------------------------------------------------------
CREATE TABLE evento_lote (
    id                  uuid          NOT NULL DEFAULT gen_random_uuid(),
    fecha               timestamptz   NOT NULL,
    lote_id             uuid          NOT NULL,
    cliente_id          uuid          NOT NULL,
    establecimiento_id  uuid          NOT NULL,
    tipo                varchar(20)   NOT NULL CHECK (tipo IN (
                            'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
                            'PRODUCCION_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION')),
    cantidad            integer       CHECK (cantidad > 0),
    kg                  numeric(12,3) CHECK (kg > 0),
    datos               jsonb         NOT NULL DEFAULT '{}'::jsonb,
    observacion         text,
    usuario_id          uuid,
    sincronizado        boolean       NOT NULL DEFAULT true,
    registrado_en       timestamptz   NOT NULL DEFAULT now(),
    PRIMARY KEY (id, fecha),
    FOREIGN KEY (lote_id, cliente_id) REFERENCES lote (id, cliente_id)
);
SELECT create_hypertable('evento_lote', by_range('fecha', INTERVAL '3 months'));
CREATE INDEX ix_evento_lote_lote ON evento_lote (lote_id, fecha DESC);
CREATE INDEX ix_evento_lote_establecimiento ON evento_lote (establecimiento_id, tipo, fecha DESC);

ALTER TABLE lote        ENABLE ROW LEVEL SECURITY;
ALTER TABLE lote        FORCE  ROW LEVEL SECURITY;
ALTER TABLE evento_lote ENABLE ROW LEVEL SECURITY;
ALTER TABLE evento_lote FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON lote
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON evento_lote
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

REVOKE DELETE ON lote FROM ${appRole};
REVOKE UPDATE, DELETE ON evento_lote FROM ${appRole};
