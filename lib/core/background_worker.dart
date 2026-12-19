import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:workmanager/workmanager.dart';
import 'package:geolocator/geolocator.dart';

import '../models/models.dart';
import 'api_client.dart';
import 'assignment_alerts.dart';
import 'config.dart';
import 'notification_service.dart';
import 'notification_settings.dart';
import 'offline_store.dart';

/// Nombre de la tarea periódica que revisa cambios con la app cerrada.
const String snaprollBackgroundTask = 'snaproll_check_assignments';

const String _uniqueTaskName = 'snaproll.periodic.assignments';

@pragma('vm:entry-point')
void callbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  Workmanager().executeTask((task, inputData) async {
    if (task != snaprollBackgroundTask) return true;
    try {
      return await runBackgroundAssignmentCheck();
    } catch (_) {
      // La siguiente ejecución periódica volverá a intentarlo.
      return true;
    }
  });
}

/// Registra la revisión periódica. Android no permite intervalos menores a
/// 15 minutos; con la app abierta el refresco sigue siendo cada 15 segundos.
class BackgroundWorker {
  BackgroundWorker._();

  static Future<void> initialize() async {
    if (kIsWeb) return;
    try {
      await Workmanager().initialize(callbackDispatcher);
      if (Platform.isAndroid || Platform.isIOS) {
        await Workmanager().registerPeriodicTask(
          _uniqueTaskName,
          snaprollBackgroundTask,
          frequency: const Duration(minutes: 15),
          constraints: Constraints(networkType: NetworkType.connected),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      }
    } catch (_) {
      // Sin revisión en segundo plano la app sigue funcionando al abrirse.
    }
  }

  static Future<void> cancel() async {
    if (kIsWeb) return;
    try {
      await Workmanager().cancelByUniqueName(_uniqueTaskName);
    } catch (_) {
      // Silencioso.
    }
  }
}

/// Consulta la API desde el isolate de segundo plano, compara contra la última
/// instantánea y muestra los avisos. También actualiza la caché del teléfono.
Future<bool> runBackgroundAssignmentCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();

  final String? token;
  final String? savedUser;
  final String? savedBaseUrl;
  try {
    token = await storage.read(key: 'snaproll.token');
    savedUser = await storage.read(key: 'snaproll.user');
    savedBaseUrl = await storage.read(key: 'snaproll.base_url');
  } catch (_) {
    return false;
  }

  if (token == null || token.trim().isEmpty) return true;
  if (savedUser == null || savedUser.trim().isEmpty) return true;

  AppUser user;
  try {
    final decoded = jsonDecode(savedUser);
    if (decoded is! Map<String, dynamic>) return true;
    user = AppUser.fromJson(decoded);
  } catch (_) {
    return true;
  }
  if (user.id <= 0) return true;

  final api = ApiClient(
    baseUrl: ApiClient.normalizeBaseUrl(
      savedBaseUrl ?? AppConfig.defaultBaseUrl,
    ),
  );
  api.token = token;

  try {
    final data = await api.get('assignments', query: {'filter': 'all'});
    if (data is! Map<String, dynamic>) return false;

    final rawList = data['assignments'];
    final parsed = <Assignment>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          try {
            parsed.add(Assignment.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {
            // Ignora un elemento dañado.
          }
        }
      }
    }

    final store = OfflineStore();
    final previous = await store.loadNotificationState(user.id);
    final suppressed = await store.loadSuppressedAlerts(user.id);

    final alerts = computeAssignmentAlerts(
      current: parsed,
      previous: previous,
      suppressed: suppressed,
    );

    await store.saveNotificationState(
      user.id,
      assignmentStatusSnapshot(parsed),
    );
    await store.clearSuppressedAlerts(user.id);

    try {
      await store.saveAssignments(user.id, rawList, data['summary']);
    } catch (_) {
      // La caché es una ayuda; el aviso no depende de ella.
    }

    NotificationSettings settings;
    try {
      settings =
          await store.loadNotificationSettings(user.id) ??
          const NotificationSettings();
    } catch (_) {
      settings = const NotificationSettings();
    }

    // Ubicaci?n de seguridad en segundo plano (si el permiso ya fue otorgado).
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      final allowed = serviceEnabled &&
          permission != LocationPermission.denied &&
          permission != LocationPermission.deniedForever;
      if (allowed) {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
        await api.postJson('location_ping', {
          'latitude': position.latitude,
          'longitude': position.longitude,
          'accuracy': position.accuracy,
        });
      }
    } catch (_) {
      // La ubicaci?n no debe impedir los avisos.
    }

    if (settings.enabled && alerts.isNotEmpty) {
      NotificationService.instance.settings = settings;
      await NotificationService.instance.showAssignmentAlerts(
        alerts,
        options: settings,
      );
    }
    return true;
  } on ApiException catch (error) {
    // Sin red o sesión inválida: se reintenta en la próxima ejecución.
    return error.status == 401;
  } catch (_) {
    return false;
  } finally {
    api.close();
  }
}
