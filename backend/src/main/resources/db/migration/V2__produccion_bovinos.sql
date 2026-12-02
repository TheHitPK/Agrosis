-- =====================================================================
-- V2 — Producción (manejo individual): especie, raza, rodeo, animal y
-- evento_animal (hypertable TimescaleDB, inmutable).
-- El manejo por lote (lote / evento_lote) llega en una migración aparte.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Catálogos
-- ---------------------------------------------------------------------
CREATE TABLE especie (
    id                 smallint    PRIMARY KEY,
    codigo             varchar(30) NOT NULL UNIQUE,
    nombre             varchar(60) NOT NULL,
    manejo_individual  boolean     NOT NULL,   -- animal + evento_animal
    manejo_lote        boolean     NOT NULL    -- lote + evento_lote
);

INSERT INTO especie (id, codigo, nombre, manejo_individual, manejo_lote) VALUES
    (1, 'BOVINO',       'Bovino',           true,  false),
    (2, 'PORCINO',      'Porcino',          true,  true),   -- reproductoras individual, levante/engorde por lote
    (3, 'CAPRINO',      'Caprino',          true,  false),
    (4, 'OVINO',        'Ovino',            true,  false),
    (5, 'AVE_POSTURA',  'Gallina ponedora', false, true),
    (6, 'AVE_ENGORDE',  'Pollo de engorde', false, true),
    (7, 'PATO_ENGORDE', 'Pato de engorde',  false, true),
    (8, 'PATO_PONEDOR', 'Pato ponedor',     false, true);

