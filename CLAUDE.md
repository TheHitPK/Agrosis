# CLAUDE.md — Sistema Experto de Gestión y Facturación Agropecuaria (Venezuela)

Este archivo le da contexto a Claude Code sobre el proyecto antes de que empiece a generar código. Léelo completo antes de tocar cualquier módulo.

## Qué es este proyecto

ERP/SaaS multi-cliente y multi-establecimiento para gestión y facturación agropecuaria en Venezuela. Un cliente (productor o gestor de fincas de terceros) puede administrar varias fincas ("establecimientos"). Cubre ganadería multiespecie (bovinos, porcinos, caprinos, ovinos, aves de postura, aves de engorde, patos de engorde, patos ponedores), recursos de campo (potreros, agua, pastoreo), activos y alquileres, seguridad patrimonial (QR por animal, cámaras), cumplimiento normativo venezolano (SENIAT e INSAI), y a futuro IA para proyecciones y un módulo de drones.

Bovinos es el foco principal y el más detallado (cría, invernada, lechería, quesos). Las demás especies tienen menor profundidad en v1 pero están modeladas desde el inicio para no rehacer el esquema después.

## Stack confirmado

- **Frontend**: Flutter (una sola base de código para móvil, web y escritorio). Offline-first en los módulos de campo vía SQLite local (Drift).
- **Backend**: Spring Boot (Java/Kotlin). Spring Web, Spring Data JPA, Spring Security (JWT), Validation, Hibernate Spatial (para los campos PostGIS).
- **Base de datos**: PostgreSQL + extensiones PostGIS (geolocalización de potreros) y TimescaleDB (series de tiempo: pesadas, producción diaria).
- **Servicio de IA**: Python/FastAPI, separado del backend principal — único "microservicio" real del sistema, justificado porque el ecosistema de forecasting/ML vive en Python. No es parte de una estrategia general de microservicios.

No usamos microservicios para el resto del sistema. Ver "Arquitectura" abajo.

## Arquitectura: monolito modular (no microservicios)

Equipo de 2 personas, arrancando un MVP desde cero. Microservicios agregaría costo operativo (despliegues separados, transacciones distribuidas, monitoreo distribuido) sin beneficio real a esta escala. Un caso de uso típico (vender un animal) toca Producción + Finanzas + Sanidad a la vez — eso es una transacción local trivial en un monolito y un problema distribuido real en microservicios.

Dentro del monolito, los módulos están organizados por paquete de dominio, no por capa técnica:

```
com.tuempresa.agro
├── config          # seguridad, JWT, filtro multi-tenant (RLS)
├── tenant          # Cliente, Usuario, UsuarioEstablecimiento
├── establecimiento # Establecimiento, TipoBioma
├── produccion       # Especie, Raza, Rodeo, Animal, EventoAnimal, Lote, EventoLote
├── recursos         # Potrero, FuenteAgua, RegistroPastoreo
├── sanidad          # AplicacionFitosanitaria, GuiaMovilizacion
├── activos          # Maquinaria, Alquiler
├── finanzas         # Contacto, Comprobante, ItemComprobante
└── reportes         # endpoints de dashboard y agregados
```

### Dónde sí aislar con puertos/adaptadores (hexagonal liviano)

No full hexagonal en todos lados — demasiado boilerplate para el tamaño del equipo. Pero en estos 3 puntos sí vale la pena un puerto (interfaz) con implementación intercambiable, porque hay más de una vía real o un proveedor externo que puede cambiar:

1. **`finanzas.EmisorFiscal`** — interfaz para emitir comprobantes; implementaciones por `via_emision` (máquina fiscal, imprenta digital, factura digital). La lógica de negocio de "emitir factura" no debe saber cuál vía se está usando.
2. **`sanidad.IntegracionInsai`** — puerto para la integración con SIGMAV (guías de movilización) y RUNSAI.
3. **`produccion.ProyeccionIAClient`** (o en un paquete `ia`) — puerto que le habla al microservicio de IA en Python; el backend principal no debe acoplarse a FastAPI directamente.

El resto de los módulos van con capas simples: Controller → Service → Repository (JPA), sin inventar adaptadores donde solo existe una implementación.

## Patrones de datos clave

- **Multi-tenant vía Row-Level Security (RLS) de PostgreSQL**: todas las tablas de negocio tienen `cliente_id` en cascada. Cada request ejecuta `SET LOCAL app.current_cliente_id = '<uuid>'` antes de cualquier consulta (ver filtro en `config`). Nunca confiar en que el filtro de aplicación sea suficiente — la RLS es la última línea de defensa.
- **Eventos inmutables, no solo estado actual**: `evento_animal` y `evento_lote` registran cada suceso (nacimiento, pesada, servicio, parto, venta, mortalidad). El estado actual del animal/lote se deriva de estos eventos, no se edita directamente. Esto es necesario para trazabilidad real y para alimentar al servicio de IA más adelante. Ambas tablas son hypertables de TimescaleDB (partición por `fecha`).
- **Manejo individual vs. por lote**: bovinos, porcinos reproductoras, caprinos y ovinos se manejan por animal individual (`animal` + `evento_animal`). Porcinos de levante/engorde, aves y patos se manejan por lote/parvada (`lote` + `evento_lote`). No fusionar estos dos modelos.
- **QR por animal**: campo `qr_token UUID` en `animal`, apunta a una URL firmada con la ficha pública/semi-pública del animal.
- **Geolocalización**: `potrero.poligono` es `GEOMETRY(Polygon, 4326)` con índice GIST. Usar Hibernate Spatial del lado de Spring Boot, no manejar WKT a mano.
- **Offline**: los módulos de campo (producción, pastoreo, sanidad) soportan sincronización offline — los eventos tienen un campo `sincronizado BOOLEAN`. El módulo de finanzas asume conexión (de todas formas depende de integración online con SENIAT).

## Contexto normativo venezolano (no asumir nada de Argentina/otros países)

- **SENIAT**: facturación con RIF, IVA (alícuotas 8/16/31% según el bien/servicio), IGTF cuando aplica, doble moneda VES/USD con tasa BCV del día. Tres vías de emisión coexisten y hay que soportarlas todas: máquina fiscal, imprenta autorizada, factura digital (vía proveedor de imprenta digital autorizada — no se homologa desde cero).
- **INSAI**: guías de movilización (SIGMAV) son documento habilitante obligatorio para trasladar o vender ganado. Registro RUNSAI y certificados de Brucelosis/Tuberculosis se adjuntan como JSONB en `guia_movilizacion.certificados` por ahora (no normalizar de más hasta tener más casos reales).

## Convenciones

- Nombres de tablas y columnas en español, snake_case (así quedó el `schema.sql` ya definido — no traducir a inglés a mitad de camino).
- Toda tabla de negocio nueva debe preguntarse: ¿necesita `cliente_id`? (casi siempre sí, directa o indirectamente vía `establecimiento_id`).
- Migraciones de base de datos con Flyway o Liquibase desde el día 1 (no editar `schema.sql` a mano en producción una vez que haya datos reales).
- Antes de crear una tabla o entidad nueva, revisar si el dominio ya tiene una tabla similar para otra especie — reusar `animal`/`lote` con `especie_id` en vez de crear tablas paralelas por especie.

## Fases de desarrollo (orden de ataque)

1. `tenant` + `usuario` + login JWT + filtro RLS funcionando de punta a punta.
2. `establecimiento` + `produccion` (bovinos primero: `animal`, `evento_animal`) — este es el módulo foco de la Fase 1/MVP.
3. Recién ahí conectar la primera pantalla Flutter contra la API real. No arrancar Flutter sin un endpoint real corriendo — evita construir contra mocks que después no calzan.
4. `recursos`, `sanidad`, `activos` según vaya avanzando.
5. `finanzas` (SENIAT) — es el módulo más sensible normativamente, dejarlo para cuando el resto del dominio esté estable.
6. Seguridad patrimonial (QR, cámaras), IA, drones — fases posteriores, no v1.

### Orden acordado a partir de la Fase 3 (dic 2026)

Las fases 1–3 están hechas. La fase 5 se parte en dos: el registro interno de gastos y ventas no tiene riesgo normativo y se adelanta; la emisión SENIAT sigue al final.

1. **5a — Gastos, compras, ventas y balance** (`finanzas`): proveedores, comprobantes de compra con líneas por categoría (medicamentos, veterinario, alimento, mano de obra…), USD/VES con tasa BCV, listado de ventas de animales y balance mensual. Sin emisión fiscal.
2. **4 — Sanidad**: tratamientos y vacunas aplicados por animal (dosis, retiro), enlazados con la compra del medicamento; guías SIGMAV.
3. **Pendientes de la fase 2** (gestión de usuarios, manejo por lote) y **resto de la fase 4** (potreros, agua, pastoreo, activos, guías SIGMAV) — hechos (dic 2026).
4. **5b — Emisión SENIAT** (`EmisorFiscal`): cuando se elija el proveedor de imprenta digital o la máquina fiscal.

**Pedidos del usuario (dic 2026), pendientes de ubicar en el orden:**
- **Ficha completa del animal**: revisiones veterinarias, vacunas, antiparasitarios, tratamientos y medicamentos (con retiro), si está comiendo / condición corporal, lactancia (amamantando), y en machos las preñeces atribuidas como toro padre. Casi todo es **fase 4 (sanidad)**.
- **Foto del animal con su arete** en la ficha y **QR en el arete** que al escanearlo abre la ficha (`animal.qr_token` ya existe). Requiere almacenamiento de archivos y lector QR en la app. Se adelanta de la fase 6.
- **Costo y ganancia por animal**: precio de compra + gastos prorrateados (5a) + tratamientos, contra el valor estimado (peso × USD/kg de referencia).
- **Peso estimado con la cámara del teléfono**: es visión por computadora (servicio de IA, fase 6). Paso intermedio barato: estimación por perímetro torácico (cinta bovinométrica).

