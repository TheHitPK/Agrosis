-- =====================================================================
-- V11 — Activos: maquinaria, vehículos y equipos con su bitácora (uso,
-- combustible, mantenimiento, fallas), y alquileres tomados o dados
-- (maquinaria, potreros, pastaje) con sus cargos y pagos.
-- Estado, lectura actual, próximo servicio y saldos se calculan al leer.
-- =====================================================================

CREATE TABLE activo (
    id                  uuid          PRIMARY KEY,
    cliente_id          uuid          NOT NULL,
    establecimiento_id  uuid          NOT NULL,
    nombre              varchar(80)   NOT NULL,
    tipo                varchar(16)   NOT NULL CHECK (tipo IN (
                            'TRACTOR', 'IMPLEMENTO', 'VEHICULO', 'MOTO', 'BOMBA', 'PLANTA_ELECTRICA',
                            'ORDENADORA', 'EQUIPO', 'INSTALACION', 'OTRO')),
    marca               varchar(60),
    modelo              varchar(60),
    serial              varchar(60),                   -- serial o placa
    anio                smallint      CHECK (anio BETWEEN 1900 AND 2100),
    fecha_adquisicion   date,
    valor_usd           numeric(14,2) CHECK (valor_usd >= 0),
    -- Horómetro (HORAS), odómetro (KM) o sin medidor.
    medidor             varchar(7)    NOT NULL DEFAULT 'NINGUNO' CHECK (medidor IN ('HORAS', 'KM', 'NINGUNO')),
    lectura_inicial     numeric(10,1) NOT NULL DEFAULT 0 CHECK (lectura_inicial >= 0),
    -- Plan de servicio: cada tantas horas/km y/o cada tantos días (lo que llegue primero).
    servicio_cada       numeric(10,1) CHECK (servicio_cada > 0),
    servicio_cada_dias  smallint      CHECK (servicio_cada_dias BETWEEN 1 AND 3650),
    activo              boolean       NOT NULL DEFAULT true,
    observacion         text,
    creado_en           timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id),
    UNIQUE (id, establecimiento_id),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id)
);
CREATE UNIQUE INDEX ux_activo_nombre ON activo (establecimiento_id, lower(nombre));
CREATE INDEX ix_activo_cliente ON activo (cliente_id);

-- ---------------------------------------------------------------------
-- Bitácora del activo. El id lo genera la app (se registra sin señal).
-- Un registro mal cargado se anula, no se borra ni se edita.
-- ---------------------------------------------------------------------
CREATE TABLE registro_activo (
    id                uuid          PRIMARY KEY,
    cliente_id        uuid          NOT NULL,
    activo_id         uuid          NOT NULL,
    fecha             timestamptz   NOT NULL,
    tipo              varchar(13)   NOT NULL CHECK (tipo IN ('USO', 'COMBUSTIBLE', 'MANTENIMIENTO', 'FALLA', 'REPARACION')),
    lectura           numeric(10,1) CHECK (lectura >= 0),     -- horómetro/odómetro en ese momento
    litros            numeric(8,1)  CHECK (litros > 0),
    descripcion       text,
    anulado           boolean       NOT NULL DEFAULT false,
    motivo_anulacion  text,
    usuario_id        uuid,
    registrado_en     timestamptz   NOT NULL DEFAULT now(),
    FOREIGN KEY (activo_id, cliente_id) REFERENCES activo (id, cliente_id),
    CHECK (tipo <> 'COMBUSTIBLE' OR litros IS NOT NULL)
);
CREATE INDEX ix_registro_activo ON registro_activo (activo_id, fecha DESC);
CREATE INDEX ix_registro_activo_cliente ON registro_activo (cliente_id);

