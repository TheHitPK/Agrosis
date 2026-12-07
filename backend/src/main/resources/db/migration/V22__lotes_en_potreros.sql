-- =====================================================================
-- V22 — Lotes en potreros: una estadía de pastoreo es de un rodeo o de un
-- lote (cerdos en piquete, gallinas o patos en pastoreo), nunca de los dos.
-- =====================================================================

ALTER TABLE registro_pastoreo ALTER COLUMN rodeo_id DROP NOT NULL;
ALTER TABLE registro_pastoreo ADD COLUMN lote_id uuid;
ALTER TABLE registro_pastoreo
    ADD CONSTRAINT registro_pastoreo_lote_fk FOREIGN KEY (lote_id, cliente_id) REFERENCES lote (id, cliente_id);
ALTER TABLE registro_pastoreo
    ADD CONSTRAINT registro_pastoreo_rodeo_o_lote CHECK ((rodeo_id IS NULL) <> (lote_id IS NULL));

-- Un lote está en un solo potrero a la vez.
CREATE UNIQUE INDEX ux_pastoreo_lote_abierto ON registro_pastoreo (lote_id)
    WHERE lote_id IS NOT NULL AND salida IS NULL AND NOT anulado;