**Orden confirmado (dic 2026)** para los pedidos de arriba: 1) sanidad + ficha completa ✅, 2) foto y QR ✅, 3) costo y ganancia por animal ✅, 4) peso con la cámara ✅ (se descartó la cinta: el usuario quiere la foto).

### Guías de movilización (SIGMAV) — hecho (`sanidad`)
- **Migración V13**: `guia_movilizacion` (id de la app, `numero` SIGMAV único por cliente entre las no anuladas, `motivo` VENTA/BENEFICIO/FERIA/TRASLADO/OTRO, `emitida`/`vence`, destino con RIF y ubicación, transportista y placa, `certificados` jsonb `[{tipo: BRUCELOSIS|TUBERCULOSIS|OTRO, numero, fecha}]`, `documento_id` → `archivo` con propósito `GUIA`) y `guia_movilizacion_item` (un animal con cantidad 1 o parte de un lote). RLS; la guía se anula, nunca se borra; las líneas son inmutables.
- **Sin integración con el INSAI todavía**: la guía se tramita en SIGMAV y se registra con su número. Cuando haya API, el puerto `IntegracionInsai` entra en `GuiaService.crear`.
- **Venta enlazada**: el evento VENTA (animal o lote) acepta `datos.guiaId`. `produccion.GuiasDeVenta` (SQL, para no crear un ciclo con `sanidad`) valida: guía de la misma finca, no anulada (409), no de TRASLADO (400), que ampare al animal o lote (400), vigente el día de la venta (antes de emitida 400; vencida 409) y, en lotes, que lo vendido con la guía no pase lo amparado (409). Copia el número a `datos.guiaMovilizacion`, que es lo que muestran el historial y las ventas de finanzas. El número a mano sin guía registrada se sigue aceptando.
- **Al leer**: lo vendido con cada guía (ventas no anuladas con ese `guiaId`) y el estado: ANULADA, USADA (todo vendido), VENCIDA o VIGENTE. No se anula una guía con ventas vigentes (409). El alta valida animales activos de la finca y lotes activos con cantidad ≤ la actual; es idempotente por `id` (offline con `enviarConCola`).
- Flutter: `features/sanidad/guias.dart` (Sanidad → Guías de movilización; alta, ficha con documento y anulación; `elegirGuiaVenta` + `CampoGuiaVenta` en las ventas de animal y lote). Sin señal, la guía nueva vuelve igual con su id para que la venta, que va detrás en la cola, la use. El visor de foto/PDF es `VisorDocumentoPage` (`finanzas/factura.dart`).
- **Venta de varios animales** (`produccion.VentaVariosService`, `POST /api/establecimientos/{id}/ventas-animales`): un VENTA por animal en una sola transacción (si uno falla no se vende ninguno; el error lleva la identificación del animal). Precio total (repartido por peso si todos traen peso, si no en partes iguales; el último se lleva el redondeo), por kilo (peso obligatorio) o por animal, nunca mezclados. Id del evento = `nameUUIDFromBytes(ventaId + ":" + animalId)` → reenviar no duplica (va por `enviarConCola`). `datos.ventaId` agrupa los eventos. Cada evento pasa por `AnimalService.registrar` (retiro, guía, baja). App: botón "Vender los N que faltan" en la ficha de una guía vigente (`produccion/venta_varios_page.dart`, con `repartirPrecio` igual al backend para la vista previa).
- App: en el listado del hato, el botón de la lista (✓) entra en modo "elegir varios" con **Vender (N)** (la misma `VentaVariosPage`, sin guía) y **Trasladar (N)**.
- **Exigir guía (V18)**: ajuste de la cuenta `cliente.exigir_guia_venta` (por defecto false). Con true, toda VENTA de animales (también la de varios) o de un lote necesita `datos.guiaId` o un `guiaMovilizacion` no vacío → 400 (`GuiasDeVenta.exigirSiCorresponde`). La venta de huevos no. Va en `ClienteInfo` del login y de `/api/auth/yo` (la app lo guarda con la sesión y lo deja en `ApiClient.exigirGuiaVenta` para que los formularios de venta lo pidan sin señal). Lo cambia solo el ADMIN: `PUT /api/auth/ajustes` (menú de cuenta → "Ajustes de la cuenta").

### Traslado entre fincas propias — hecho (`produccion`; animales y lotes)
- **Migración V15**: tipo `TRASLADO` en `evento_animal`. `animal.establecimiento_id` pasa a ser **proyección**: la finca del alta (el `establecimiento_id` del NACIMIENTO/INGRESO) o el `datos.destinoId` del último TRASLADO vigente (`ProyeccionAnimal`). El evento se guarda con la finca de **origen** (donde ocurrió); los eventos posteriores, con la de destino. Así pesadas, índices y ventas quedan en la finca donde pasaron.
- **Datos**: `destinoId`, `rodeoId` (de la finca de destino; sin él llega sin rodeo, porque los rodeos son de cada finca y la FK `(rodeo_id, establecimiento_id)` lo exige), `guiaId`, `trasladoId`; el backend agrega `origenId`, `fincaOrigen`/`fincaDestino` (nombres para el historial) y `guiaMovilizacion`.
- **Reglas** (`AnimalService.validarTraslado`): escritura en las dos fincas (404 si no tiene acceso al destino); animal activo; fecha posterior al alta y al último traslado (409, no se reordena la historia); el arete no puede existir en el destino (409); la guía tiene que ser de motivo TRASLADO, de la finca de origen, que lo ampare y vigente (`GuiasDeVenta.validarTraslado`; una de traslado sigue sin amparar ventas). Los traslados cuentan como "vendidos" de la guía (USADA cuando se movieron todos).
- **Anulación**: devuelve el animal a la finca anterior (se recalcula sin el traslado): escritura en esa finca, arete libre allí y el rodeo resultante tiene que ser de esa finca (si después se cambió de rodeo en el destino → 409, se anula ese cambio primero).
- **En grupo**: `POST /api/establecimientos/{id}/traslados` (`TrasladoService`): un TRASLADO por animal, todo o nada con la identificación del que falló; id del evento = `nameUUIDFromBytes(trasladoId + ":" + animalId)` → reenviar no duplica (un reintento encuentra al animal ya en el destino y lo cuenta en `yaRegistrados`). También entra por `/api/animales/{id}/eventos`.
- **Costo por animal**: `EconomiaAnimalService` arma los **tramos** de cada animal (finca del alta y después cada traslado; el día del traslado ya es del destino). Los gastos de una finca se reparten por los días-animal **en esa finca** (incluidos los que se fueron); el costo de un animal suma su parte de cada finca por la que pasó. Sanidad y venta son del animal, estén donde estén. Lo de un rodeo va por los días que cada animal estuvo en ese rodeo.
- **Lotes (V16)**: evento `TRASLADO` en `evento_lote`, siempre del **lote entero** (`cantidad` la pone el backend: los animales que tiene, informativo). `lote.establecimiento_id` y `lote.ubicacion` pasan a ser proyección (`ProyeccionLote`): finca del INGRESO o `datos.destinoId` del último traslado vigente; ubicación = `ubicacion_alta` o `datos.ubicacion` del último traslado. Reglas (`LoteService.validarTraslado`): escritura en las dos fincas, lote ACTIVO (409), fecha posterior al último traslado (409), código libre en el destino (409, cuentan los cerrados: índice único), guía de TRASLADO de la finca de origen que ampare a **todos** los animales del lote (`GuiasDeVenta.validarTrasladoLote`). Anularlo lo devuelve a la finca anterior (escritura allí y código libre). Lo imputado al lote en finanzas lo sigue (es por `lote_id`); las ventas posteriores quedan en la finca nueva. App: ícono del camión en la ficha del lote (`lotes/traslado_lote_page.dart`, offline con `enviarConCola`).
- **Partir un lote (V20)**: `POST /api/lotes/{id}/division` (`LoteService.partir`) con `id` del lote nuevo (lo genera la app; el evento `DIVISION` usa `nameUUIDFromBytes(id + ":division")` → reenviar devuelve el lote nuevo), `codigo`, `cantidad`, `fecha`, `destinoId` opcional (otra finca propia: así se traslada **una parte**), `ubicacion`, `guiaId` (solo a otra finca; de TRASLADO, que ampare esa cantidad; la `DIVISION` cuenta como movidos de la guía). En el origen, `DIVISION` es una salida (`separados`, `kg` = cantidad × peso promedio de ese día); el lote nuevo nace con un INGRESO (`datos.origenLoteId`/`origenCodigo`) con la misma especie, raza y propósito, la edad y el peso promedio de ese día y el **retiro de carne/huevo vigente** (el INGRESO lo lleva y `ProyeccionLote` lo toma). Reglas: lote activo (409), quedan animales (cantidad < actual; el lote entero es un traslado → 400), fecha posterior al último traslado (409), código libre en la finca del lote nuevo (409). No entra por `/eventos`. **Anular** la DIVISION solo si el lote nuevo no tiene otro registro que su ingreso (409): los animales vuelven y al lote nuevo se le anula el INGRESO (queda CERRADO en cero; su código sigue ocupado). **Economía**: lo gastado antes queda en el lote de origen; los separados se valoran como vendidos a su precio del kilo (sin precio, resultado null con aviso; en postura cuentan 0) y suman a la conversión y a los kg producidos; el lote nuevo avisa de dónde viene en vez de "falta la compra". App: ícono de dividir en la ficha del lote (`lotes/division_lote_page.dart`, offline con `enviarConCola`).
- App: `produccion/traslado_page.dart` (finca de destino, rodeo de esa finca, guía de traslado vigente, fecha; offline con `enviarConCola`). Se abre desde la ficha del animal (ícono del camión; al terminar vuelve a la lista), desde el modo "elegir varios" del hato y desde una guía de TRASLADO vigente ("Trasladar los N que faltan").

