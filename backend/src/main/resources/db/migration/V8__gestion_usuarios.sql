-- =====================================================================
-- V8 — Gestión de usuarios: invitar OPERADOR/CONSULTA/GERENTE con clave
-- temporal, cambiar rol, desactivar y revocar sesiones al instante.
-- =====================================================================

-- Cada JWT lleva la versión de sesión del usuario (claim "ver"). Cambiar el rol,
-- desactivar o cambiar la clave sube la versión y deja inválidos los tokens viejos.
ALTER TABLE usuario ADD COLUMN version_sesion integer NOT NULL DEFAULT 0;
-- Clave temporal dada por el administrador: hay que cambiarla al entrar.
ALTER TABLE usuario ADD COLUMN debe_cambiar_clave boolean NOT NULL DEFAULT false;

-- El login necesita los dos datos nuevos: cambia el tipo de retorno.
DROP FUNCTION auth_buscar_usuario(text);
CREATE FUNCTION auth_buscar_usuario(p_email text)
    RETURNS TABLE (id uuid, cliente_id uuid, cliente_nombre varchar, email varchar, nombre varchar,
                   rol varchar, password_hash varchar, activo boolean, version_sesion integer,
                   debe_cambiar_clave boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
AS $$
    SELECT u.id, u.cliente_id, c.nombre, u.email, u.nombre, u.rol, u.password_hash, (u.activo AND c.activo),
           u.version_sesion, u.debe_cambiar_clave
    FROM usuario u
    JOIN cliente c ON c.id = u.cliente_id
    WHERE lower(u.email) = lower(p_email)
$$;
REVOKE ALL ON FUNCTION auth_buscar_usuario(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auth_buscar_usuario(text) TO ${appRole};

-- Validación de cada token: se ejecuta antes de conocer el tenant, por eso es
-- SECURITY DEFINER y devuelve solo lo mínimo (vigencia y versión).
CREATE FUNCTION auth_estado_sesion(p_usuario uuid)
    RETURNS TABLE (vigente boolean, version_sesion integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path = public
AS $$
    SELECT (u.activo AND c.activo), u.version_sesion
    FROM usuario u
    JOIN cliente c ON c.id = u.cliente_id
    WHERE u.id = p_usuario
$$;
REVOKE ALL ON FUNCTION auth_estado_sesion(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auth_estado_sesion(uuid) TO ${appRole};
