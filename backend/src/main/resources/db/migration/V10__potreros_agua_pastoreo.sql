-- =====================================================================
-- V10 — Recursos de campo: potreros (polígono PostGIS), fuentes de agua y
-- registro de pastoreo (qué rodeo está en qué potrero y desde cuándo).
-- El estado del potrero (ocupado / en descanso / listo) se calcula al leer
-- desde registro_pastoreo; no se guarda.
-- =====================================================================

CREATE TABLE potrero (
    id                      uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id              uuid          NOT NULL,
    establecimiento_id      uuid          NOT NULL,
    nombre                  varchar(80)   NOT NULL,
    poligono                geometry(Polygon, 4326),
    -- Del polígono (ST_Area sobre geography) o escrita a mano si no hay polígono.
    superficie_ha           numeric(10,2) CHECK (superficie_ha > 0),
    pasto                   varchar(80),                 -- estrella, brachiaria, guinea...
    descanso_objetivo_dias  smallint      NOT NULL DEFAULT 30 CHECK (descanso_objetivo_dias BETWEEN 1 AND 365),
    activo                  boolean       NOT NULL DEFAULT true,
    observacion             text,
    creado_en               timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id),
    UNIQUE (id, establecimiento_id),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    CHECK (poligono IS NULL OR ST_IsValid(poligono))
);
CREATE UNIQUE INDEX ux_potrero_nombre ON potrero (establecimiento_id, lower(nombre));
CREATE INDEX ix_potrero_cliente ON potrero (cliente_id);
CREATE INDEX ix_potrero_poligono ON potrero USING gist (poligono);

-- ---------------------------------------------------------------------
-- Fuente de agua: pozo, jagüey, laguna, río... Opcionalmente dentro de un potrero.
-- ---------------------------------------------------------------------
CREATE TABLE fuente_agua (
    id                  uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id          uuid         NOT NULL,
    establecimiento_id  uuid         NOT NULL,
    potrero_id          uuid,
    nombre              varchar(80)  NOT NULL,
    tipo                varchar(12)  NOT NULL CHECK (tipo IN (
                            'POZO', 'JAGUEY', 'LAGUNA', 'RIO', 'QUEBRADA', 'MANANTIAL', 'TANQUE', 'BEBEDERO')),
    ubicacion           geometry(Point, 4326),
    capacidad_litros    integer      CHECK (capacidad_litros > 0),
    estado              varchar(10)  NOT NULL DEFAULT 'OPERATIVA'
                            CHECK (estado IN ('OPERATIVA', 'BAJA', 'SECA', 'DANADA')),
    estado_desde        timestamptz  NOT NULL DEFAULT now(),
    observacion         text,
    creado_en           timestamptz  NOT NULL DEFAULT now(),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    FOREIGN KEY (potrero_id, establecimiento_id) REFERENCES potrero (id, establecimiento_id)
);
CREATE UNIQUE INDEX ux_fuente_agua_nombre ON fuente_agua (establecimiento_id, lower(nombre));
CREATE INDEX ix_fuente_agua_cliente ON fuente_agua (cliente_id);

-- ---------------------------------------------------------------------
-- Pastoreo: una fila por estadía de un rodeo en un potrero.
-- salida NULL = el rodeo sigue ahí. Mover el rodeo cierra la estadía abierta
-- y abre otra con la misma fecha. Una estadía mal cargada se anula (no se borra).
-- ---------------------------------------------------------------------
CREATE TABLE registro_pastoreo (
    id                  uuid         PRIMARY KEY,          -- lo genera la app (idempotencia sin señal)
    cliente_id          uuid         NOT NULL,
    establecimiento_id  uuid         NOT NULL,
    potrero_id          uuid         NOT NULL,
    rodeo_id            uuid         NOT NULL,
    entrada             timestamptz  NOT NULL,
    salida              timestamptz,
    cabezas             integer      NOT NULL CHECK (cabezas >= 0),   -- al entrar
    observacion         text,
    anulado             boolean      NOT NULL DEFAULT false,
    motivo_anulacion    text,
    usuario_id          uuid,
    registrado_en       timestamptz  NOT NULL DEFAULT now(),
    CHECK (salida IS NULL OR salida >= entrada),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    FOREIGN KEY (potrero_id, establecimiento_id) REFERENCES potrero (id, establecimiento_id),
    FOREIGN KEY (rodeo_id, establecimiento_id) REFERENCES rodeo (id, establecimiento_id)
);
-- Un rodeo está en un solo potrero a la vez.
CREATE UNIQUE INDEX ux_pastoreo_rodeo_abierto ON registro_pastoreo (rodeo_id)
    WHERE salida IS NULL AND NOT anulado;
CREATE INDEX ix_pastoreo_potrero ON registro_pastoreo (potrero_id, entrada DESC);
CREATE INDEX ix_pastoreo_establecimiento ON registro_pastoreo (establecimiento_id, entrada DESC);

ALTER TABLE potrero           ENABLE ROW LEVEL SECURITY;
ALTER TABLE potrero           FORCE  ROW LEVEL SECURITY;
ALTER TABLE fuente_agua       ENABLE ROW LEVEL SECURITY;
ALTER TABLE fuente_agua       FORCE  ROW LEVEL SECURITY;
ALTER TABLE registro_pastoreo ENABLE ROW LEVEL SECURITY;
ALTER TABLE registro_pastoreo FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON potrero
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON fuente_agua
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON registro_pastoreo
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Se dan de baja (activo / anulado), no se borran.
REVOKE DELETE ON potrero, fuente_agua, registro_pastoreo FROM ${appRole};
