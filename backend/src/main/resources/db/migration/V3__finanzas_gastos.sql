-- =====================================================================
-- V3 — Finanzas 5a: contactos (proveedores/clientes) y comprobantes de
-- compra con líneas por categoría. Registro interno: NO es emisión fiscal
-- (eso es la fase 5b, vía finanzas.EmisorFiscal).
-- =====================================================================

CREATE TABLE contacto (
    id          uuid         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id  uuid         NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    tipo        varchar(10)  NOT NULL CHECK (tipo IN ('PROVEEDOR', 'CLIENTE', 'AMBOS')),
    nombre      varchar(200) NOT NULL,
    rif         varchar(12),
    telefono    varchar(30),
    email       varchar(254),
    activo      boolean      NOT NULL DEFAULT true,
    creado_en   timestamptz  NOT NULL DEFAULT now(),
    UNIQUE (id, cliente_id)
);
CREATE UNIQUE INDEX ux_contacto_rif ON contacto (cliente_id, rif) WHERE rif IS NOT NULL;
CREATE INDEX ix_contacto_cliente_nombre ON contacto (cliente_id, lower(nombre));

-- Comprobante: COMPRA (gasto) en la 5a; VENTA queda reservado para la 5b.
CREATE TABLE comprobante (
    id                  uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id          uuid          NOT NULL REFERENCES cliente (id) ON DELETE CASCADE,
    tipo                varchar(10)   NOT NULL CHECK (tipo IN ('COMPRA', 'VENTA')),
    establecimiento_id  uuid,                         -- NULL = gasto general de la empresa
    contacto_id         uuid,
    fecha               date          NOT NULL,
    numero_documento    varchar(30),                  -- N° de factura del proveedor
    numero_control      varchar(30),                  -- N° de control (formato SENIAT)
    moneda              char(3)       NOT NULL CHECK (moneda IN ('USD', 'VES')),
    tasa_bcv            numeric(14,4) CHECK (tasa_bcv > 0),   -- Bs por USD del día
    total               numeric(14,2) NOT NULL CHECK (total >= 0),
    total_usd           numeric(14,2) NOT NULL CHECK (total_usd >= 0),
    estado              varchar(10)   NOT NULL DEFAULT 'REGISTRADO' CHECK (estado IN ('REGISTRADO', 'ANULADO')),
    motivo_anulacion    text,
    observacion         text,
    usuario_id          uuid,
    creado_en           timestamptz   NOT NULL DEFAULT now(),
    CHECK (moneda = 'USD' OR tasa_bcv IS NOT NULL),
    CHECK (estado = 'REGISTRADO' OR motivo_anulacion IS NOT NULL),
    UNIQUE (id, cliente_id),
    FOREIGN KEY (establecimiento_id, cliente_id) REFERENCES establecimiento (id, cliente_id),
    FOREIGN KEY (contacto_id, cliente_id) REFERENCES contacto (id, cliente_id)
);
CREATE INDEX ix_comprobante_cliente_fecha ON comprobante (cliente_id, fecha DESC);
CREATE INDEX ix_comprobante_establecimiento_fecha ON comprobante (establecimiento_id, fecha DESC);
-- Evita cargar dos veces la misma factura del mismo proveedor.
CREATE UNIQUE INDEX ux_comprobante_documento
    ON comprobante (cliente_id, tipo, contacto_id, upper(numero_documento))
    WHERE estado = 'REGISTRADO' AND contacto_id IS NOT NULL AND numero_documento IS NOT NULL;

CREATE TABLE item_comprobante (
    id               uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
    comprobante_id   uuid          NOT NULL,
    cliente_id       uuid          NOT NULL,
    linea            smallint      NOT NULL CHECK (linea > 0),
    descripcion      varchar(200)  NOT NULL,
    categoria        varchar(20)   NOT NULL CHECK (categoria IN (
                         'MEDICAMENTOS', 'VETERINARIO', 'ALIMENTO', 'MANO_DE_OBRA', 'COMBUSTIBLE',
                         'MANTENIMIENTO', 'SERVICIOS', 'TRANSPORTE', 'COMPRA_ANIMALES', 'IMPUESTOS', 'OTROS')),
    cantidad         numeric(12,3) NOT NULL CHECK (cantidad > 0),
    precio_unitario  numeric(14,2) NOT NULL CHECK (precio_unitario >= 0),
    alicuota_iva     numeric(4,2)  NOT NULL DEFAULT 0 CHECK (alicuota_iva IN (0, 8, 16, 31)),
    monto            numeric(14,2) NOT NULL,   -- cantidad × precio × (1 + IVA), en la moneda del comprobante
    monto_usd        numeric(14,2) NOT NULL,
    UNIQUE (comprobante_id, linea),
    FOREIGN KEY (comprobante_id, cliente_id) REFERENCES comprobante (id, cliente_id) ON DELETE CASCADE
);
CREATE INDEX ix_item_comprobante_cliente_categoria ON item_comprobante (cliente_id, categoria);

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
ALTER TABLE contacto         ENABLE ROW LEVEL SECURITY;
ALTER TABLE contacto         FORCE  ROW LEVEL SECURITY;
ALTER TABLE comprobante      ENABLE ROW LEVEL SECURITY;
ALTER TABLE comprobante      FORCE  ROW LEVEL SECURITY;
ALTER TABLE item_comprobante ENABLE ROW LEVEL SECURITY;
ALTER TABLE item_comprobante FORCE  ROW LEVEL SECURITY;

CREATE POLICY aislamiento_cliente ON contacto
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON comprobante
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());
CREATE POLICY aislamiento_cliente ON item_comprobante
    USING (cliente_id = app_cliente_actual()) WITH CHECK (cliente_id = app_cliente_actual());

-- Los comprobantes no se borran (se anulan) y sus líneas no se modifican.
REVOKE DELETE ON comprobante FROM ${appRole};
REVOKE UPDATE, DELETE ON item_comprobante FROM ${appRole};