### Activos y alquileres — hecho (`activos`)
- **Migración V11**: `activo` (tipo, marca/modelo/serial, `valor_usd`, `medidor` HORAS/KM/NINGUNO con `lectura_inicial`, plan de servicio `servicio_cada` en horas/km y/o `servicio_cada_dias`), `registro_activo` (bitácora: USO, COMBUSTIBLE con `litros`, MANTENIMIENTO, FALLA, REPARACION; id generado por la app), `alquiler` y `movimiento_alquiler` (CARGO/PAGO). RLS en las cuatro; sin `DELETE` (baja con `activo`, el resto con `anulado`).
- **Al leer** (`ActivoService.calcular`, nada guardado): lectura actual = la más alta registrada (o la inicial); estado EN_REPARACION si la última FALLA no tiene REPARACION ni MANTENIMIENTO posterior; próximo servicio desde el último MANTENIMIENTO (o desde el alta en el sistema), lo que llegue primero; PRONTO = falta ≤ 10 % del intervalo o ≤ 7 días. Uso, litros y consumo (l/h o l/km) de los últimos 30 días.
- **Horómetro**: una lectura no puede ser menor que una anterior ni mayor que una posterior en fecha → 409. Sin medidor, la lectura se ignora.
- **Alquileres**: TOMADO (la finca paga) o DADO (cobra; incluye PASTAJE = ganado ajeno en los potreros). `activoId`/`potreroId` solo en DADO. Devengado: DIA y MES por días o meses **iniciados** desde el inicio hasta hoy o el fin (`fin` = último día incluido) × `cantidad` (cabezas, ha, unidades); FIJO una vez; HORA y HECTAREA = suma de los CARGO (monto = cantidad × tarifa). Saldo = devengado − pagos. Un activo o un potrero entero no se dan dos veces en fechas que se solapan (el pastaje sí comparte potrero) → 409; no se da de baja un activo alquilado.
- **Acceso**: la bitácora la lleva cualquiera con escritura en la finca (offline, `enviarConCola` con `animalId: activo.id`); alta/edición de activos y todo `AlquileresController` es ADMIN/GERENTE (montos de gestión). La ficha del activo solo trae sus alquileres a ADMIN/GERENTE.
- Flutter: `features/activos/` (ícono del tractor en la finca; segmento Maquinaria/Alquileres para gestión). Los alquileres asumen conexión, como finanzas; la contraparte es un `contacto` (se puede crear desde la hoja).
- La ficha trae `gastos` (lo imputado en finanzas: combustible, repuestos…) para ADMIN/GERENTE.
- **En finanzas** (decisión del usuario, dic 2026): el resumen suma los `PAGO` vigentes de alquileres por caja (no lo devengado): DADO = `alquileresCobradosUsd`, TOMADO = `alquileresPagadosUsd`; balance = ventas + cobrados − gastos − pagados. No son una categoría de gasto: la app avisa que no se carguen también como gasto.
- **Depreciación (V19)**: `activo.vida_util_anios` y `valor_residual_usd` (≤ valor). Lineal, al leer: anual = (valor − residual) ÷ vida; acumulada = por días desde `fecha_adquisicion` (o el alta) hasta hoy, sin pasar de lo depreciable; `valorLibrosUsd` = valor − acumulada. Null sin valor o sin vida útil. No entra al balance de finanzas (no es caja).
- **Traslado de un activo** (`POST /api/activos/{id}/traslado`, ADMIN/GERENTE): escritura en las dos fincas, activo de alta, no alquilado hoy y nombre libre en el destino (409). `activo.establecimiento_id` pasa a ser editable; queda un registro `TRASLADO` en la bitácora ("De X a Y") que no se anula ni se carga a mano (para deshacerlo se traslada de vuelta). Los alquileres viejos quedan en su finca: V19 cambió la FK `alquiler (activo_id, establecimiento_id)` por `(activo_id, cliente_id)`; que el activo sea de la finca lo valida `AlquilerService`. App: ícono del camión en la ficha (asume conexión).

### Potreros, agua y pastoreo — hecho (`recursos`)
- **Migración V10**: `potrero` (`poligono geometry(Polygon,4326)` con índice GIST y `CHECK ST_IsValid`, `superficie_ha`, `pasto`, `descanso_objetivo_dias`, `activo`), `fuente_agua` (tipo POZO/JAGUEY/LAGUNA/RIO/QUEBRADA/MANANTIAL/TANQUE/BEBEDERO, punto opcional, estado OPERATIVA/BAJA/SECA/DANADA con `estado_desde`) y `registro_pastoreo` (una fila por **estadía** de un rodeo en un potrero; `salida` NULL = sigue ahí). RLS en las tres; sin `DELETE` (baja con `activo`, estadías con `anulado`).
- **Polígono**: la API recibe y devuelve `vertices` = lista de `[lat, lng]` sin repetir el primero (JTS usa x = lng). Se valida con JTS (`isValid`: bordes cruzados → 400). La superficie la calcula PostGIS (`ST_Area(::geography)`, en ha); sin polígono se acepta a mano. Centro para la etiqueta = `getInteriorPoint` (cae dentro aunque el potrero tenga forma de L).
- **Movimientos** (`RecursosService.mover`): cierran la estadía abierta del rodeo con la misma fecha y abren la nueva (`em.flush()` entre medio: el índice único parcial permite una sola estadía abierta por rodeo y Hibernate ordena INSERT antes que UPDATE). Idempotentes por `id`; `potreroId` null = sacar. Un movimiento con fecha anterior al último del rodeo → 409 (no se reordena la historia). Solo se anula la estadía **actual**; si el rodeo venía de otro potrero, esa estadía se reabre.
- **Estado al leer** (nada guardado): OCUPADO (días desde la primera entrada vigente), DESCANSO (días desde la última salida, `listoEl` = salida + objetivo), LISTO, SIN_USO, BAJA. Carga = UA/ha con UA = peso actual ÷ 450 (animales sin pesar = 1 UA), por `rodeo_id` de los animales activos.
- **Panel único**: `GET /api/establecimientos/{id}/pastoreo` trae potreros, rodeos con su ubicación y fuentes (una sola lectura cacheable sin señal); todas las escrituras devuelven el panel recalculado.
- Flutter: `features/potreros/` con `flutter_map` (BSD) + `latlong2`. **Teselas** configurables con `--dart-define=MAPA_TESELAS=...` y `MAPA_ATRIBUCION`; por defecto OpenStreetMap, que solo admite uso liviano: en producción usar un proveedor con clave (y vista satelital para ver las cercas). Los tests ponen `ConfigMapa.urlTeselas = null`. Dibujo tocando las esquinas; vista previa de hectáreas con proyección local (la que vale es la del servidor). Movimientos, alta de potreros/fuentes y anulación van por `enviarConCola` con la clave `pastoreo-<establecimientoId>`; editar potrero y estado de la fuente exigen conexión.
- **Superposición**: el panel y la ficha traen `superpuestoCon` (nombres de los potreros activos cuyo dibujo pisa más del 2 % del más chico; JTS al leer, en grados). Es un aviso, no un rechazo: las cercas compartidas solo se tocan y un error chico al marcar no cuenta. La app lo muestra en la fila y en la ficha.
- **Historial del agua (V21)**: `cambio_estado_agua` (inmutable, RLS), una fila por cambio de estado (el alta cuenta como el primero; V21 copió el estado de las fuentes existentes). `PUT /fuentes-agua/{id}/estado` acepta `fecha` (desde cuándo; no futura ni anterior al último cambio → 409); con el mismo estado solo cambia la nota. `GET /api/fuentes-agua/{id}/historial`: tramos (lo más nuevo primero) y `diasUltimoAnio` por estado. App: tocar una fuente abre `FuenteSheet` (historial para todos; cambio de estado con escritura).
- **Importar el borde**: el editor lee KML, KMZ (con `archive`) o GeoJSON (`potreros/importar.dart`, sin red): el borde exterior de cada Polygon/MultiPolygon o un LineString (recorrido de GPS), sin el punto de cierre y reducido a 500 vértices; si trae varios, se elige uno (el nombre se toma del archivo).
- **Lotes en potreros (V22)**: una estadía es de un rodeo **o** de un lote (`registro_pastoreo.lote_id`, CHECK de uno de los dos, una estadía abierta por lote). El movimiento lleva `rodeoId` o `loteId` (los dos o ninguno → 400; lote de otra finca → 404; cerrado → 409); las consultas del repositorio usan el "grupo" (id de rodeo o de lote). Carga del lote = actuales × peso promedio o, sin pesar, un peso típico (cerdo 60 kg, gallina 2, pato 3) ÷ 450. El panel trae `lotes` (activos de la finca, con su potrero) y los ocupantes/historial llevan `loteId` y el nombre "Lote <código>". La estadía de un lote que se cerró o se trasladó queda abierta en la base pero **no ocupa** el potrero al leer (si se anula el traslado, vuelve a estar ahí); al moverlo en la finca nueva se cierra. App: sección "Lotes" en Potreros y la misma hoja de mover (`GrupoPastoreo` = `RodeoUbicacion` | `LoteUbicacion`).
- **Caminar la cerca**: en el editor, ícono del caminante → `potreros/recorrido_gps_page.dart` con `geolocator` (MIT). `Recorrido` (`recorrido_gps.dart`, sin plataforma) descarta lecturas con error > 20 m y las que se movieron menos de 4 m (o la mitad del error); "cerrado" = anduvo ≥ 80 m y está a ≤ 20 m del inicio. Al terminar quita el tramo final que se encima con el inicio, simplifica con Douglas-Peucker (2 m, proyección local) y reduce a 500 vértices. Pausar y "Deshacer 20 m" para los desvíos. En Android sigue con la pantalla apagada (servicio en primer plano con notificación: permisos `FOREGROUND_SERVICE_LOCATION` y `WAKE_LOCK` en el manifiesto); en iOS solo con la app abierta (`NSLocationWhenInUseUsageDescription`). Los tests inyectan `fuenteGps`.

