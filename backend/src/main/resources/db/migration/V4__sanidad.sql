-- =====================================================================
-- V4 — Sanidad: eventos sanitarios en evento_animal, catálogo de
-- productos por cliente y proyección de salud en animal.
-- =====================================================================

-- Nuevos tipos de evento (la tabla es hypertable: el cambio se propaga a los chunks).
ALTER TABLE evento_animal DROP CONSTRAINT evento_animal_tipo_check;
ALTER TABLE evento_animal ADD CONSTRAINT evento_animal_tipo_check CHECK (tipo IN (
    'NACIMIENTO', 'INGRESO', 'PESADA', 'SERVICIO', 'DIAGNOSTICO_PRENEZ', 'PARTO', 'DESTETE',
    'CAMBIO_RODEO', 'VENTA', 'MUERTE', 'OBSERVACION', 'ANULACION',
    'VACUNACION', 'DESPARASITACION', 'TRATAMIENTO', 'REVISION'));

-- Para la agenda sanitaria (próximas dosis) y las estadísticas de toros.
CREATE INDEX ix_evento_animal_sanitario ON evento_animal (establecimiento_id, fecha DESC)
    WHERE tipo IN ('VACUNACION', 'DESPARASITACION', 'TRATAMIENTO');
CREATE INDEX ix_evento_animal_toro ON evento_animal ((datos ->> 'toroId')) WHERE tipo = 'SERVICIO';

-- ---------------------------------------------------------------------
-- Catálogo de productos sanitarios del cliente
-- ---------------------------------------------------------------------
CREATE TABLE producto_sanitario (
    id                 uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id         uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    nombre             varchar(120)  NOT NULL,
    tipo               varchar(20)   NOT NULL CHECK (tipo IN (
                           'VACUNA', 'ANTIPARASITARIO', 'ANTIBIOTICO', 'ANTIINFLAMATORIO', 'VITAMINA', 'HORMONA', 'OTRO')),
    principio_activo   varchar(120),
    unidad             varchar(10)   NOT NULL DEFAULT 'ml' CHECK (unidad IN ('ml', 'dosis', 'g', 'tableta')),
    retiro_carne_dias  smallint      NOT NULL DEFAULT 0 CHECK (retiro_carne_dias BETWEEN 0 AND 365),
    retiro_leche_dias  smallint      NOT NULL DEFAULT 0 CHECK (retiro_leche_dias BETWEEN 0 AND 365),
    costo_unidad_usd   numeric(10,4) CHECK (costo_unidad_usd >= 0),
    activo             boolean       NOT NULL DEFAULT true,
    creado_en          timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id)
);
CREATE UNIQUE INDEX ux_producto_sanitario_nombre ON producto_sanitario (cliente_id, lower(nombre));

ALTER TABLE producto_sanitario ENABLE ROW LEVEL SECURITY;
ALTER TABLE producto_sanitario FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON producto_sanitario
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- ---------------------------------------------------------------------
-- Proyección de salud en animal (la recalcula ProyeccionAnimal)
-- ---------------------------------------------------------------------
ALTER TABLE animal
    ADD COLUMN retiro_carne_hasta    date,
    ADD COLUMN retiro_leche_hasta    date,
    ADD COLUMN condicion_corporal    numeric(2,1) CHECK (condicion_corporal BETWEEN 1 AND 5),
    ADD COLUMN apetito               varchar(10)  CHECK (apetito IN ('NORMAL', 'BAJO', 'NO_COME')),
    ADD COLUMN fecha_ultima_revision timestamptz;

CREATE INDEX ix_animal_padre ON animal (padre_id);