-- cliente_id NULL = raza del catálogo global; con valor = raza propia del cliente.
CREATE TABLE raza (
    id          serial      PRIMARY KEY,
    especie_id  smallint    NOT NULL REFERENCES especie (id),
    cliente_id  uuid        REFERENCES cliente (id) ON DELETE CASCADE,
    nombre      varchar(80) NOT NULL
);
CREATE UNIQUE INDEX ux_raza_nombre
    ON raza (especie_id, coalesce(cliente_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(nombre));

INSERT INTO raza (especie_id, nombre) VALUES
    (1, 'Brahman'), (1, 'Nelore'), (1, 'Gyr'), (1, 'Guzerat'), (1, 'Carora'),
    (1, 'Holstein'), (1, 'Pardo Suizo'), (1, 'Simmental'), (1, 'Simbrah'), (1, 'Brangus'),
    (1, 'Senepol'), (1, 'Romosinuano'), (1, 'Criollo Limonero'), (1, 'Girolando'),
    (1, 'Mestizo / cruce');

-- ---------------------------------------------------------------------
-- Rodeo: grupo de manejo dentro de un establecimiento
-- ---------------------------------------------------------------------
CREATE TABLE rodeo (
    id                  uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id          uuid         NOT NULL,
    establecimiento_id  uuid         NOT NULL,
    especie_id          smallint     NOT NULL REFERENCES especie (id),
    nombre              varchar(100) NOT NULL,
    proposito           varchar(20)  NOT NULL
        CHECK (proposito IN ('CRIA', 'LEVANTE', 'CEBA', 'LECHERIA', 'DOBLE_PROPOSITO', 'REPRODUCTORES')),
    activo              boolean      NOT NULL DEFAULT true,
    creado_en           timestamptz  NOT NULL DEFAULT now(),
    UNIQUE (id, establecimiento_id),
    FOREIGN KEY (establecimiento_id, cliente_id)
        REFERENCES establecimiento (id, cliente_id) ON DELETE CASCADE
);
CREATE UNIQUE INDEX ux_rodeo_nombre ON rodeo (establecimiento_id, lower(nombre));
CREATE INDEX ix_rodeo_cliente ON rodeo (cliente_id);

-- ---------------------------------------------------------------------
-- Animal (manejo individual)
-- ---------------------------------------------------------------------
CREATE TABLE animal (
    id                  uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id          uuid        NOT NULL,
    establecimiento_id  uuid        NOT NULL,
    especie_id          smallint    NOT NULL REFERENCES especie (id),
    raza_id             integer     REFERENCES raza (id),
    identificacion      varchar(40) NOT NULL,          -- arete / caravana / tatuaje
    nombre              varchar(80),
    sexo                char(1)     NOT NULL CHECK (sexo IN ('M', 'H')),
    fecha_nacimiento    date,
    madre_id            uuid        REFERENCES animal (id) ON DELETE SET NULL,
    padre_id            uuid        REFERENCES animal (id) ON DELETE SET NULL,
    origen              varchar(20) NOT NULL CHECK (origen IN ('NACIMIENTO', 'COMPRA', 'INVENTARIO_INICIAL')),
    qr_token            uuid        NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    creado_en           timestamptz NOT NULL DEFAULT now(),

    -- Proyección derivada de evento_animal. La recalcula ProyeccionAnimal a partir
    -- del historial completo; la API nunca expone escritura directa de estas columnas.
    rodeo_id             uuid,
    estado               varchar(12)  NOT NULL DEFAULT 'ACTIVO' CHECK (estado IN ('ACTIVO', 'VENDIDO', 'MUERTO')),
    fecha_baja           timestamptz,
    peso_actual_kg       numeric(7,2),
    fecha_ultimo_peso    timestamptz,
    estado_reproductivo  varchar(10)  CHECK (estado_reproductivo IN ('VACIA', 'SERVIDA', 'PRENADA')),
    numero_partos        smallint     NOT NULL DEFAULT 0,
    fecha_ultimo_parto   timestamptz,
    destetado            boolean      NOT NULL DEFAULT false,

    UNIQUE (id, cliente_id),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    -- El rodeo debe ser del mismo establecimiento (NULL = sin rodeo).
    FOREIGN KEY (rodeo_id, establecimiento_id) REFERENCES rodeo (id, establecimiento_id)
);
CREATE UNIQUE INDEX ux_animal_identificacion ON animal (establecimiento_id, especie_id, upper(identificacion));
CREATE INDEX ix_animal_cliente ON animal (cliente_id);
CREATE INDEX ix_animal_establecimiento_estado ON animal (establecimiento_id, estado);
CREATE INDEX ix_animal_madre ON animal (madre_id);

-- ---------------------------------------------------------------------
-- Evento de animal: inmutable, hypertable particionada por fecha.
-- PK (id, fecha): TimescaleDB exige que los índices únicos incluyan la
-- columna de partición. El cliente (app offline) puede generar el id para
-- que los reintentos de sincronización sean idempotentes.
-- ---------------------------------------------------------------------
CREATE TABLE evento_animal (
    id                  uuid         NOT NULL DEFAULT gen_random_uuid(),
    fecha               timestamptz  NOT NULL,
    animal_id           uuid         NOT NULL,
    cliente_id          uuid         NOT NULL,
    establecimiento_id  uuid         NOT NULL,
    tipo                varchar(20)  NOT NULL CHECK (tipo IN (
                            'NACIMIENTO', 'INGRESO', 'PESADA', 'SERVICIO', 'DIAGNOSTICO_PRENEZ',
                            'PARTO', 'DESTETE', 'CAMBIO_RODEO', 'VENTA', 'MUERTE',
                            'OBSERVACION', 'ANULACION')),
    peso_kg             numeric(7,2) CHECK (peso_kg > 0),      -- tipado: alimenta series de peso / IA
    datos               jsonb        NOT NULL DEFAULT '{}'::jsonb,
    observacion         text,
    usuario_id          uuid,                                    -- sin FK: la trazabilidad sobrevive al usuario
    sincronizado        boolean      NOT NULL DEFAULT true,
    registrado_en       timestamptz  NOT NULL DEFAULT now(),
    PRIMARY KEY (id, fecha),
    FOREIGN KEY (animal_id, cliente_id) REFERENCES animal (id, cliente_id)
);
SELECT create_hypertable('evento_animal', by_range('fecha', INTERVAL '3 months'));
CREATE INDEX ix_evento_animal_animal ON evento_animal (animal_id, fecha DESC);
CREATE INDEX ix_evento_animal_establecimiento ON evento_animal (establecimiento_id, tipo, fecha DESC);

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
ALTER TABLE raza          ENABLE ROW LEVEL SECURITY;
ALTER TABLE raza          FORCE  ROW LEVEL SECURITY;
ALTER TABLE rodeo         ENABLE ROW LEVEL SECURITY;
ALTER TABLE rodeo         FORCE  ROW LEVEL SECURITY;
ALTER TABLE animal        ENABLE ROW LEVEL SECURITY;
ALTER TABLE animal        FORCE  ROW LEVEL SECURITY;
ALTER TABLE evento_animal ENABLE ROW LEVEL SECURITY;
ALTER TABLE evento_animal FORCE  ROW LEVEL SECURITY;

-- Razas: se ven las globales y las propias; solo se crean propias.
CREATE POLICY aislamiento_cliente ON raza
    USING (cliente_id IS NULL OR cliente_id = app_cliente_actual())
    WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON rodeo
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON animal
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON evento_animal
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- ---------------------------------------------------------------------
-- Permisos: los default privileges de V1 ya otorgaron CRUD; se recortan.
-- ---------------------------------------------------------------------
REVOKE INSERT, UPDATE, DELETE ON especie FROM ${appRole};
-- Eventos inmutables a nivel de base de datos: solo lectura e inserción.
REVOKE UPDATE, DELETE ON evento_animal FROM ${appRole};
