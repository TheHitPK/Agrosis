-- Depreciación lineal del activo y traslado a otra finca propia.

-- Vida útil y valor residual: la depreciación se calcula al leer (nada guardado).
ALTER TABLE activo
    ADD COLUMN vida_util_anios    smallint      CHECK (vida_util_anios BETWEEN 1 AND 100),
    ADD COLUMN valor_residual_usd numeric(14,2) CHECK (valor_residual_usd >= 0);

-- El activo puede cambiar de finca: los alquileres pasados siguen en la finca
-- donde se hicieron, así que su FK deja de exigir que coincida la finca del activo
-- (la regla de "un activo propio de esa finca" la valida AlquilerService al darlo).
DO $$
DECLARE c text;
BEGIN
    SELECT conname INTO c FROM pg_constraint
    WHERE conrelid = 'alquiler'::regclass AND contype = 'f' AND confrelid = 'activo'::regclass;
    EXECUTE format('ALTER TABLE alquiler DROP CONSTRAINT %I', c);
END $$;
ALTER TABLE alquiler ADD FOREIGN KEY (activo_id, cliente_id) REFERENCES activo (id, cliente_id);

-- El traslado queda en la bitácora (tipo TRASLADO, descripción "De X a Y").
DO $$
DECLARE c text;
BEGIN
    SELECT conname INTO c FROM pg_constraint
    WHERE conrelid = 'registro_activo'::regclass AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%REPARACION%';
    EXECUTE format('ALTER TABLE registro_activo DROP CONSTRAINT %I', c);
END $$;
ALTER TABLE registro_activo ADD CONSTRAINT registro_activo_tipo_check CHECK (tipo IN (
    'USO', 'COMBUSTIBLE', 'MANTENIMIENTO', 'FALLA', 'REPARACION', 'TRASLADO'));
