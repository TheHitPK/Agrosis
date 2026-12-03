import 'package:flutter/material.dart';

import '../core/sesion.dart';
import 'establecimientos/inicio_page.dart';
import 'identificacion/qr_animal.dart';
import 'finanzas/finanzas_page.dart';

/// Navegación principal. ADMIN y GERENTE ven además Finanzas; el resto, solo sus fincas.
class ShellPage extends StatefulWidget {
  const ShellPage({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  int _indice = 0;

  @override
  void initState() {
    super.initState();
    final token = qrPendiente;
    if (token != null) {
      qrPendiente = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) abrirAnimalPorQr(context, widget.sesion, token);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final conFinanzas = widget.sesion.perfil!.rol.gestionaEstablecimientos;
    if (!conFinanzas) return InicioPage(sesion: widget.sesion);

    return Scaffold(
      // IndexedStack conserva el estado (scroll, filtros) al cambiar de sección.
      body: IndexedStack(
        index: _indice,
        // HeroMode: la pestaña oculta también tiene botón flotante; sin esto los dos
        // comparten la etiqueta de héroe por defecto y falla la animación al abrir otra pantalla.
        children: [
          HeroMode(enabled: _indice == 0, child: InicioPage(sesion: widget.sesion)),
          HeroMode(enabled: _indice == 1, child: FinanzasPage(sesion: widget.sesion)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _indice,
        onDestinationSelected: (i) => setState(() => _indice = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.grass_outlined), selectedIcon: Icon(Icons.grass), label: 'Fincas'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Finanzas',
          ),
        ],
      ),
    );
  }
}