### Manejo por lote — hecho
- **Migración V9**: `lote` (datos del alta + columnas de proyección: `estado`, `cantidad_actual`, `muertes`, `descartes`, `vendidos`, `peso_promedio_kg`, `alimento_kg`, `huevos`, `retiro_carne_hasta`…) y `evento_lote` (hypertable de 3 meses, PK `(id, fecha)`, inmutable: `agro_app` sin `UPDATE`/`DELETE`; `lote` sin `DELETE`). RLS en ambas. Código único por finca (sin distinguir mayúsculas).
- **Especies**: solo las de `manejo_lote` (porcino, aves y patos). Las de postura (5, 8) admiten POSTURA o LEVANTE; las demás ENGORDE o LEVANTE.
- **Columnas tipadas** en vez de `datos`: `cantidad` = animales que entran/salen, huevos o tamaño de la muestra pesada; `kg` = peso promedio por animal (INGRESO/PESADA), alimento consumido (ALIMENTO) o peso total vendido (VENTA). `datos` pasa por la lista blanca `LoteService.DATOS_PERMITIDOS`.
- **Proyección** (`ProyeccionLote`): desde el historial completo, igual que los animales. Una salida que deja saldo negativo → 400; al llegar a 0 el lote queda `CERRADO` (y no acepta más eventos: 409). El INGRESO solo lo crea el alta (idempotente por `id`).
- **Indicadores** (al leer): mortalidad %; conversión = alimento ÷ (peso promedio × actuales + kg vendidos − peso de ingreso × inicial), no aplica a postura; GDP en g/día entre las dos últimas pesadas (el ingreso con peso cuenta como la primera); % de postura y consumo en g/animal/día sobre los últimos 7 días.
- **Sanidad**: VACUNACION/TRATAMIENTO llevan `datos.productoId` del botiquín (se lee con `JdbcClient` para no crear un ciclo con `sanidad`); se copian el nombre, `retiroCarneHasta` y `costoUsd` = dosis × costo por unidad. VENTA dentro del retiro → 409, medido con las aplicaciones **anteriores** a la venta (en la proyección; igual en animales con `AnimalService.retiroCarneAl`): una venta vieja cargada tarde no la frena un tratamiento de hoy.
- **Retiro de huevo (V17)**: `producto_sanitario.retiro_huevo_dias`; en lotes de POSTURA la aplicación copia `datos.retiroHuevoHasta` y `lote.retiro_huevo_hasta` es proyección. `ProyeccionLote` recorre en orden de fecha: los huevos recogidos (sin rotos) un día dentro del retiro vigente **hasta ese momento** van a `huevosEnRetiro` (se descartan) y no a `huevosEnExistencia` (= aptos para la venta). Una `VENTA_HUEVOS` con fecha en retiro o que no alcanza con los aptos → 409, pero solo se valida el evento que se registra: un tratamiento viejo cargado tarde se acepta aunque deje mal una venta pasada (la proyección la marca y no arrastra el saldo). App: campo "Retiro huevo" en el producto, avisos en ficha y lista, la venta de hoy en retiro no se envía.
- Flutter: `features/lotes/` (lista con el ícono del huevo en la finca, alta, ficha con indicadores e historial, registro por tipo). Lecturas con `api.leer`; alta y eventos con `enviarConCola` (pasando `animalId: lote.id` para reusar los pendientes de la ficha).
- La ficha trae `gastos` (lo imputado al lote en finanzas) y `economia` para ADMIN/GERENTE (null para el resto).
- **Costo y resultado** (`LoteService.economia`, al leer): costo = compra (líneas `COMPRA_ANIMALES` imputadas al lote) + demás líneas imputadas **sin `MEDICAMENTOS`** (cuentan al aplicarse, como en los animales; si hay, se avisa) + `costoUsd` de vacunas y tratamientos. Ventas = suma de `precioUsd` de las VENTA vigentes; precio del kilo = esas ventas ÷ sus kg. Lo que queda en pie = actuales × peso promedio × ese precio (0 si el lote cerró; null sin pesada o sin venta con precio y kg → resultado null). También costo por animal que entró y por kg producido (vendidos + en pie). No se le reparten gastos generales de la finca (siguen siendo del hato). En postura suma las ventas de huevos y da costo por huevo (÷ recogidos) y precio del huevo vendido; sin precio del kilo las aves que quedan cuentan 0 (con aviso) para que el resultado no quede vacío.
- **Venta de huevos (V14)**: evento `VENTA_HUEVOS` (solo POSTURA; `cantidad` = huevos, `datos.precioUsd` total y `comprador`). No saca aves. `ProyeccionLote` lleva la existencia en orden de fecha (recogidos − `rotos` − vendidos); quedar en negativo → 400 (también al anular una recolección ya vendida). Se puede registrar con el lote cerrado (huevos que quedaron). Indicadores: `huevosVendidos`, `huevosEnExistencia`.
- **Finanzas**: `GET /api/finanzas/ventas` y el resumen incluyen las ventas de lotes (animales y huevos) con `tipo` ANIMAL/LOTE/HUEVOS, `loteId` y `cantidad`; las cabezas del balance suman las del lote, los huevos no.

### Reproducción porcina — hecha (`produccion`)
- Decisión del usuario (dic 2026): el sistema es para varias fincas y cada una trabaja distinto; hay que aceptar todas las formas. **Cerdas y verracos** van como animales individuales (alta con especie 2; la app ahora elige especie en el alta: bovino, cerdo, cabra, oveja). Los **lechones** se cuentan en la cerda y al destetar pasan a un **lote**. Comprar lechones o cerdos de engorde = alta de un lote con su compra imputada, como ya funcionaba.
- **Migración V24**: tipo `DESTETE_CAMADA` en `evento_animal`, `INCORPORACION` en `evento_lote`, y razas globales de cerdo, cabra y oveja.
- **Categoría porcina** (`CategoriaPorcina`, al leer): Lechón/Lechona (sin destetar, < 2 meses), Levante (< 6 meses), Primeriza (hembra sin partos), Cerda, Verraco. Va en `categoriaEtiqueta`; `categoria` (enum bovino) queda null.
- **Servicio**: MONTA (con `toroId` = verraco) o IA; varios servicios a ≤ 5 días son el mismo celo (`ReproduccionHembra.DIAS_MISMO_CELO`); más de un celo en el ciclo = repetición.
- **Parto** de cerda: `datos.nacidosVivos` (obligatorio), `nacidosMuertos`, `momificados`, `pesoCamadaKg`; sin cría individual. No pare de nuevo con una camada sin destetar (409).
- **Destete de la camada** (`DESTETE_CAMADA`, solo cerdas, con parto sin destetar): `destetados`, `pesoPromedioKg` y destino: lote **nuevo** (código opcional, por defecto `<arete>-<aaaammdd>`; LEVANTE o ENGORDE; corral en `ubicacion`), lote **abierto** de la misma finca y especie (`loteId` → evento `INCORPORACION`: suma animales y pondera el peso promedio y el de ingreso) o **venta al destete** (`precioUsd`, `comprador`, `guiaMovilizacion`: crea el lote y le registra la VENTA, así sale en finanzas y en notas de entrega). Ids derivados del id del destete (`LoteService.idDerivado`): reenviar no duplica. El backend guarda `loteId`, `loteCodigo` y `loteNuevo` en el destete.
- **Anular el destete** deshace la entrada: lote nuevo sin otros registros → se anula su INGRESO; lote abierto → se anula la INCORPORACION (409 si ya salieron esos animales). No se anula si la cerda volvió a parir (409). La INCORPORACION no se anula desde el lote. Economía del lote: avisa "lechones nacidos en la granja" en vez de "falta la compra".
- **Ficha de la hembra** (`reproduccion`, `ReproduccionHembra` al leer, todas las especies): parto probable (último servicio + gestación: bovino 283, cerdo 114, cabra 150, oveja 147 días), días de gestación, celos servidos. Solo cerdas: camada al pie y días de lactancia, días sin servir desde el destete, destete→servicio, nacidos totales y vivos por parto, destetados por parto, mortalidad en lactancia, intervalo entre partos, destetados por cerda por año.
- `EventoAnimal` y `EventoLote` truncan `fecha` y `registrado_en` a microsegundos al crearse: PostgreSQL **redondea** los nanosegundos y el mismo evento leído de la BD podía quedar después que otro en memoria con la misma fecha (la venta al destete salía antes que el ingreso del lote). Además, en `ProyeccionLote`, a igual fecha las entradas (INGRESO, INCORPORACION) van antes que el resto.
### Una sola puerta para agregar animales (app)
- Decisión del usuario (dic 2026): en la finca, el botón **Agregar** (`produccion/agregar_sheet.dart`) pregunta la especie. Ganado, cabras y ovejas van uno por uno; aves y patos, en lote; los **cerdos** preguntan "Uno por uno (con arete)" (cerdas, verracos o pocos cerdos) o "En grupo (lote)" (engorde, levante, lechones comprados). Abre `mostrarNuevoAnimal(especieId:)` o `NuevoLoteSheet(especieId:)` con la especie ya fijada. El ícono de Lotes sigue para ver la lista de lotes.

