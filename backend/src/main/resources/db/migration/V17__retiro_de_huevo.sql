-- Retiro de huevo: días que los huevos de un lote de postura tratado no se
-- pueden vender para consumo. Lo define el producto del botiquín; el lote
-- guarda hasta cuándo dura (proyección de sus vacunas y tratamientos).
ALTER TABLE producto_sanitario
    ADD COLUMN retiro_huevo_dias smallint NOT NULL DEFAULT 0
        CHECK (retiro_huevo_dias BETWEEN 0 AND 365);

ALTER TABLE lote ADD COLUMN retiro_huevo_hasta date;
