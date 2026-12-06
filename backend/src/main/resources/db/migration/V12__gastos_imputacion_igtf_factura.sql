-- =====================================================================
-- V12 — Pendientes de la 5a:
--   * cada línea de un gasto puede imputarse a un rodeo, un animal, un lote
--     o un activo (una sola cosa; sin imputar = gasto de la finca);
--   * IGTF: línea automática marcada con es_igtf, y la base sobre la que se
--     calculó en el comprobante;
--   * foto o PDF de la factura (archivo con propósito FACTURA).
-- =====================================================================

ALTER TABLE item_comprobante
    ADD COLUMN rodeo_id  uuid REFERENCES rodeo (id),
    ADD COLUMN animal_id uuid REFERENCES animal (id),
    ADD COLUMN lote_id   uuid REFERENCES lote (id),
    ADD COLUMN activo_id uuid REFERENCES activo (id),
    ADD COLUMN es_igtf   boolean NOT NULL DEFAULT false,
    ADD CONSTRAINT item_comprobante_un_destino
        CHECK (num_nonnulls(rodeo_id, animal_id, lote_id, activo_id) <= 1);

CREATE INDEX ix_item_comprobante_rodeo  ON item_comprobante (rodeo_id)  WHERE rodeo_id IS NOT NULL;
CREATE INDEX ix_item_comprobante_animal ON item_comprobante (animal_id) WHERE animal_id IS NOT NULL;
CREATE INDEX ix_item_comprobante_lote   ON item_comprobante (lote_id)   WHERE lote_id IS NOT NULL;
CREATE INDEX ix_item_comprobante_activo ON item_comprobante (activo_id) WHERE activo_id IS NOT NULL;

ALTER TABLE comprobante
    -- Monto pagado en divisas sobre el que se calculó el IGTF (moneda del comprobante).
    ADD COLUMN base_igtf  numeric(14,2) CHECK (base_igtf > 0),
    -- Foto o PDF de la factura. Se puede reemplazar: la anterior queda en archivo, sin referencia.
    ADD COLUMN factura_id uuid REFERENCES archivo (id);
