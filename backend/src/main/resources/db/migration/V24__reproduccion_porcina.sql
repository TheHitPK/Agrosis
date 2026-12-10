-- =====================================================================
-- V24 — Reproducción porcina.
-- DESTETE_CAMADA (evento de la cerda): sus lechones se destetan y pasan a un
-- lote de levante/engorde (nuevo o existente) o se venden al destete.
-- INCORPORACION (evento del lote): entran animales a un lote ya abierto
-- (camadas de varias cerdas en el mismo corral).
-- =====================================================================

-- Razas del catálogo global para las especies de manejo individual que no tenían.
INSERT INTO raza (especie_id, nombre) VALUES
    (2, 'Yorkshire'), (2, 'Landrace'), (2, 'Duroc'), (2, 'Pietrain'), (2, 'Hampshire'),
    (2, 'Large White'), (2, 'Criollo'), (2, 'Mestizo / cruce'),
    (3, 'Alpina'), (3, 'Nubia'), (3, 'Saanen'), (3, 'Boer'), (3, 'Toggenburg'), (3, 'Canaria'),
    (3, 'Criolla'), (3, 'Mestiza / cruce'),
    (4, 'West African'), (4, 'Pelibuey'), (4, 'Dorper'), (4, 'Katahdin'), (4, 'Santa Inés'),
    (4, 'Criolla'), (4, 'Mestiza / cruce');

ALTER TABLE evento_animal DROP CONSTRAINT evento_animal_tipo_check;
ALTER TABLE evento_animal ADD CONSTRAINT evento_animal_tipo_check CHECK (tipo IN (
    'NACIMIENTO', 'INGRESO', 'PESADA', 'SERVICIO', 'DIAGNOSTICO_PRENEZ', 'PARTO', 'DESTETE',
    'CAMBIO_RODEO', 'VENTA', 'MUERTE', 'OBSERVACION', 'ANULACION',
    'VACUNACION', 'DESPARASITACION', 'TRATAMIENTO', 'REVISION', 'TRASLADO', 'DESTETE_CAMADA'));

ALTER TABLE evento_lote DROP CONSTRAINT evento_lote_tipo_check;
ALTER TABLE evento_lote ADD CONSTRAINT evento_lote_tipo_check CHECK (tipo IN (
    'INGRESO', 'MORTALIDAD', 'DESCARTE', 'VENTA', 'PESADA', 'ALIMENTO',
    'PRODUCCION_HUEVOS', 'VENTA_HUEVOS', 'VACUNACION', 'TRATAMIENTO', 'OBSERVACION', 'ANULACION',
    'TRASLADO', 'DIVISION', 'INCORPORACION'));
