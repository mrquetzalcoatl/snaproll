import 'dart:convert';
import 'dart:io' show File, Platform;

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
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
          backoffPolicy: BackoffPolicy.linear,
          backoffPolicyDelay: const Duration(minutes: 5),
        );
      }
    } catch (_) {
      // Sin revisión en segundo plano la app sigue funcionando al abrirse.
    }
  }

  /// Programa un chequeo rápido (p. ej. al salir de la app) para mantener
  /// ubicación y sincronización activas por seguridad.
  static Future<void> scheduleQuickCheck() async {
    if (kIsWeb) return;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        await Workmanager().registerOneOffTask(
          'snaproll.quick.location',
          snaprollBackgroundTask,
          initialDelay: const Duration(minutes: 5),
          existingWorkPolicy: ExistingWorkPolicy.replace,
          backoffPolicy: BackoffPolicy.linear,
          backoffPolicyDelay: const Duration(minutes: 5),
        );
      }
    } catch (_) {}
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

  // Enviar primero lo que quedó en cola sin conexión: si el teléfono recuperó
  // internet con la app cerrada, las evidencias y reportes se suben solos.
  try {
    await syncQueuedUploads(api, user.id);
  } catch (_) {
    // La cola se reintenta en la siguiente ejecución.
  }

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

    // Ubicación de seguridad en segundo plano (si el permiso ya fue otorgado).
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      final allowed =
          serviceEnabled &&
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
      // La ubicación no debe impedir los avisos.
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
    // Reprogramar chequeo para mantener rastreo activo por seguridad.
    try {
      await BackgroundWorker.scheduleQuickCheck();
    } catch (_) {}
    api.close();
  }
}

/// Envía los trabajos que quedaron en la cola offline. Se ejecuta desde el
/// isolate de segundo plano para que las evidencias y reportes no dependan de
/// que el usuario abra la app.
Future<void> syncQueuedUploads(ApiClient api, int userId) async {
  final store = OfflineStore();
  List<PendingJob> jobs;
  try {
    jobs = await store.loadQueue(userId);
  } catch (_) {
    return;
  }
  if (jobs.isEmpty) return;

  final remaining = <PendingJob>[];
  var stopped = false;

  for (final job in jobs) {
    if (stopped) {
      remaining.add(job);
      continue;
    }

    try {
      var filesReady = true;
      for (final file in job.files) {
        if (!await File(file.path).exists()) {
          filesReady = false;
          break;
        }
      }
      if (!filesReady) {
        // Sin la foto no se puede enviar; se conserva para que la app lo
        // detecte al abrirse y avise al usuario.
        remaining.add(job);
        stopped = true;
        continue;
      }

      await _runQueuedJob(api, job);
      await store.deleteAttachments(job.files);
    } on ApiException catch (error) {
      // 409: el servidor ya recibió el envío, se descarta sin duplicar.
      if (job.type == 'finalize' && error.status == 409) {
        await store.deleteAttachments(job.files);
        continue;
      }
      remaining.add(job.copyWith(attempts: job.attempts + 1));
      stopped = true;
    } catch (_) {
      remaining.add(job.copyWith(attempts: job.attempts + 1));
      stopped = true;
    }
  }

  try {
    await store.saveQueue(userId, remaining);
  } catch (_) {
    // Silencioso: se reintenta en el próximo ciclo.
  }
}

Future<void> _runQueuedJob(ApiClient api, PendingJob job) async {
  if (job.type == 'finalize') {
    await api.postMultipart(
      'finalize_assignment',
      {
        'assignment_id': '${job.assignmentId}',
        'note': job.fields['note'] ?? '',
        'types': job.fields['types'] ?? '',
      },
      files: [
        for (final file in job.files)
          UploadFile(
            field: file.field,
            path: file.path,
            fileName: file.fileName,
          ),
      ],
      timeout: const Duration(minutes: 4),
    );
    return;
  }

  if (job.type == 'report') {
    final file = job.files.isEmpty ? null : job.files.first;
    await api.postMultipart(
      'report_create',
      {
        'assignment_id': '${job.assignmentId}',
        'note': job.fields['note'] ?? '',
      },
      filePath: file?.path,
      fileName: file?.fileName,
      timeout: const Duration(minutes: 3),
    );
    return;
  }

  if (job.type == 'evidence') {
    final file = job.files.isEmpty ? null : job.files.first;
    await api.postMultipart(
      'evidence_upload',
      {
        'assignment_id': '${job.assignmentId}',
        'type': job.fields['type'] ?? 'Proceso',
        'note': job.fields['note'] ?? '',
      },
      filePath: file?.path,
      fileName: file?.fileName,
      timeout: const Duration(minutes: 3),
    );
    return;
  }

  if (job.type == 'status') {
    await api.postJson('assignment_status', {
      'id': job.assignmentId,
      'status': job.fields['status'] ?? '',
      'note': job.fields['note'] ?? '',
    });
    return;
  }

  throw const ApiException('Tipo de envío pendiente desconocido.');
}
