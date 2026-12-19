import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'core/background_worker.dart';
import 'core/notification_service.dart';
import 'core/theme.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'es_MX';
  await initializeDateFormatting('es_MX');
  await NotificationService.instance.initialize();
  await BackgroundWorker.initialize();
  runApp(const SnapRollApp());
}

class SnapRollApp extends StatelessWidget {
  const SnapRollApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppState()..init(),
      child: MaterialApp(
        title: 'SnapRoll',
        debugShowCheckedModeBanner: false,
        theme: buildSrTheme(),
        locale: const Locale('es', 'MX'),
        home: const _RootGate(),
        builder: (context, child) {
          return MediaQuery.withClampedTextScaling(
            minScaleFactor: 0.9,
            maxScaleFactor: 1.18,
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  bool? _welcomeAccepted;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _loadWelcome();
  }

  Future<void> _loadWelcome() async {
    final state = context.read<AppState>();
    final accepted = await state.loadGlobalWelcomeAccepted();
    if (!mounted) return;
    setState(() => _welcomeAccepted = accepted);
  }

  Future<void> _acceptWelcome() async {
    if (_asking) return;
    setState(() => _asking = true);
    final state = context.read<AppState>();
    try {
      await state.saveGlobalWelcomeAccepted(notifications: true);
    } catch (_) {}
    if (!mounted) return;
    // Avanza primero para que la app nunca se quede bloqueada en esta pantalla.
    setState(() {
      _welcomeAccepted = true;
      _asking = false;
    });
    // Pide permisos del sistema (notificaciones y ubicación).
    try {
      await state.requestNotificationPermission().timeout(
        const Duration(seconds: 12),
      );
    } catch (_) {}
    try {
      await state
          .reportLocation(requestPermission: true)
          .timeout(const Duration(seconds: 20));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    final Widget screen;
    if (state.booting || _welcomeAccepted == null) {
      screen = const _SplashScreen();
    } else if (!_welcomeAccepted!) {
      screen = _WelcomeScreen(onAccept: _acceptWelcome, loading: _asking);
    } else if (state.isAuthenticated) {
      screen = const HomeShell();
    } else {
      screen = const LoginScreen();
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(
        key: ValueKey(
          state.booting || _welcomeAccepted == null
              ? 'booting'
              : !_welcomeAccepted!
              ? 'welcome'
              : state.isAuthenticated
              ? 'home'
              : 'login',
        ),
        child: screen,
      ),
    );
  }
}

class _WelcomeScreen extends StatelessWidget {
  const _WelcomeScreen({required this.onAccept, required this.loading});
  final VoidCallback onAccept;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandMark(
                size: 52,
                withText: true,
                light: false,
                textSize: 28,
              ),
              const SizedBox(height: 24),
              const Text(
                'Bienvenido a SnapRoll',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: SrColors.ink,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Antes de comenzar, revisa y acepta lo siguiente:',
                style: TextStyle(
                  fontSize: 13.5,
                  color: SrColors.muted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              _welcomeItem(
                Icons.notifications_active_outlined,
                SrColors.orange,
                'Notificaciones',
                'Al tocar "Aceptar y continuar", el sistema te mostrará la ventana para permitir notificaciones de nuevas asignaciones y cambios de estado.',
              ),
              _welcomeItem(
                Icons.location_on_outlined,
                SrColors.danger,
                'Ubicación (obligatoria)',
                'Por seguridad, la app registra tu ubicación periódicamente mientras tengas sesión activa, incluso cuando no la estés usando. Es obligatoria para poder trabajar.',
              ),
              _welcomeItem(
                Icons.camera_alt_outlined,
                SrColors.teal,
                'Cámara y fotos',
                'Se usan para tomar evidencias y escanear documentos de tus asignaciones.',
              ),
              _welcomeItem(
                Icons.cloud_done_outlined,
                SrColors.info,
                'Uso de datos y conexión',
                'La app sincroniza tus asignaciones, ubicación y evidencias con el servidor de tu empresa. Puede funcionar sin internet y enviará lo pendiente al reconectar.',
              ),
              _welcomeItem(
                Icons.verified_user_outlined,
                SrColors.success,
                'Condiciones de uso',
                'Usa la app solo para el trabajo asignado. La información, ubicación y evidencias que registres son responsabilidad de tu cuenta y de tu empresa.',
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: loading ? null : onAccept,
                  child: loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Aceptar y continuar',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              const Center(
                child: Text(
                  'Puedes cambiar los avisos después en Perfil > Avisos.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: SrColors.mutedSoft),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _welcomeItem(IconData icon, Color color, String title, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SrColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 11.8,
                    color: SrColors.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SrColors.ink,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [SrColors.ink, Color(0xFF0C1719), Color(0xFF102124)],
                ),
              ),
            ),
          ),
          Positioned(
            top: -120,
            right: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    SrColors.cyan.withValues(alpha: 0.16),
                    SrColors.cyan.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandMark(
                  size: 62,
                  withText: true,
                  light: true,
                  textSize: 31,
                ),
                const SizedBox(height: 10),
                const Text(
                  'BY ITSUPPORT',
                  style: TextStyle(
                    color: Color(0xFF8B9AA0),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.4,
                  ),
                ),
                const SizedBox(height: 36),
                SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: SrColors.cyan,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Preparando tu jornada…',
                  style: TextStyle(color: Color(0xFF8B9AA0), fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
