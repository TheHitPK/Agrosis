-- =====================================================================
-- V5 — Archivos (fotos, y luego facturas escaneadas) y foto del animal.
-- Los bytes viven en el almacén de archivos (disco local en v1); la BD
-- guarda solo los metadatos y la clave para encontrarlos.
-- =====================================================================

CREATE TABLE archivo (
    id                 uuid          PRIMARY KEY,
    cliente_id         uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    -- NULL = del cliente en general (p. ej. una factura sin finca).
    establecimiento_id uuid          REFERENCES establecimiento (id),
    proposito          varchar(20)   NOT NULL CHECK (proposito IN ('FOTO_ANIMAL', 'FACTURA')),
    tipo_contenido     varchar(60)   NOT NULL,
    tamano_bytes       integer       NOT NULL CHECK (tamano_bytes > 0),
    sha256             varchar(64)   NOT NULL,
    clave              varchar(200)  NOT NULL UNIQUE,
    -- Versión reducida para listados (JPEG); NULL si no se pudo generar.
    clave_miniatura    varchar(200),
    creado_en          timestamptz   NOT NULL DEFAULT now(),
    creado_por         uuid          REFERENCES usuario (id)
);
CREATE INDEX ix_archivo_cliente ON archivo (cliente_id, creado_en DESC);

ALTER TABLE archivo ENABLE ROW LEVEL SECURITY;
ALTER TABLE archivo FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON archivo
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Un archivo no se edita: si cambia la foto se sube otro.
REVOKE UPDATE ON archivo FROM ${appRole};

-- Foto actual del animal (las anteriores quedan en archivo, sin referencia).
ALTER TABLE animal ADD COLUMN foto_id uuid REFERENCES archivo (id);
