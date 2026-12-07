-- =====================================================================
-- V23 — Notas de entrega: documento NO fiscal, numerado por cuenta, que
-- respalda ventas ya registradas (eventos VENTA / VENTA_HUEVOS) mientras no
-- haya máquina fiscal ni imprenta digital (fase 5b). Se anula, nunca se borra.
-- =====================================================================

CREATE TABLE nota_entrega (
    id                  uuid          PRIMARY KEY,
    cliente_id          uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    establecimiento_id  uuid          NOT NULL,
    numero              integer       NOT NULL CHECK (numero > 0),
    fecha               date          NOT NULL,
    contacto_id         uuid          NOT NULL,
    -- Copia del receptor al emitir: la nota impresa no cambia si se edita el contacto.
    receptor_nombre     varchar(200)  NOT NULL,
    receptor_rif        varchar(12),
    receptor_telefono   varchar(30),
    receptor_direccion  varchar(300),
    tasa_bcv            numeric(14,4) CHECK (tasa_bcv > 0),   -- Bs por USD, para mostrar el equivalente
    total_usd           numeric(14,2) NOT NULL CHECK (total_usd >= 0),
    observacion         text,
    estado              varchar(10)   NOT NULL DEFAULT 'EMITIDA' CHECK (estado IN ('EMITIDA', 'ANULADA')),
    motivo_anulacion    text,
    anulada_en          timestamptz,
    usuario_id          uuid,
    creado_en           timestamptz   NOT NULL DEFAULT now(),
    CHECK (estado = 'EMITIDA' OR motivo_anulacion IS NOT NULL),
    UNIQUE (id, cliente_id),
    UNIQUE (cliente_id, numero),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    FOREIGN KEY (contacto_id, cliente_id) REFERENCES contacto (id, cliente_id)
);
CREATE INDEX ix_nota_entrega_cliente_fecha ON nota_entrega (cliente_id, fecha DESC);

-- Una línea por venta. evento_id apunta a evento_animal o evento_lote (hypertables:
-- sin FK); "anulada" acompaña a la nota para que una venta esté en una sola nota vigente.
CREATE TABLE nota_entrega_item (
    id            uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    nota_id       uuid          NOT NULL,
    cliente_id    uuid          NOT NULL,
    linea         smallint      NOT NULL CHECK (linea > 0),
    evento_id     uuid          NOT NULL,
    origen        varchar(10)   NOT NULL CHECK (origen IN ('ANIMAL', 'LOTE', 'HUEVOS')),
    descripcion   varchar(300)  NOT NULL,
    cantidad      integer       NOT NULL CHECK (cantidad > 0),
    peso_kg       numeric(10,2),
    monto_usd     numeric(14,2) NOT NULL CHECK (monto_usd >= 0),
    anulada       boolean       NOT NULL DEFAULT false,
    UNIQUE (nota_id, linea),
    FOREIGN KEY (nota_id, cliente_id) REFERENCES nota_entrega (id, cliente_id)
);
CREATE UNIQUE INDEX ux_nota_entrega_item_evento ON nota_entrega_item (cliente_id, evento_id) WHERE NOT anulada;

ALTER TABLE nota_entrega      ENABLE ROW LEVEL SECURITY;
ALTER TABLE nota_entrega      FORCE  ROW LEVEL SECURITY;
ALTER TABLE nota_entrega_item ENABLE ROW LEVEL SECURITY;
ALTER TABLE nota_entrega_item FORCE  ROW LEVEL SECURITY;
CREATE POLICY aislamiento_cliente ON nota_entrega
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON nota_entrega_item
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Las notas no se borran; las líneas solo cambian "anulada" (al anular la nota).
REVOKE DELETE ON nota_entrega FROM ${appRole};
REVOKE UPDATE, DELETE ON nota_entrega_item FROM ${appRole};
GRANT UPDATE (anulada) ON nota_entrega_item TO ${appRole};
