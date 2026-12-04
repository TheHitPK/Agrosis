import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/api.dart';
import 'core/sesion.dart';
import 'features/auth/login_page.dart';
import 'features/identificacion/qr_animal.dart';
import 'features/offline/barra_sincronizacion.dart';
import 'features/shell_page.dart';
import 'features/usuarios/cambiar_clave_page.dart';
import 'ui/fondo_hierbas.dart';
import 'ui/marca.dart';
import 'ui/tema.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final sesion = Sesion(ApiClient())..restaurar();
  // Arete escaneado con la cámara del teléfono: la web abre en …/#/a/<token>.
  qrPendiente = extraerTokenQr(Uri.base.fragment);
  runApp(AgroApp(sesion: sesion));
}

class AgroApp extends StatelessWidget {
  const AgroApp({super.key, required this.sesion});

  final Sesion sesion;

  /// La franja de sincronización está fuera del Navigator y lo usa para abrir la cola.
  static final navegador = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navegador,
      title: 'Agrosis',
      debugShowCheckedModeBanner: false,
      theme: agroTema(Brightness.light),
      darkTheme: agroTema(Brightness.dark),
      themeMode: ThemeMode.system, // automático: sigue al sistema
      locale: const Locale('es', 'VE'),
      supportedLocales: const [Locale('es', 'VE'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Franja de sincronización común a todas las pantallas (fuera del Navigator).
      builder: (context, child) => Column(
        children: [
          Expanded(child: child!),
          BarraSincronizacion(offline: sesion.offline, navegador: navegador),
        ],
      ),
      // La ruta inicial puede ser /a/<token> (QR): siempre se arranca en la raíz y el shell abre la ficha.
      onGenerateInitialRoutes: (_) => [MaterialPageRoute<void>(builder: (_) => _raiz())],
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _raiz()),
    );
  }

  Widget _raiz() => ListenableBuilder(
        listenable: sesion,
        builder: (context, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: switch (sesion.estado) {
            EstadoSesion.iniciando => const _Arranque(key: ValueKey('arranque')),
            EstadoSesion.anonima => LoginPage(key: const ValueKey('login'), sesion: sesion),
            EstadoSesion.activa when sesion.perfil!.debeCambiarClave =>
              CambiarClavePage(key: const ValueKey('clave'), sesion: sesion, obligatoria: true),
            EstadoSesion.activa => ShellPage(key: ValueKey(sesion.perfil!.usuarioId), sesion: sesion),
          },
        ),
      );
}

class _Arranque extends StatelessWidget {
  const _Arranque({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: FondoHierbas(child: Center(child: Marca(tamano: 56, conNombre: false))),
    );
  }
}