-- ---------------------------------------------------------------------
-- Alquiler: TOMADO = la finca alquila algo de otro (gasto);
-- DADO = la finca alquila lo suyo o recibe ganado a pastaje (ingreso).
-- Lo devengado se calcula: por DIA o MES desde el inicio (× cantidad: cabezas,
-- hectáreas, unidades); FIJO una vez; por HORA o HECTAREA según los cargos.
-- ---------------------------------------------------------------------
CREATE TABLE alquiler (
    id                  uuid          PRIMARY KEY,
    cliente_id          uuid          NOT NULL,
    establecimiento_id  uuid          NOT NULL,
    sentido             varchar(7)    NOT NULL CHECK (sentido IN ('TOMADO', 'DADO')),
    objeto              varchar(11)   NOT NULL CHECK (objeto IN (
                            'MAQUINARIA', 'POTRERO', 'PASTAJE', 'TIERRA', 'INSTALACION', 'OTRO')),
    activo_id           uuid,                          -- solo DADO: el activo propio que se alquila
    potrero_id          uuid,                          -- solo DADO: el potrero propio
    contacto_id         uuid          NOT NULL,        -- la contraparte
    descripcion         varchar(200)  NOT NULL,
    modalidad           varchar(8)    NOT NULL CHECK (modalidad IN ('DIA', 'MES', 'HORA', 'HECTAREA', 'FIJO')),
    tarifa_usd          numeric(12,2) NOT NULL CHECK (tarifa_usd >= 0),
    cantidad            numeric(10,2) NOT NULL DEFAULT 1 CHECK (cantidad > 0),
    inicio              date          NOT NULL,
    fin                 date,                          -- último día incluido; NULL = sin fecha de fin
    observacion         text,
    anulado             boolean       NOT NULL DEFAULT false,
    motivo_anulacion    text,
    usuario_id          uuid,
    creado_en           timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id),
    CHECK (fin IS NULL OR fin >= inicio),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    FOREIGN KEY (contacto_id, cliente_id) REFERENCES contacto (id, cliente_id),
    FOREIGN KEY (activo_id, establecimiento_id) REFERENCES activo (id, establecimiento_id),
    FOREIGN KEY (potrero_id, establecimiento_id) REFERENCES potrero (id, establecimiento_id)
);
CREATE INDEX ix_alquiler_establecimiento ON alquiler (establecimiento_id, inicio DESC);
CREATE INDEX ix_alquiler_cliente ON alquiler (cliente_id);

-- Cargos (trabajo hecho, extras) y pagos (cobrados o pagados) de un alquiler.
CREATE TABLE movimiento_alquiler (
    id                uuid          PRIMARY KEY,
    cliente_id        uuid          NOT NULL,
    alquiler_id       uuid          NOT NULL,
    fecha             date          NOT NULL,
    tipo              varchar(5)    NOT NULL CHECK (tipo IN ('CARGO', 'PAGO')),
    cantidad          numeric(10,2) CHECK (cantidad > 0),   -- horas o hectáreas del cargo
    monto_usd         numeric(14,2) NOT NULL CHECK (monto_usd > 0),
    referencia        varchar(60),
    observacion       text,
    anulado           boolean       NOT NULL DEFAULT false,
    motivo_anulacion  text,
    usuario_id        uuid,
    registrado_en     timestamptz   NOT NULL DEFAULT now(),
    FOREIGN KEY (alquiler_id, cliente_id) REFERENCES alquiler (id, cliente_id)
);
CREATE INDEX ix_movimiento_alquiler ON movimiento_alquiler (alquiler_id, fecha DESC);

ALTER TABLE activo              ENABLE ROW LEVEL SECURITY;
ALTER TABLE activo              FORCE  ROW LEVEL SECURITY;
ALTER TABLE registro_activo     ENABLE ROW LEVEL SECURITY;
ALTER TABLE registro_activo     FORCE  ROW LEVEL SECURITY;
ALTER TABLE alquiler            ENABLE ROW LEVEL SECURITY;
ALTER TABLE alquiler            FORCE  ROW LEVEL SECURITY;
ALTER TABLE movimiento_alquiler ENABLE ROW LEVEL SECURITY;
ALTER TABLE movimiento_alquiler FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON activo
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON registro_activo
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON alquiler
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON movimiento_alquiler
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Se dan de baja o se anulan; nunca se borran.
REVOKE DELETE ON activo, registro_activo, alquiler, movimiento_alquiler FROM ${appRole};
