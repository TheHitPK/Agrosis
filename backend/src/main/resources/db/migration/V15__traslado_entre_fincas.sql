-- =====================================================================
-- V15 — Traslado de animales entre fincas del mismo cliente.
-- El evento TRASLADO se guarda con la finca de origen (donde ocurrió) y
-- datos.destinoId; la finca actual del animal (animal.establecimiento_id)
-- pasa a ser proyección: la del alta o la del último traslado vigente.
-- =====================================================================

ALTER TABLE evento_animal DROP CONSTRAINT evento_animal_tipo_check;
ALTER TABLE evento_animal ADD CONSTRAINT evento_animal_tipo_check CHECK (tipo IN (
    'NACIMIENTO', 'INGRESO', 'PESADA', 'SERVICIO', 'DIAGNOSTICO_PRENEZ', 'PARTO', 'DESTETE',
    'CAMBIO_RODEO', 'VENTA', 'MUERTE', 'OBSERVACION', 'ANULACION',
    'VACUNACION', 'DESPARASITACION', 'TRATAMIENTO', 'REVISION', 'TRASLADO'));

-- Para repartir los gastos por el tiempo en cada finca (costo por animal).
CREATE INDEX ix_evento_animal_traslado ON evento_animal (cliente_id, fecha) WHERE tipo = 'TRASLADO';
