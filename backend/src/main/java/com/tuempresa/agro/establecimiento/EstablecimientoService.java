package com.tuempresa.agro.establecimiento;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.PositiveOrZero;
import jakarta.validation.constraints.Size;

import org.locationtech.jts.geom.Coordinate;
import org.locationtech.jts.geom.GeometryFactory;
import org.locationtech.jts.geom.Point;
import org.locationtech.jts.geom.PrecisionModel;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.tuempresa.agro.config.TenantContext;
import com.tuempresa.agro.tenant.Usuario;

@Service
public class EstablecimientoService {

    private static final GeometryFactory WGS84 = new GeometryFactory(new PrecisionModel(), 4326);

    public record Request(
            @NotBlank @Size(max = 200) String nombre,
            Short tipoBiomaId,
            @Size(max = 60) String estado,
            @Size(max = 100) String municipio,
            @PositiveOrZero BigDecimal superficieHa,
            @DecimalMin("-90") @DecimalMax("90") Double latitud,
            @DecimalMin("-180") @DecimalMax("180") Double longitud,
            @Size(max = 40) String codigoRunsai) {
    }

    public record BiomaInfo(Short id, String codigo, String nombre) {
        static BiomaInfo de(TipoBioma t) {
            return t == null ? null : new BiomaInfo(t.getId(), t.getCodigo(), t.getNombre());
        }
    }

    public record Response(UUID id, String nombre, BiomaInfo tipoBioma, String estado, String municipio,
                           BigDecimal superficieHa, Double latitud, Double longitud, String codigoRunsai) {
        static Response de(Establecimiento e) {
            Point p = e.getUbicacion();
            return new Response(e.getId(), e.getNombre(), BiomaInfo.de(e.getTipoBioma()), e.getEstado(),
                    e.getMunicipio(), e.getSuperficieHa(), p == null ? null : p.getY(), p == null ? null : p.getX(),
                    e.getCodigoRunsai());
        }
    }

    private final EstablecimientoRepository establecimientos;
    private final TipoBiomaRepository biomas;

    public EstablecimientoService(EstablecimientoRepository establecimientos, TipoBiomaRepository biomas) {
        this.establecimientos = establecimientos;
        this.biomas = biomas;
    }

    @Transactional(readOnly = true)
    public List<Response> listar(UUID usuarioId, Usuario.Rol rol) {
        UUID clienteId = TenantContext.clienteRequerido();
        List<Establecimiento> lista = rol.veTodosLosEstablecimientos()
                ? establecimientos.findByClienteIdOrderByNombre(clienteId)
                : establecimientos.findAsignados(clienteId, usuarioId);
        return lista.stream().map(Response::de).toList();
    }

    @Transactional
    public Response crear(Request req) {
        if ((req.latitud() == null) != (req.longitud() == null)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Latitud y longitud van juntas");
        }
        Establecimiento e = new Establecimiento(TenantContext.clienteRequerido(), req.nombre().trim());
        if (req.tipoBiomaId() != null) {
            e.setTipoBioma(biomas.findById(req.tipoBiomaId())
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.BAD_REQUEST, "Tipo de bioma inexistente")));
        }
        e.setEstado(req.estado());
        e.setMunicipio(req.municipio());
        e.setSuperficieHa(req.superficieHa());
        e.setCodigoRunsai(req.codigoRunsai());
        if (req.latitud() != null) {
            e.setUbicacion(WGS84.createPoint(new Coordinate(req.longitud(), req.latitud())));
        }
        return Response.de(establecimientos.save(e));
    }

    @Transactional(readOnly = true)
    public List<BiomaInfo> tiposBioma() {
        return biomas.findAll().stream().map(BiomaInfo::de).toList();
    }
}
