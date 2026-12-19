import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'assignment_alerts.dart';
import 'notification_settings.dart';

/// Notificaciones locales de SnapRoll.
///
/// La API no usa Firebase, así que los avisos se generan en el propio teléfono
/// al comparar la lista de asignaciones con la última revisión guardada. Sirve
/// tanto con la app abierta (refresco cada 15 segundos) como con la app cerrada
/// (revisión periódica con Workmanager).
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const String _icon = 'ic_stat_snaproll';
  static const String _sound = 'snaproll_alert';
  static const int _summaryId = 999;
  // v2: fuerza recrear canales (Android 8+ no permite cambiar sonido/importancia
  // de un canal ya creado). Así los equipos que ya tenían el canal silencioso
  // reciben uno nuevo con sonido/heads-up.
  static const String _channelPrefix = 'snaproll_alerts_v2_';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _available = false;

  /// Preferencias vigentes. [AppState] las mantiene sincronizadas.
  NotificationSettings settings = const NotificationSettings();

  int? _pendingAssignmentId;
  void Function(int assignmentId)? _onOpenAssignment;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Prepara el plugin y crea los canales de Android. Es seguro llamarla más de
  /// una vez y nunca lanza: si el teléfono no soporta avisos, la app sigue.
  Future<void> initialize() async {
    if (_initialized) return;

    if (!_isMobile) {
      _initialized = true;
      return;
    }

    try {
      const initialization = InitializationSettings(
        android: AndroidInitializationSettings(_icon),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );

      await _plugin.initialize(
        initialization,
        onDidReceiveNotificationResponse: _handleResponse,
      );

      await _createChannels();

      final launch = await _plugin.getNotificationAppLaunchDetails();
      if ((launch?.didNotificationLaunchApp ?? false) == true) {
        _rememberPayload(launch?.notificationResponse?.payload);
      }
      _available = true;
      _initialized = true;
    } catch (_) {
      // Sin notificaciones la app debe seguir funcionando.
      _available = false;
      _initialized = false;
    }
  }

  /// Crea un canal por combinación de sonido y vibración.
  ///
  /// Android 8+ no permite cambiar el sonido de un canal ya creado, por eso se
  /// usan cuatro canales fijos y cada aviso elige el que corresponde.
  Future<void> _createChannels() async {
    final android = _android;
    if (android == null) return;

    final vibrationPattern = Int64List.fromList(const [0, 260, 140, 260]);

    for (final sound in const [true, false]) {
      for (final vibration in const [true, false]) {
        final label = switch ((sound, vibration)) {
          (true, true) => 'sonido y vibración',
          (true, false) => 'solo sonido',
          (false, true) => 'solo vibración',
          (false, false) => 'silencioso',
        };

        await android.createNotificationChannel(
          AndroidNotificationChannel(
            _channelId(sound: sound, vibration: vibration),
            'Avisos de trabajo ($label)',
            description:
                'Nuevas asignaciones, aprobaciones y trabajos no completados.',
            importance: Importance.max,
            playSound: sound,
            sound: sound
                ? const RawResourceAndroidNotificationSound(_sound)
                : null,
            enableVibration: vibration,
            vibrationPattern: vibration ? vibrationPattern : null,
            showBadge: true,
            enableLights: true,
            ledColor: const Color(0xFF00DBE9),
          ),
        );
      }
    }
  }

  String _channelId({required bool sound, required bool vibration}) =>
      '$_channelPrefix${sound ? 1 : 0}${vibration ? 1 : 0}';

  /// Pide permiso de notificaciones (Android 13+ e iOS). Devuelve si quedó
  /// concedido. En versiones anteriores de Android el permiso es implícito.
  Future<bool> requestPermission() async {
    await initialize();
    if (!_available) return false;

    try {
      if (Platform.isAndroid) {
        final granted = await _android?.requestNotificationsPermission();
        return granted ?? true;
      }
      if (Platform.isIOS) {
        final granted = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true);
        return granted ?? false;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  /// Indica si Android permite que el canal actual genere una alerta visible.
  Future<bool> areNotificationsEnabled() async {
    await initialize();
    if (!_available) return false;
    if (!Platform.isAndroid) return true;

    try {
      final android = _android;
      if (android == null) return false;

      final appEnabled = await android.areNotificationsEnabled();
      if (appEnabled != true) return false;

      final channels = await android.getNotificationChannels();
      if (channels == null || channels.isEmpty) return true;

      final channelId = _channelId(
        sound: settings.sound,
        vibration: settings.vibration,
      );
      for (final channel in channels) {
        if (channel.id != channelId) continue;
        return channel.importance.value >= Importance.high.value &&
            (!settings.sound || channel.playSound);
      }
      // Canal no encontrado todavía (se crea al iniciar): no bloquear.
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Muestra los avisos detectados.
  ///
  /// Si hay un solo cambio se abre directo el trabajo al tocar la notificación.
  /// Si hay varios se muestra un resumen para no encadenar varios sonidos.
  Future<void> showAssignmentAlerts(
    List<AssignmentAlert> alerts, {
    NotificationSettings? options,
  }) async {
    if (alerts.isEmpty) return;
    await initialize();
    if (!_available) return;

    final config = options ?? settings;
    final details = _details(config);

    try {
      if (alerts.length == 1) {
        final alert = alerts.first;
        await _plugin.show(
          1000 + alert.assignmentId,
          alert.title,
          alert.message,
          NotificationDetails(
            android: AndroidNotificationDetails(
              _channelId(sound: config.sound, vibration: config.vibration),
              'Avisos de trabajo',
              channelDescription:
                  'Nuevas asignaciones, aprobaciones y trabajos no completados.',
              icon: _icon,
              importance: Importance.max,
              priority: Priority.max,
              category: AndroidNotificationCategory.message,
              visibility: NotificationVisibility.public,
              ticker: alert.title,
              playSound: config.sound,
              sound: config.sound
                  ? const RawResourceAndroidNotificationSound(_sound)
                  : null,
              enableVibration: config.vibration,
              vibrationPattern: config.vibration
                  ? Int64List.fromList(const [0, 260, 140, 260])
                  : null,
              enableLights: true,
              ledColor: const Color(0xFF00DBE9),
              styleInformation: BigTextStyleInformation(
                alert.message,
                contentTitle: alert.title,
                summaryText: 'SnapRoll',
              ),
            ),
            iOS: details,
          ),
          payload: '${alert.assignmentId}',
        );
        return;
      }

      final lines = [
        for (final alert in alerts.take(4)) '• ${alert.title}: ${alert.message}',
        if (alerts.length > 4) 'y ${alerts.length - 4} cambios más',
      ];

      await _plugin.show(
        _summaryId,
        'Tienes ${alerts.length} avisos en SnapRoll',
        'Nuevas asignaciones o cambios de estado en tus trabajos.',
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId(sound: config.sound, vibration: config.vibration),
            'Avisos de trabajo',
            channelDescription:
                'Nuevas asignaciones, aprobaciones y trabajos no completados.',
            icon: _icon,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.message,
            visibility: NotificationVisibility.public,
            ticker: 'Tienes ${alerts.length} avisos en SnapRoll',
            playSound: config.sound,
            sound: config.sound
                ? const RawResourceAndroidNotificationSound(_sound)
                : null,
            enableVibration: config.vibration,
            vibrationPattern: config.vibration
                ? Int64List.fromList(const [0, 260, 140, 260])
                : null,
            enableLights: true,
            ledColor: const Color(0xFF00DBE9),
            styleInformation: InboxStyleInformation(
              lines,
              contentTitle: 'Tienes ${alerts.length} avisos en SnapRoll',
              summaryText: 'SnapRoll',
            ),
          ),
          iOS: details,
        ),
      );
    } catch (_) {
      // Un fallo del sistema de notificaciones no debe afectar la app.
    }
  }

  /// Muestra una notificación de prueba desde la pantalla de perfil.
  Future<bool> showTestNotification({NotificationSettings? options}) async {
    await initialize();
    if (!_available) return false;
    final config = options ?? settings;

    // Asegura permiso/canales antes de mostrar (Android 13+).
    try {
      await requestPermission();
      await _createChannels();
    } catch (_) {}

    try {
      await _plugin.show(
        9999,
        'Notificaciones de SnapRoll activas',
        'Así se verán los avisos de nuevas asignaciones y cambios de estado.',
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId(sound: config.sound, vibration: config.vibration),
            'Avisos de trabajo',
            channelDescription:
                'Nuevas asignaciones, aprobaciones y trabajos no completados.',
            icon: _icon,
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.message,
            visibility: NotificationVisibility.public,
            ticker: 'Notificaciones de SnapRoll activas',
            playSound: config.sound,
            sound: config.sound
                ? const RawResourceAndroidNotificationSound(_sound)
                : null,
            enableVibration: config.vibration,
            vibrationPattern: config.vibration
                ? Int64List.fromList(const [0, 260, 140, 260])
                : null,
            enableLights: true,
            ledColor: const Color(0xFF00DBE9),
            styleInformation: const BigTextStyleInformation(
              'Cuando cambie una asignación verás un aviso como este. '
              'Puedes desactivarlos cuando quieras desde tu perfil.',
              contentTitle: 'Notificaciones de SnapRoll activas',
              summaryText: 'SnapRoll',
            ),
          ),
          iOS: _details(config),
        ),
      );      return true;
    } catch (_) {
      return false;
    }
  }

  DarwinNotificationDetails _details(NotificationSettings config) {
    return DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: config.sound,
    );
  }

  /// Borra los avisos pendientes (por ejemplo, al cerrar sesión).
  Future<void> cancelAll() async {
    if (!_initialized || !_available) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {
      // Silencioso.
    }
  }

  /// Registra la pantalla que debe abrirse al tocar una notificación.
  void setOpenHandler(void Function(int assignmentId) handler) {
    _onOpenAssignment = handler;
    final pending = _pendingAssignmentId;
    if (pending == null) return;
    _pendingAssignmentId = null;
    handler(pending);
  }

  /// Guarda un toque para abrirlo cuando la app termine de iniciar sesión.
  void rememberPending(int assignmentId) {
    _pendingAssignmentId = assignmentId;
  }

  /// Devuelve y limpia el trabajo pendiente de abrir por un toque.
  int? takePendingAssignmentId() {
    final pending = _pendingAssignmentId;
    _pendingAssignmentId = null;
    return pending;
  }

  void _handleResponse(NotificationResponse response) {
    final id = int.tryParse((response.payload ?? '').trim());
    if (id == null || id <= 0) return;

    final handler = _onOpenAssignment;
    if (handler == null) {
      _pendingAssignmentId = id;
      return;
    }
    handler(id);
  }

  void _rememberPayload(String? payload) {
    final id = int.tryParse((payload ?? '').trim());
    if (id != null && id > 0) _pendingAssignmentId = id;
  }
}