### Reproducción de aves — hecha (`produccion`, lotes)
- **Migración V25**: propósitos `REPRODUCTORAS` (gallos y gallinas con huevo fértil) y `PATIO` (criollas de patio, doble propósito) — `lote.proposito` pasa a varchar(15) —; tipos `INCUBACION` y `ECLOSION` en `evento_lote`. Sin columnas nuevas: los gallos y los huevos para incubar van en `datos`.
- **Propósitos por especie** (`LoteService.validarProposito`): cerdos ENGORDE/LEVANTE; gallina ponedora y pato ponedor POSTURA/LEVANTE/REPRODUCTORAS/PATIO; pollo y pato de engorde ENGORDE/LEVANTE/REPRODUCTORAS/PATIO. `Proposito.ponedor()` (recoge y vende huevos, retiro de huevo, sin conversión) y `conGallos()` (REPRODUCTORAS, PATIO).
- **Gallos**: `machos` en el alta (≤ cantidad, solo con gallos), en la DIVISION y en las salidas (MORTALIDAD, DESCARTE, VENTA: "de ellos, gallos"). `ProyeccionLote` lleva `machos` (no puede quedar negativo). Indicadores `machos`/`hembras`; la postura se mide sobre las hembras.
- **Huevo fértil**: `PRODUCCION_HUEVOS` con `datos.incubables` (solo con gallos, ≤ sanos): no son huevo de mesa (no entran a la existencia para la venta) y quedan en `huevosIncubables`.
- **Incubación** (`INCUBACION`, solo aves): `cantidad` = huevos, `metodo` INCUBADORA o CLUECA (`cluecas` opcional, solo clueca), `comprados=true` = huevos fértiles comprados (no salen de los apartados; si no, faltar apartados → 400). Nacen a los 21 días (gallina) o 28 (pato) (`Especie.diasIncubacion`).
- **Nacimiento** (`ECLOSION`, `datos.incubacionId`; `cantidad` = nacidos, puede faltar = 0; `infertiles` ≤ puestos − nacidos): uno por incubación (409), posterior a la puesta. Los nacidos entran (`LoteService.recibirCrias`, el mismo mecanismo del destete de cerdas) a un **lote nuevo** (código opcional, por defecto `<código>-N<aaaammdd>`; propósito según la especie, LEVANTE por defecto; peso por pollito ≤ 5 kg), a un **lote abierto** de la finca y especie, incluido **el mismo** (el patio cría con la clueca), o se **venden al nacer** (`precioUsd`, `comprador`: lote nuevo + VENTA). Ids derivados del id del nacimiento. Se permite con el lote cerrado.
- **Anular**: la incubación no se anula con su nacimiento vigente (409); anular el nacimiento deshace la entrada como el destete (409 si el lote nuevo ya tiene registros, p. ej. la venta). La INCORPORACION de un nacimiento no se anula desde el lote.
- **Ficha**: `incubaciones` (fecha, método, huevos, nacimiento probable, nacidos, % nacimiento = nacidos ÷ puestos, % fertilidad si se contaron los infértiles, lote o vendidos) e indicador `nacimientoPct` del lote. Economía del lote nacido: aviso "Nacidos en la granja (lote X)" en vez de "falta la compra".
- App: alta del lote con chips de propósito y "De ellos, gallos"; en la ficha, tarjeta Gallos y panel **Incubación** (`lotes/incubacion_sheet.dart`: `IncubarSheet` y `NacimientoSheet`, offline con `enviarConCola`); en el registro, "Apartados para incubar" y "De ellos, gallos".

### Trabajo sin conexión — hecho (Flutter)
- **`core/offline.dart` (`Offline`)**: copia local de lo leído y cola de lo registrado. Almacén intercambiable `AlmacenLocal`: `AlmacenDrift` (SQLite vía `drift_flutter`, **sin generación de código**: dos tablas con SQL a mano en `core/almacen_drift.dart`) en teléfono y escritorio; `AlmacenMemoria` en web y tests.
- **Lectura**: `api.leer(ruta)` = GET que guarda la respuesta; sin señal devuelve la última copia (por usuario) y la franja avisa "datos de las hh:mm". Usarlo en pantallas de campo; finanzas sigue con `get` (asume conexión).
- **Escritura**: `api.enviarConCola(ruta, cuerpo, descripcion:, animalId:)`. Solo para registros **idempotentes** (cuerpo con `id` o `loteId`): eventos del animal (incluida la anulación), aplicaciones sanitarias y el **alta de animales**. Sin señal devuelve `EnCola` y la pantalla avisa con `avisarEnCola`. Gastos, crear rodeos y peso por foto exigen conexión.
- **Alta sin señal**: `AnimalRequest.id` opcional lo genera la app (`animal.id` ya no lo genera Hibernate: se asigna en el constructor). Un reenvío con el mismo id devuelve la ficha del animal ya creado (mismo cliente y mismo arete; si no, 409). Los eventos que se registren después van detrás en la cola con ese id. La lista del hato muestra las altas en cola ("Alta pendiente") o rechazadas, y se recarga cuando se envían. Tocar un alta en cola abre una **ficha local** (`AnimalDetalle.local`, armada con el cuerpo del alta; aviso `AvisoFichaLocal`) para registrarle eventos, que van a la cola detrás del alta; sin QR, traslado, foto, peso por foto ni economía hasta que el servidor la tenga. Al llegar la ficha real reemplaza a la local.
- **Envío**: en orden de registro; cualquier respuesta del servidor tras estar sin señal dispara el envío, además de un reintento cada 30 s y el botón "Enviar ahora". Sin señal, 401 o 5xx cortan la ronda (no se desordena); otros 4xx quedan como **rechazados** con el motivo y se pueden descartar.
- **Sesión**: el perfil se guarda junto al token; sin señal la app abre con la última sesión. Al cerrar sesión se borra la copia de lectura pero **no** la cola (se envía cuando ese usuario vuelva a entrar).
- UI: `features/offline/barra_sincronizacion.dart`, montada una vez en `MaterialApp.builder` (usa `AgroApp.navegador` para abrir la cola). La ficha del animal muestra sus registros pendientes y se recarga cuando se envían.
- Pendiente: service worker para abrir la web sin señal.

### Gestión de usuarios — hecha
- **Migración V8**: `usuario.version_sesion` y `debe_cambiar_clave`; función `auth_estado_sesion(uuid)` (SECURITY DEFINER, segunda y última puerta sin tenant junto con `auth_buscar_usuario`).
- **Revocación**: el JWT lleva `ver` (versión de sesión). `config.SesionesVigentes` (validador del `JwtDecoder`) rechaza tokens de usuarios desactivados o con versión vieja; caché en memoria de 30 s que se borra al cambiar un usuario en esta instancia. Cambiar rol, desactivar o cambiar clave **sube la versión** (métodos de `Usuario`): no tocar esos campos por otro lado.
- **Invitación sin correo**: el ADMIN crea el usuario y recibe una clave temporal de 10 caracteres (se muestra una vez, no se guarda en claro); al entrar, `debeCambiarClave` obliga a elegir otra (`CambiarClavePage` reemplaza a toda la app). `POST /api/auth/clave` devuelve una sesión nueva y cierra las demás.
- **Reglas**: un solo ADMIN por cuenta (no se crea ni se modifica por la API); OPERADOR/CONSULTA necesitan al menos una finca; GERENTE no lleva asignaciones (ve todas). Las fincas se validan contra el cliente.
- Flutter: `features/usuarios/` (lista, invitar/editar en hoja, clave temporal); menú de cuenta en el encabezado del inicio.
- Pendiente: invitación por email o WhatsApp con enlace, cuando haya un proveedor de envío.

### Peso por foto — hecho (primer uso del servicio de IA)
- **Servicio `ia/`** (Python/FastAPI, solo red interna, puerto 8001): `POST /peso/foto` (multipart `foto`), `GET /salud`. No guarda nada.
  - Silueta con **DeepLabV3-MobileNetV3 de torchvision** (clase VOC "cow"; licencia BSD). **No usar YOLO de Ultralytics (AGPL)**. Los pesos (~45 MB) se bajan la primera vez a `~/.cache/torch`.
  - Escala: **tarjeta con marcador ArUco DICT_4X4_50 id 0 de 18 cm** (PDF en `features/peso_foto/tarjeta_pdf.dart`; los bits del marcador y los 18 cm deben coincidir con `ia/app/medicion.py`).
  - Medidas: filas "de tronco" de la silueta (≥ 55 % del ancho máximo) → profundidad y largo; perímetro ≈ profundidad × 2,65; peso = perímetro² × largo / 10840 (Schaeffer). Devuelve una vista previa JPEG (base64) con lo medido. Sin tarjeta o sin animal → 422 con el motivo.
- **Backend**: puerto `ia.EstimadorPesoFoto` + `EstimadorPesoHttp` (HTTP/1.1 obligatorio: el h2c del cliente de Java rompe con uvicorn). `POST /api/animales/{id}/peso-foto` guarda la foto (`archivo` FOTO_PESO) y la estimación (V7 `estimacion_peso`, inmutable, RLS); **no** registra el pesaje.
- **Calibración** (`CalibracionPeso`): pares = (peso por fórmula de cada foto anterior del cliente, pesaje de báscula del mismo animal a ±3 días, PESADA/INGRESO sin `metodo` FOTO y no anulado). 0 pares: fórmula ±20 %; < 8: × mediana real/fórmula; ≥ 8: recta por mínimos cuadrados, rango del error (5–25 %).
- **Confirmación**: evento `PESADA` con `datos.estimacionId` → el backend pone `metodo = FOTO` y copia `pesoMinKg`/`pesoMaxKg`. Sin `metodo` = báscula. Los pesajes por foto **sí** cuentan en peso actual, GDP e índices (marcados en el historial).
- Tests: el contexto de integración usa una IA falsa (`IntegracionBase.medicionIa`); `ia/tests` usa siluetas sintéticas.
- Pendiente: probar con fotos reales de la finca y juntar pares con báscula; foto desde arriba o con profundidad para mejorar la precisión.

