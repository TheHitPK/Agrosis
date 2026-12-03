package com.tuempresa.agro.tenant;

/** RIF venezolano: letra (V/E/J/P/G) + 8 dígitos + dígito verificador. */
public final class Rif {

    private Rif() {
    }

    /** "j123456789" o "J-12345678-9" -> "J-12345678-9"; vacío -> null. Asume formato ya validado. */
    public static String normalizar(String rif) {
        if (rif == null || rif.isBlank()) {
            return null;
        }
        String s = rif.replace("-", "").trim().toUpperCase();
        return s.charAt(0) + "-" + s.substring(1, 9) + "-" + s.charAt(9);
    }
}
