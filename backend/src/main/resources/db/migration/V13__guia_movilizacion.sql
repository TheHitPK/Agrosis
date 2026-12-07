-- =====================================================================
-- V13 — Guías de movilización (SIGMAV, INSAI). La guía se tramita en
-- SIGMAV y aquí se registra con su número, los animales o lotes que
-- ampara, el destino y los certificados. La venta (evento VENTA) se
-- enlaza con datos.guiaId. Estado (vigente, vencida, usada) al leer.
-- =====================================================================

CREATE TABLE guia_movilizacion (
    id                  uuid          PRIMARY KEY,           -- lo genera la app (se registra sin señal)
    cliente_id          uuid          NOT NULL,
    establecimiento_id  uuid          NOT NULL,              -- origen
    numero              varchar(40)   NOT NULL,              -- número de la guía en SIGMAV
    motivo              varchar(9)    NOT NULL CHECK (motivo IN ('VENTA', 'TRASLADO', 'BENEFICIO', 'FERIA', 'OTRO')),
    emitida             date          NOT NULL,
    vence               date          NOT NULL,
    destino             varchar(200)  NOT NULL,              -- finca, matadero, feria o comprador
    destino_rif         varchar(12),
    destino_ubicacion   varchar(200),                        -- municipio y estado
    transportista       varchar(120),
    placa               varchar(15),
    -- [{"tipo": "BRUCELOSIS"|"TUBERCULOSIS"|"OTRO", "numero": "...", "fecha": "aaaa-mm-dd"}]
    certificados        jsonb         NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(certificados) = 'array'),
    documento_id        uuid          REFERENCES archivo (id),   -- foto o PDF de la guía
    observacion         text,
    anulada             boolean       NOT NULL DEFAULT false,
    motivo_anulacion    text,
    usuario_id          uuid,
    creado_en           timestamptz   NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id),
    CHECK (vence >= emitida),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id)
);
-- El mismo número no se carga dos veces mientras la guía esté vigente.
CREATE UNIQUE INDEX ux_guia_numero ON guia_movilizacion (cliente_id, upper(numero)) WHERE NOT anulada;
CREATE INDEX ix_guia_establecimiento ON guia_movilizacion (establecimiento_id, emitida DESC);

-- Lo que ampara la guía: un animal (cantidad 1) o parte de un lote.
CREATE TABLE guia_movilizacion_item (
    id          bigint   GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cliente_id  uuid     NOT NULL,
    guia_id     uuid     NOT NULL,
    animal_id   uuid,
    lote_id     uuid,
    cantidad    integer  NOT NULL CHECK (cantidad > 0),
    FOREIGN KEY (guia_id, cliente_id) REFERENCES guia_movilizacion (id, cliente_id),
    FOREIGN KEY (animal_id, cliente_id) REFERENCES animal (id, cliente_id),
    FOREIGN KEY (lote_id, cliente_id) REFERENCES lote (id, cliente_id),
    CHECK (num_nonnulls(animal_id, lote_id) = 1),
    CHECK (animal_id IS NULL OR cantidad = 1)
);
CREATE UNIQUE INDEX ux_guia_item_animal ON guia_movilizacion_item (guia_id, animal_id) WHERE animal_id IS NOT NULL;
CREATE UNIQUE INDEX ux_guia_item_lote ON guia_movilizacion_item (guia_id, lote_id) WHERE lote_id IS NOT NULL;
CREATE INDEX ix_guia_item_animal ON guia_movilizacion_item (animal_id) WHERE animal_id IS NOT NULL;
CREATE INDEX ix_guia_item_lote ON guia_movilizacion_item (lote_id) WHERE lote_id IS NOT NULL;

-- Ventas enlazadas (para saber qué se vendió con cada guía).
CREATE INDEX ix_evento_animal_guia ON evento_animal ((datos ->> 'guiaId')) WHERE tipo = 'VENTA';
CREATE INDEX ix_evento_lote_guia ON evento_lote ((datos ->> 'guiaId')) WHERE tipo = 'VENTA';

ALTER TABLE archivo DROP CONSTRAINT archivo_proposito_check;
ALTER TABLE archivo ADD CONSTRAINT archivo_proposito_check
    CHECK (proposito IN ('FOTO_ANIMAL', 'FACTURA', 'FOTO_PESO', 'GUIA'));

ALTER TABLE guia_movilizacion      ENABLE ROW LEVEL SECURITY;
ALTER TABLE guia_movilizacion      FORCE  ROW LEVEL SECURITY;
ALTER TABLE guia_movilizacion_item ENABLE ROW LEVEL SECURITY;
ALTER TABLE guia_movilizacion_item FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON guia_movilizacion
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON guia_movilizacion_item
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Una guía se anula, nunca se borra; lo que ampara no cambia.
REVOKE DELETE ON guia_movilizacion FROM ${appRole};
REVOKE UPDATE, DELETE ON guia_movilizacion_item FROM ${appRole};