### Costo y ganancia por animal — hecho
- **Migración V6**: `animal.costo_inicial_usd` (precio de compra o valor de inventario; editable con `PUT /api/animales/{id}/costo-inicial`, no aplica a nacidos en la finca) y `precio_referencia` (USD/kg en pie por `CategoriaBovina` o `GENERAL`, con RLS).
- **Cálculo** (`reportes.EconomiaAnimalService`, se calcula al leer, nada se guarda):
  - Costo = costo inicial + sanidad aplicada (`datos.costoUsd` de las aplicaciones no anuladas) + parte de los gastos de la finca.
  - Los gastos de cada mes se reparten por **días-animal** de ese mes (alta = primer NACIMIENTO/INGRESO, fin = baja u hoy).
  - **No se reparten** las líneas `MEDICAMENTOS` (ya cuentan al aplicarse) ni `COMPRA_ANIMALES` (es el costo inicial), ni los gastos generales sin finca. Gastos de meses sin animales → `gastosSinRepartirUsd`.
  - **Imputación**: una línea de un animal es toda suya; la de un rodeo se reparte por los días-animal **en ese rodeo** ese mes, según el historial de rodeos (alta con rodeo, `CAMBIO_RODEO` y `TRASLADO` no anulados, las mismas reglas que `ProyeccionAnimal`); la de un lote no entra al hato; la de un activo sigue siendo gasto de la finca (se reparte entre todos).
  - Valor = precio de la VENTA vigente; muerto = 0; activo = peso actual × precio de su categoría (o GENERAL). Lo que falta va en `avisos`, y esos animales se ordenan al final (su ganancia sale inflada).
- Endpoints solo ADMIN/GERENTE: `GET /api/establecimientos/{id}/economia`, `GET /api/animales/{id}/economia`, `GET/PUT /api/precios-referencia`. Ojo: el `?` de jsonb choca con los parámetros de `JdbcClient`; usar `->> 'x' IS NOT NULL`.
- Flutter: `features/economia/` (panel en la ficha, pantalla del hato con el ícono de billetes, precios del kilo).
- El historial de rodeos sale de los eventos (no hay tabla propia); el cambio de finca reparte por días en cada finca (ver "Traslado entre fincas propias").

### Foto y QR del arete — hecho
- **Migración V5**: tabla `archivo` (metadatos, RLS, sin `UPDATE`: otra foto = otro archivo) y `animal.foto_id` (no es proyección; lo cambia `IdentificacionAnimalService`).
- **Almacén**: puerto `archivos.AlmacenArchivos` con `AlmacenLocal` (carpeta `agro.archivos.directorio`, por defecto `backend/datos/archivos`, fuera de git). Para la nube, otra implementación; la BD guarda solo la clave `<clienteId>/<archivoId>.jpg`. La factura escaneada de la 5a debe reusar esto (`Archivo.Proposito.FACTURA`).
- **Fotos**: JPG/PNG ≤ 10 MB; el tipo se verifica por los bytes; miniatura JPEG de 320 px girada según el EXIF (`Imagenes`, solo JDK). `GET /api/archivos/{id}[?miniatura=true]` con caché `private, immutable`. La app las baja con el token (`ApiClient.bytes`) y las cachea en memoria; no usar `Image.network`.
- **QR**: contenido = `<agro.qr.url-base>/#/a/<qrToken>` (`AnimalDetalle.qrUrl`). `GET /api/animales/qr/{token}` solo resuelve dentro del mismo cliente (un vecino que encuentra el arete recibe 404). En web, abrir esa URL lleva a la ficha tras iniciar sesión (`qrPendiente` en `main.dart` → `ShellPage`). No hay ficha pública todavía.
- **Etiquetas**: `GET /api/establecimientos/{id}/etiquetas-qr[?rodeoId=]` y PDF carta de 15 etiquetas (`features/identificacion/etiquetas_pdf.dart`, paquetes `pdf`/`printing`, Roboto embebida en `assets/fuentes` porque las fuentes base del PDF no traen ñ).
- Lector: `mobile_scanner` (`EscanerQrPage`, con campo manual para escritorio). Foto: `image_picker` (1600 px, calidad 82). Permisos de cámara declarados en Android e iOS.
- En producción definir `AGRO_QR_URL_BASE` con el dominio real **antes** de imprimir etiquetas: los QR impresos no se pueden cambiar.

### Fase 4 (sanidad) — hecha
- **Migración V4**: tipos `VACUNACION`, `DESPARASITACION`, `TRATAMIENTO`, `REVISION` en `evento_animal`; tabla `producto_sanitario` (botiquín por cliente: retiro carne/leche en días, costo por unidad) con RLS; columnas de proyección en `animal`: `retiro_carne_hasta`, `retiro_leche_hasta`, `condicion_corporal`, `apetito`, `fecha_ultima_revision`.
- **Lo sanitario son eventos del animal** (mismo historial, inmutables, anulables, offline). Las aplicaciones de productos **solo** entran por `POST /api/establecimientos/{id}/sanidad/aplicaciones` (`SanidadService`), que copia al evento el nombre del producto, calcula `retiroCarneHasta`/`retiroLecheHasta` y el costo; `POST /api/animales/{id}/eventos` las rechaza. `REVISION` sí entra por `/eventos`.
- **Aplicación masiva**: a una lista de animales, un rodeo o todo el establecimiento. Id de evento = `UUID.nameUUIDFromBytes(loteId + ":" + animalId)` → reenviar el lote no duplica.
- **Retiro**: la proyección toma el retiro más lejano de las aplicaciones no anuladas. `VENTA` se rechaza (409) mientras dure el retiro de carne.
- **Reproducción**: `SERVICIO` acepta `datos.toroId` (macho de la misma especie); al registrar el `PARTO` con cría, `padre_id` se toma del último servicio con toro. La ficha del macho muestra servicios y crías; la de la hembra, la cría al pie (viva, sin destetar, < 10 meses).
- **Agenda**: `GET /api/establecimientos/{id}/sanidad/agenda?dias=30` → próximas dosis (la última aplicación de cada producto manda; incluye vencidas de 60 días) y animales en retiro. Botiquín: `GET/POST /api/sanidad/productos`.
- `AnimalService.registrar(animal, evento, usuario)` es el núcleo reutilizable (propagación MANDATORY, sin armar la ficha); `registrarEvento` es el endpoint público.
- Flutter: `features/sanidad/` (pantalla Sanidad, formulario de aplicación, alta de producto); panel Salud en la ficha. Ojo: el tema da ancho completo a `FilledButton`; dentro de una `Row` hay que pasarle `minimumSize`.

