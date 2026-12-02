-- =====================================================================
-- V1 — Fase 1: multi-tenant (cliente), usuarios, establecimientos y RLS
-- Se ejecuta con el rol dueño (superusuario o rol con BYPASSRLS).
-- La aplicación se conecta con ${appRole}, que NO tiene BYPASSRLS.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- ---------------------------------------------------------------------
-- Rol de aplicación (sujeto a RLS)
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${appRole}') THEN
        EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L NOSUPERUSER NOBYPASSRLS', '${appRole}', '${appPassword}');
    END IF;
END $$;

-- Cliente (tenant) activo de la transacción. Lo fija la aplicación con
-- set_config('app.current_cliente_id', '<uuid>', true)  (equivale a SET LOCAL).
-- Sin valor => NULL => ninguna política deja pasar filas.
CREATE FUNCTION app_cliente_actual() RETURNS uuid
    LANGUAGE sql STABLE
AS $$ SELECT NULLIF(current_setting('app.current_cliente_id', true), '')::uuid $$;

-- ---------------------------------------------------------------------
-- tenant
-- ---------------------------------------------------------------------
CREATE TABLE cliente (
    id          uuid         PRIMARY KEY,
    nombre      varchar(200) NOT NULL,
    rif         varchar(12)  UNIQUE,            -- ej. J-12345678-9 / V-12345678-0
    tipo        varchar(20)  NOT NULL CHECK (tipo IN ('PRODUCTOR', 'GESTOR')),
    activo      boolean      NOT NULL DEFAULT true,
    creado_en   timestamptz  NOT NULL DEFAULT now()
);

CREATE TABLE usuario (
    id             uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id     uuid         NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    email          varchar(254) NOT NULL,
    nombre         varchar(200) NOT NULL,
    password_hash  varchar(255) NOT NULL,
    rol            varchar(20)  NOT NULL CHECK (rol IN ('ADMIN', 'GERENTE', 'OPERADOR', 'CONSULTA')),
    activo         boolean      NOT NULL DEFAULT true,
    creado_en      timestamptz  NOT NULL DEFAULT now()
);
-- El email identifica al usuario en el login, por eso es único global (no por cliente).
CREATE UNIQUE INDEX ux_usuario_email ON usuario (lower(email));
CREATE INDEX ix_usuario_cliente ON usuario (cliente_id);

-- ---------------------------------------------------------------------
-- establecimiento
-- ---------------------------------------------------------------------
CREATE TABLE tipo_bioma (
    id      smallint     PRIMARY KEY,
    codigo  varchar(40)  NOT NULL UNIQUE,
    nombre  varchar(100) NOT NULL
);

INSERT INTO tipo_bioma (id, codigo, nombre) VALUES
    (1, 'SABANA_LLANERA',   'Sabana llanera'),
    (2, 'BOSQUE_SECO',      'Bosque seco tropical'),
    (3, 'BOSQUE_HUMEDO',    'Bosque húmedo tropical'),
    (4, 'PIEDEMONTE',       'Piedemonte'),
    (5, 'ANDINO',           'Zona andina'),
    (6, 'COSTERO_SEMIARIDO','Costero / semiárido'),
    (7, 'SUR_DEL_LAGO',     'Sur del Lago de Maracaibo');

CREATE TABLE establecimiento (
    id              uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id      uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    nombre          varchar(200)  NOT NULL,
    tipo_bioma_id   smallint      REFERENCES tipo_bioma (id),
    estado          varchar(60),                   -- estado (entidad federal) de Venezuela
    municipio       varchar(100),
    superficie_ha   numeric(12,2) CHECK (superficie_ha IS NULL OR superficie_ha >= 0),
    ubicacion       geometry(Point, 4326),
    codigo_runsai   varchar(40),
    activo          boolean       NOT NULL DEFAULT true,
    creado_en       timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id)                          -- destino de FKs compuestas
);
CREATE INDEX ix_establecimiento_cliente ON establecimiento (cliente_id);
CREATE INDEX ix_establecimiento_ubicacion ON establecimiento USING GIST (ubicacion);

-- Qué establecimientos puede ver/operar cada usuario (ADMIN/GERENTE ven todos).
CREATE TABLE usuario_establecimiento (
    usuario_id          uuid        NOT NULL REFERENCES usuario (id) ON DELETE CASCADE,
    establecimiento_id  uuid        NOT NULL,
    cliente_id          uuid        NOT NULL,
    asignado_en         timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (usuario_id, establecimiento_id),
    -- Garantiza que el establecimiento pertenezca al mismo cliente.
    FOREIGN KEY (establecimiento_id, cliente_id)
        REFERENCES establecimiento (id, cliente_id) ON DELETE CASCADE
);
CREATE INDEX ix_usuario_establecimiento_cliente ON usuario_establecimiento (cliente_id);

-- ---------------------------------------------------------------------
-- Row-Level Security (última línea de defensa)
-- ---------------------------------------------------------------------
ALTER TABLE cliente                 ENABLE ROW LEVEL SECURITY;
ALTER TABLE cliente                 FORCE  ROW LEVEL SECURITY;
ALTER TABLE usuario                 ENABLE ROW LEVEL SECURITY;
ALTER TABLE usuario                 FORCE  ROW LEVEL SECURITY;
ALTER TABLE establecimiento         ENABLE ROW LEVEL SECURITY;
ALTER TABLE establecimiento         FORCE  ROW LEVEL SECURITY;
ALTER TABLE usuario_establecimiento ENABLE ROW LEVEL SECURITY;
ALTER TABLE usuario_establecimiento FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON cliente
    USING (id = app_cliente_actual()) WITH CHECK (id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON usuario
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON establecimiento
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON usuario_establecimiento
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- ---------------------------------------------------------------------
-- Login: antes de autenticar no hay cliente activo, así que la búsqueda
-- por email pasa por una función SECURITY DEFINER acotada (solo devuelve
-- lo necesario para verificar la contraseña).
-- ---------------------------------------------------------------------
CREATE FUNCTION auth_buscar_usuario(p_email text)
    RETURNS TABLE (id uuid, cliente_id uuid, cliente_nombre varchar, email varchar, nombre varchar,
                   rol varchar, password_hash varchar, activo boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
AS $$
    SELECT u.id, u.cliente_id, c.nombre, u.email, u.nombre, u.rol, u.password_hash, (u.activo AND c.activo)
    FROM usuario u
    JOIN cliente c ON c.id = u.cliente_id
    WHERE lower(u.email) = lower(p_email)
$$;
REVOKE ALL ON FUNCTION auth_buscar_usuario(text) FROM PUBLIC;

-- ---------------------------------------------------------------------
-- Permisos del rol de aplicación
-- ---------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO ${appRole};
GRANT SELECT, INSERT, UPDATE, DELETE ON cliente, usuario, establecimiento, usuario_establecimiento TO ${appRole};
GRANT SELECT ON tipo_bioma TO ${appRole};
GRANT EXECUTE ON FUNCTION app_cliente_actual() TO ${appRole};
GRANT EXECUTE ON FUNCTION auth_buscar_usuario(text) TO ${appRole};
-- Tablas futuras creadas por el rol de migraciones quedan accesibles (RLS aparte).
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO ${appRole};
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO ${appRole};