### Fase 5a — hecha (finanzas internas)
- **Migración V3**: `contacto`, `comprobante` (tipo COMPRA; VENTA reservado para la 5b) e `item_comprobante`, con RLS. La BD niega `DELETE` sobre comprobantes y `UPDATE`/`DELETE` sobre sus líneas: un gasto se **anula** con motivo, nunca se borra ni se edita.
- **Montos**: cada línea guarda `monto` (moneda del comprobante, con IVA 0/8/16/31) y `monto_usd` (VES ÷ tasa BCV del comprobante). Todos los reportes suman `monto_usd`. La tasa BCV se escribe a mano (la app propone la última usada); integrar la publicación del BCV queda pendiente.
- **Duplicados**: índice único parcial impide cargar dos veces la misma factura (proveedor + número) mientras esté vigente.
- **Ventas**: no hay tabla propia todavía; salen de los eventos `VENTA` de `evento_animal` y `VENTA`/`VENTA_HUEVOS` de `evento_lote` (`datos.precioUsd`, `comprador`, `guiaMovilizacion`), sin los anulados. La 5b les dará comprobante fiscal.
- **Acceso**: todo `FinanzasController` es `hasAnyRole('ADMIN','GERENTE')`. Un gasto puede ser "general" (`establecimiento_id` NULL); al filtrar por finca los generales no aparecen.
- **Compartido**: `reportes.Periodo` (semana/mes/año, rangos) lo usan finanzas e índices de peso; `tenant.Rif.normalizar`.
- Endpoints: `GET/POST /api/contactos`, `GET/POST /api/finanzas/gastos`, `GET /api/finanzas/gastos/{id}`, `POST /api/finanzas/gastos/{id}/anular`, `POST /api/finanzas/gastos/{id}/factura`, `GET /api/finanzas/tasa-reciente`, `GET /api/finanzas/ventas`, `GET /api/finanzas/resumen?periodo=&establecimientoId=`.
- Flutter: `features/finanzas/` y navegación inferior Fincas/Finanzas (`features/shell_page.dart`). Números: usar siempre `leerNumero` (acepta "1.500", "0.5" y "1.234,5") y `formatearMonto` para dinero.
- **Notas de entrega (V23)** — decisión del usuario (dic 2026): mientras no haya máquina fiscal ni imprenta digital, las ventas se respaldan con notas de entrega **no fiscales** (leyenda "Documento no fiscal. No sustituye a la factura." en la app y el PDF). `nota_entrega` (número correlativo **por cuenta**, `NE-000001`, con `pg_advisory_xact_lock` para no repetir ni saltar; copia del receptor al emitir; `tasa_bcv` opcional solo para mostrar Bs) y `nota_entrega_item` (una línea por evento VENTA/VENTA_HUEVOS; `anulada` acompaña a la nota y un índice único parcial impide que una venta esté en dos notas vigentes). `finanzas.NotaEntregaService` (JdbcClient): ventas de **una** finca, con precio (400), no anuladas (400), sin otra nota vigente (409); idempotente por `id`. No cambia el balance (las ventas ya cuentan por sus eventos). Anular la nota libera sus ventas; el número no se reutiliza. Anular una **venta** con nota vigente → 409 (`GuiasDeVenta.verificarSinNotaDeEntrega`, en animales y lotes). `GET /api/finanzas/ventas` trae `notaId`/`notaNumero`. App: pestaña **Notas** en Finanzas (`finanzas/notas_entrega.dart`: nueva nota con las ventas sin nota, ficha, PDF carta con firmas de entrega y recibido vía `printing`, anulación); el cliente se crea desde la hoja (`DialogoContacto` con `cliente: true`). Cuando llegue la 5b, la factura reemplaza a la nota (no se convierte).
- **Cabos sueltos de la 5a — hechos (V12)**:
  - **Imputación por línea**: `item_comprobante.rodeo_id`/`animal_id`/`lote_id`/`activo_id` (como mucho uno; `Destino` en la API con `destino` + `destinoId`). Solo en gastos de una finca y a algo de **esa** finca (si no, 400). `finanzas.ImputacionGastos` valida y resuelve nombres con SQL (no con los servicios de producción/activos, para no crear un ciclo) y arma `GastosImputados` para las fichas del activo y del lote (solo ADMIN/GERENTE; null para el resto).
  - **IGTF**: `pagoDivisas` + `baseIgtf` opcional (≤ total con IVA; vacío = todo el total). Se agrega una línea `es_igtf` de IMPUESTOS del 3 % (`GastoService.ALICUOTA_IGTF`, igual a `alicuotaIgtf` en la app); así cuenta en todos los reportes sin tocarlos. Si todas las líneas van al mismo destino, el IGTF también. `comprobante.base_igtf` guarda la base.
  - **Factura**: `POST /api/finanzas/gastos/{id}/factura` (multipart `archivo`): JPG/PNG (con miniatura) o PDF (por los bytes `%PDF-`), ≤ 10 MB; reemplaza la anterior (`comprobante.factura_id`). No en gastos anulados (409). `GET /api/archivos/{id}` de una FACTURA solo para ADMIN/GERENTE (404 al resto). App: `features/finanzas/factura.dart` (cámara, galería o PDF con `file_picker`; visor `PdfPreview` de `printing`).

## Qué NO hacer

- No construir microservicios "por si acaso" fuera de los 3 puertos ya identificados.
- No construir streaming de video propio para cámaras — integrar vía RTSP/NVR o API del fabricante, priorizando snapshots/clips sobre video en vivo en v1.
- No construir simulador de drones ni procesamiento de imágenes aéreas propio — integrar con herramientas de terceros (DJI Terra, Pix4D, DroneDeploy) que ya generan ortomosaicos georreferenciados importables a PostGIS.
- No intentar homologar máquina fiscal o firma digital SENIAT desde cero — integrar con un proveedor de imprenta digital autorizada ya habilitado.

---

## Diseño de interfaz (Flutter)

Dirección: **simple, sobrio y automático, con algo de vidrio y hierbas.**

- **Automático**: `ThemeMode.system` — claro/oscuro sigue al sistema operativo. No agregar selector de tema salvo que se pida.
- **Sobrio**: una sola familia tipográfica (la del sistema), un color de acento (verde hierba `#2F6B3A` en claro / `#9CCF9F` en oscuro), mucho espacio, sin sombras pesadas ni gradientes chillones. Escala de espaciado 4/8/16/24/32 (`AgroEspacio`).
- **Vidrio**: `PanelVidrio` (`lib/ui/vidrio.dart`) = blur 18 + relleno translúcido + borde fino. Solo para paneles y tarjetas principales; no anidar vidrio dentro de vidrio ni usarlo en cada control.
- **Hierbas**: `FondoHierbas` (`lib/ui/fondo_hierbas.dart`) pinta degradado + halos verdes + franja de hierba y ramitas con `CustomPainter` (sin imágenes, estático, sin animación). Toda pantalla de primer nivel va sobre este fondo.
- Accesibilidad: contraste ≥ 4.5:1 en texto, objetivos táctiles ≥ 48 px, `tooltip` en botones de solo icono, errores en línea (no solo snackbar), `autofillHints` en formularios.
- Estados siempre visibles: cargando, vacío (con acción sugerida), error (con "Reintentar").
- Textos de UI en español de Venezuela; números en formato `1.500,5`.

Tokens y tema: `frontend/lib/ui/tema.dart`. Antes de crear un color o un radio nuevo, usar los existentes.

## Estado actual y decisiones de implementación

### Fase 1 — hecha
- **Migraciones**: Flyway en `backend/src/main/resources/db/migration`. No existe `schema.sql`: la fuente de verdad son las migraciones `V<n>__*.sql`. Nunca editar una migración ya aplicada; crear una nueva.
- **Dos roles de BD**: Flyway corre con el rol dueño (superusuario en dev; en prod un rol con `BYPASSRLS`). La app se conecta como `agro_app` (`NOBYPASSRLS`), creado por V1. Las tablas tienen `ENABLE` + `FORCE ROW LEVEL SECURITY` y la política `aislamiento_cliente` usa `app_cliente_actual()`.
- **SET LOCAL por transacción**: `config.TenantAwareJpaTransactionManager` ejecuta `set_config('app.current_cliente_id', <cid>, true)` al iniciar cada transacción. Por eso `spring.jpa.open-in-view=false` y **todo acceso a datos debe ir dentro de `@Transactional`** (los repositorios de Spring Data ya lo hacen).
- **Tenant activo**: `config.TenantContext` lo toma del claim `cid` del JWT. Para flujos sin usuario (registro) usar `TenantContext.ejecutarComo(clienteId, ...)`.
- **Login sin tenant**: la búsqueda por email usa la función `SECURITY DEFINER auth_buscar_usuario(email)`; es la única puerta que salta la RLS. No agregar otras sin una razón fuerte.
- **Doble filtro**: además de la RLS, los repositorios filtran explícitamente por `clienteId` (ej. `findByClienteIdOrderByNombre`).
- **JWT**: HS256 vía Nimbus (`spring-boot-starter-security-oauth2-resource-server`), claims `sub` (usuario), `cid` (cliente), `rol`. Roles: `ADMIN`, `GERENTE` (ven todos los establecimientos), `OPERADOR`, `CONSULTA` (solo los asignados en `usuario_establecimiento`).
- **Errores**: ProblemDetail (RFC 9457); el frontend muestra `detail`.

### Endpoints
| Método | Ruta | Acceso |
|---|---|---|
| POST | `/api/auth/registro` | público — crea cliente + usuario ADMIN |
| POST | `/api/auth/login` | público |
| GET | `/api/auth/yo` | autenticado |
| GET | `/api/establecimientos` | autenticado (filtra por rol) |
| POST | `/api/establecimientos` | ADMIN, GERENTE |
| GET | `/api/tipos-bioma` | autenticado |
| GET | `/api/especies` · `/api/razas?especieId=1` | autenticado |
| GET/POST | `/api/establecimientos/{id}/rodeos` | lectura según acceso; crear: ADMIN, GERENTE |
| GET | `/api/establecimientos/{id}/animales[?incluirBajas=true]` | acceso al establecimiento |
| GET | `/api/establecimientos/{id}/animales/pagina?desde=&tamano=&q=&categoria=` | acceso; página del hato con totales de la finca |
| POST | `/api/establecimientos/{id}/animales` | acceso + escritura (no CONSULTA) |
| GET | `/api/animales/{id}` | ficha completa + historial |
| POST | `/api/animales/{id}/eventos` | acceso + escritura; devuelve la ficha recalculada |
| POST | `/api/establecimientos/{id}/ventas-animales` | acceso + escritura; venta de varios animales, todo o nada (idempotente por `id`) |
| POST | `/api/establecimientos/{id}/traslados` | escritura en origen y destino; traslado a otra finca propia, todo o nada (idempotente por `id`) |
| POST | `/api/animales/{id}/foto` (multipart `foto`) | acceso + escritura; devuelve la ficha |
| GET | `/api/animales/qr/{qrToken}` | ficha por el QR del arete (mismo cliente) |
| GET | `/api/establecimientos/{id}/etiquetas-qr[?rodeoId=]` | datos de la hoja de etiquetas |
| GET | `/api/archivos/{id}[?miniatura=true]` | foto (acceso a la finca del archivo) |
| POST | `/api/animales/{id}/peso-foto` (multipart `foto`) | acceso + escritura; estimación (no registra el pesaje) |
| POST | `/api/auth/clave` | autenticado — cambia la clave propia, devuelve sesión nueva |
| PUT | `/api/auth/ajustes` | ADMIN — ajustes de la cuenta (`exigirGuiaVenta`), devuelve el perfil |
| GET/POST | `/api/usuarios` | ADMIN — listar / invitar (devuelve `claveTemporal`) |
| PUT | `/api/usuarios/{id}` | ADMIN — rol, `activo`, `establecimientoIds` |
| POST | `/api/usuarios/{id}/clave-temporal` | ADMIN — clave olvidada |
| GET | `/api/establecimientos/{id}/lotes[?incluirCerrados=true]` | acceso al establecimiento |
| POST | `/api/establecimientos/{id}/lotes` | acceso + escritura; crea el lote y su INGRESO |
| GET | `/api/lotes/{id}` | ficha del lote: indicadores + historial |
| POST | `/api/lotes/{id}/eventos` | acceso + escritura; devuelve la ficha recalculada |
| POST | `/api/lotes/{id}/division` | escritura (y en el destino); parte del lote a un lote nuevo, devuelve el nuevo (idempotente por `id`) |
| GET | `/api/establecimientos/{id}/pastoreo` | panel: potreros con estado, rodeos y agua |
| POST | `/api/establecimientos/{id}/potreros` · PUT `/api/potreros/{id}` | escritura; `vertices` [[lat,lng]…] |
| GET | `/api/potreros/{id}` | ficha: historial de pastoreo, agua, promedios |
| POST | `/api/establecimientos/{id}/pastoreo/movimientos` | escritura; mueve o saca un rodeo (idempotente) |
| POST | `/api/pastoreo/{registroId}/anular` | escritura; solo la estadía actual |
| POST | `/api/establecimientos/{id}/fuentes-agua` · PUT `/api/fuentes-agua/{id}/estado` | escritura |
| GET | `/api/fuentes-agua/{id}/historial` | lectura; cambios de estado y días del último año |
| GET/POST | `/api/establecimientos/{id}/activos` | lectura según acceso; crear: ADMIN, GERENTE |
| GET/PUT | `/api/activos/{id}` | ficha con bitácora; editar o dar de baja: ADMIN, GERENTE |
| POST | `/api/activos/{id}/registros` · `/api/activos/registros/{id}/anular` | escritura; idempotente por `id` |
| POST | `/api/activos/{id}/traslado` | ADMIN, GERENTE — a otra finca propia (escritura en las dos) |
| GET/POST | `/api/establecimientos/{id}/alquileres` | ADMIN, GERENTE — saldos por cobrar/pagar |
| GET | `/api/alquileres/{id}` · PUT `/api/alquileres/{id}/fin` · POST `/api/alquileres/{id}/anular` | ADMIN, GERENTE |
| POST | `/api/alquileres/{id}/movimientos` · `/api/alquileres/movimientos/{id}/anular` | ADMIN, GERENTE — cargo o pago |
| GET/POST | `/api/establecimientos/{id}/guias[?incluirAnuladas=&animalId=&loteId=]` | lectura según acceso; alta: escritura (idempotente por `id`) |
| GET | `/api/guias/{id}` · POST `/api/guias/{id}/anular` · POST `/api/guias/{id}/documento` (multipart `archivo`) | lectura / escritura |
| GET/POST | `/api/finanzas/notas[?establecimientoId=&incluirAnuladas=]` | ADMIN, GERENTE — notas de entrega no fiscales (alta idempotente por `id`) |
| GET | `/api/finanzas/notas/{id}` · POST `/api/finanzas/notas/{id}/anular` | ADMIN, GERENTE |
| GET | `/api/establecimientos/{id}/indicadores/peso?periodo=SEMANA\|MES\|ANIO[&rodeoId=][&categoria=VACA…]` | índices de pesaje por periodo |

### Índices de pesaje
- `IndicadoresPesoService`: `time_bucket` de TimescaleDB (zona America/Caracas) sobre `evento_animal`. La GDP de cada pesaje se mide contra el pesaje **anterior del mismo animal** (`lag` por animal, aunque caiga fuera del rango). Excluye anulados. Serie continua: 12 semanas, 12 meses o 5 años; los periodos vacíos van con nulls.
- El **peso al nacer** no cuenta en pesajes, animales ni peso promedio (bajaba el promedio del hato), pero sí es el punto de partida de la GDP del becerro.
- El filtro `categoria` usa la categoría **actual** de cada animal (se calcula en Java con `CategoriaBovina`, no en SQL, para no duplicar las reglas). En la vista anual una vaca de hoy aparece también en los años en que era novilla; la pantalla lo aclara.
- Flutter: `ui/graficas.dart` (columnas y línea con `CustomPainter`, sin librerías). Reglas: una serie por gráfica (nunca doble eje), columnas ≤ 24 px con 4 px de redondeo, línea 2 px, etiqueta solo en el último valor, tooltip con hover/toque/teclado, y **siempre una vista de tabla** equivalente. Colores en `ColoresGrafica`, validados con el validador de paleta de la skill dataviz (claro `#5FA36A`/`#23743A`, oscuro `#2F6F3E`/`#5DB06B`); no cambiarlos sin volver a validar.
- Las tarjetas de indicadores usan el último periodo que tiene **ese** dato (a principio de mes el periodo en curso puede no tener GDP todavía).

### Fase 2 — hecha (bovinos, manejo individual)
- **Migración V2**: `especie` (las 8 especies con `manejo_individual` / `manejo_lote`), `raza` (global con `cliente_id NULL` + propias), `rodeo`, `animal`, `evento_animal`.
- **`evento_animal`** es hypertable (chunks de 3 meses, PK `(id, fecha)`), con RLS. **Inmutable en la BD**: `agro_app` no tiene `UPDATE`/`DELETE`. Las correcciones se hacen con un evento `ANULACION` (`datos.eventoId`), nunca editando.
- **Estado derivado**: las columnas de proyección de `animal` (`estado`, `peso_actual_kg`, `estado_reproductivo`, `numero_partos`, `rodeo_id`, `destetado`, `fecha_baja`…) las recalcula `ProyeccionAnimal` **desde el historial completo** en cada evento, nunca de forma incremental: así un evento offline con fecha anterior deja el estado correcto. No escribir esas columnas desde otro lugar.
- **Categoría bovina** (`CategoriaBovina`: becerro/a, maute/a, novillo/a, toro, vaca) se calcula **al leer**, porque depende de la edad.
- **Inventario inicial**: las hembras compradas o de inventario pueden traer `partosPrevios` en el alta (va en `datos` del INGRESO); sin eso, una vaca adulta saldría como novilla.
- **Idempotencia offline**: el cliente puede mandar el `id` del evento; un reintento con el mismo id devuelve la ficha sin duplicar. Flutter ya genera el id (`core/uuid.dart`).
- **`datos` (jsonb)** se filtra con una lista blanca de claves por tipo de evento (`AnimalService.DATOS_PERMITIDOS`). Al agregar un dato nuevo, agregarlo ahí.
- **Autorización por establecimiento**: `establecimiento.AccesoEstablecimiento` (`verificarLectura` / `verificarEscritura`). Todo módulo de campo nuevo debe pasar por ahí; responde 404 si el establecimiento es ajeno o no está asignado.
- **Flutter**: detalle del establecimiento (resumen del hato con filtros por categoría, búsqueda), ficha del animal (indicadores: peso, GDP, reproducción; historial con anulación), alta de animal (con creación de rodeo) y registro de eventos por tipo. Las listas largas usan `FilaTranslucida` (sin blur) en vez de `PanelVidrio`.

### Hato por páginas — hecho
- `GET /api/establecimientos/{id}/animales/pagina?desde=&tamano=&q=&categoria=&incluirBajas=` (`AnimalService.pagina`): búsqueda (identificación o nombre) y categoría (etiqueta o código) en el servidor; `total` = los que cumplen el filtro; `activos`, `prenadas` y `porCategoria` son de la finca entera (el panel de resumen). La categoría se sigue calculando en Java (depende de la edad), así que se leen todas las filas y se pagina en memoria: lo caro era el JSON y dibujar miles de filas en el teléfono.
- App: la lista del hato pide de a 100 con "Mostrar más (N restantes)"; la búsqueda espera 350 ms y va al servidor (mientras carga se sigue viendo la página anterior). La selección de "elegir varios" guarda las referencias, así que sobrevive a la búsqueda. El listado completo (`/animales`) se mantiene para los selectores (guías, imputación, toro del servicio).

## Cómo correr

Requisitos: JDK 21, Maven, Flutter, Docker Desktop.

```bash
docker compose up -d                      # PostgreSQL 17 + PostGIS + TimescaleDB en :5434 (5432 lo toma WSL)
cd backend && mvn spring-boot:run         # API en :8080 (aplica migraciones al arrancar)
cd backend && mvn test                    # tests de integración con Testcontainers (requiere Docker)
cd frontend && flutter run -d chrome      # o -d windows / un emulador Android
cd ia && python -m venv .venv && .venv/Scripts/pip install -r requirements.txt --extra-index-url https://download.pytorch.org/whl/cpu
cd ia && .venv/Scripts/python -m uvicorn app.main:app --port 8001   # servicio de IA (peso por foto)
cd ia && .venv/Scripts/python -m pytest
```

- Variables de entorno del backend (con valores por defecto para dev): `AGRO_DB_URL`, `AGRO_DB_APP_USER`, `AGRO_DB_APP_PASSWORD`, `AGRO_DB_OWNER_USER`, `AGRO_DB_OWNER_PASSWORD`, `AGRO_JWT_SECRET` (obligatorio fuera de dev, ≥ 32 bytes), `AGRO_CORS_ORIGENES`, `AGRO_ARCHIVOS_DIR`, `AGRO_QR_URL_BASE`, `AGRO_IA_URL` (por defecto `http://localhost:8001`).
- Frontend: URL de la API con `--dart-define=API_URL=...` (por defecto `localhost:8080`; en emulador Android `10.0.2.2:8080`).
- En Windows, Flutter con plugins requiere **Modo de desarrollador** activado (`start ms-settings:developers`).
- Stack real: Spring Boot 4.2 (Java 21, Hibernate 7, Jackson 3), Flutter 3.x / Dart 3.13.
