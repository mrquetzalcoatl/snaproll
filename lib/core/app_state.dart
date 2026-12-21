import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/models.dart';
import 'api_client.dart';
import 'assignment_alerts.dart';
import 'background_worker.dart';
import 'config.dart';
import 'notification_service.dart';
import 'notification_settings.dart';
import 'offline_store.dart';
import 'location_service.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState() {
    api = ApiClient(baseUrl: AppConfig.defaultBaseUrl);
    _location = LocationService(api);
    api.onUnauthorized = _handleUnauthorized;
    WidgetsBinding.instance.addObserver(this);
  }

  static const _baseKey = 'snaproll.base_url';
  static const _tokenKey = 'snaproll.token';
  static const _userKey = 'snaproll.user';
  static const _autoRefreshEvery = Duration(seconds: 15);

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final OfflineStore _offline = OfflineStore();
  late final ApiClient api;
  late final LocationService _location;

  bool booting = true;
  bool loggingIn = false;
  bool loadingAssignments = false;
  bool syncing = false;
  bool isOffline = false;
  int pendingCount = 0;
  DateTime? lastSyncAt;
  String? syncError;

  String baseUrl = AppConfig.defaultBaseUrl;
  String? token;
  AppUser? user;
  AssignmentSummary summary = const AssignmentSummary.empty();
  List<Assignment> assignments = const [];
  String? authError;
  String? assignmentsError;

  /// Preferencias de avisos del trabajador actual.
  NotificationSettings notificationSettings = const NotificationSettings();

  Timer? _refreshTimer;
  Timer? _locationTimer;
  bool _refreshing = false;
  bool _reportingLocation = false;
  LocationAccess locationAccess = LocationAccess.denied;
  bool locationChecked = false;
  List<PendingJob> _pendingJobs = const [];
  Future<void> _queueGate = Future<void>.value();

  /// Trabajos movidos por el propio usuario que no deben avisarse.
  Set<int> _suppressedAlertIds = <int>{};

  /// Serializa las lecturas/escrituras de la cola para que una acción nueva
  /// no se pierda mientras la sincronización automática está en curso.
  Future<T> _lockedQueue<T>(Future<T> Function() action) {
    final result = _queueGate.then((_) => action());
    _queueGate = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  bool get isAuthenticated => user != null && token != null;

  String? get avatarUrl {
    final current = user;
    if (current == null) return null;
    if (current.avatarUrl.trim().isNotEmpty) return current.avatarUrl.trim();
    if (current.avatarPath.trim().isEmpty) return null;
    return api.mediaUrl(current.avatarPath);
  }

  List<Assignment> get openWork =>
      assignments.where((item) => item.isOpenWork).toList(growable: false);

  List<Assignment> get history =>
      assignments.where((item) => item.isHistory).toList(growable: false);

  Future<void> init() async {
    booting = true;
    notifyListeners();

    baseUrl = ApiClient.normalizeBaseUrl(
      await _read(_baseKey) ?? AppConfig.defaultBaseUrl,
    );
    api.baseUrl = baseUrl;

    final savedToken = await _read(_tokenKey);
    final savedUser = await _read(_userKey);

    if (savedToken != null && savedToken.isNotEmpty) {
      token = savedToken;
      api.token = savedToken;

      if (savedUser != null && savedUser.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedUser);
          if (decoded is Map<String, dynamic>) {
            user = AppUser.fromJson(decoded);
          }
        } catch (_) {
          user = null;
        }
      }

      // Muestra de inmediato la última información guardada, aunque no haya
      // internet, y recupera los envíos que quedaron en espera.
      await _bindUser(user?.id);

      // Con datos guardados no hace falta esperar al servidor para pintar la
      // pantalla; la actualización sigue en segundo plano.
      if (user != null && assignments.isNotEmpty) {
        booting = false;
        notifyListeners();
      }

      try {
        final data = await api.get('me');
        if (data is Map<String, dynamic>) {
          final rawUser = data['user'];
          if (rawUser is Map) {
            user = AppUser.fromJson(Map<String, dynamic>.from(rawUser));
          }
          final rawAssignmentSummary = data['summary'];
          if (rawAssignmentSummary is Map) {
            summary = AssignmentSummary.fromJson(
              Map<String, dynamic>.from(rawAssignmentSummary),
            );
          }
        }
        await _persistUser();
        await syncPendingWork();
        await _loadAssignments();
        assignmentsError = null;
        isOffline = false;
        lastSyncAt = DateTime.now();
        _startAutoRefresh();
        unawaited(reportLocation());
        unawaited(BackgroundWorker.scheduleQuickCheck());
      } on ApiException catch (error) {
        if (error.status == 401) {
          await _clearSession();
        } else if (user == null) {
          authError = error.message;
        } else {
          isOffline = error.isNetwork;
          await _restoreCachedAssignments();
          if (!error.isNetwork) assignmentsError = error.message;
        }
      } catch (_) {
        if (user == null) {
          authError = 'No se pudo conectar con el servidor.';
        } else {
          isOffline = true;
          await _restoreCachedAssignments();
        }
      }
    }

    booting = false;
    notifyListeners();
  }

  Future<bool> login(String username, String password) async {
    loggingIn = true;
    authError = null;
    notifyListeners();

    try {
      api.baseUrl = ApiClient.normalizeBaseUrl(baseUrl);
      final data = await api.postJson('login', {
        'username': username.trim(),
        'password': password,
        'device_name': 'SnapRoll ${defaultTargetPlatform.name}',
      }, isLogin: true);

      if (data is! Map<String, dynamic>) {
        throw const ApiException('Respuesta inesperada del servidor.');
      }

      final newToken = (data['token'] ?? '').toString();
      final rawUser = data['user'];
      if (newToken.isEmpty || rawUser is! Map) {
        throw const ApiException('El servidor no devolvió una sesión válida.');
      }

      baseUrl = api.baseUrl;
      token = newToken;
      api.token = newToken;
      user = AppUser.fromJson(Map<String, dynamic>.from(rawUser));

      await _write(_baseKey, baseUrl);
      await _write(_tokenKey, newToken);
      await _persistUser();
      await _bindUser(user!.id);

      try {
        await syncPendingWork();
        await _loadAssignments();
        assignmentsError = null;
        isOffline = false;
        lastSyncAt = DateTime.now();
      } on ApiException catch (error) {
        assignmentsError = error.message;
      } catch (_) {
        assignmentsError = 'No se pudieron cargar las asignaciones.';
      }

      _startAutoRefresh();
      unawaited(reportLocation(requestPermission: true));
      return true;
    } on ApiException catch (error) {
      authError = error.message;
      return false;
    } catch (_) {
      authError = 'No se pudo iniciar sesión. Inténtalo de nuevo.';
      return false;
    } finally {
      loggingIn = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    try {
      await api.postJson('logout', const {});
    } catch (_) {
      // Aunque falle en el servidor, cerramos la sesión local.
    }
    await _clearSession();
    notifyListeners();
  }

  void _resetLocalSession() {
    _stopAutoRefresh();
    _pendingJobs = const [];
    pendingCount = 0;
    syncing = false;
    isOffline = false;
    lastSyncAt = null;
    syncError = null;
    notificationSettings = const NotificationSettings();
    _suppressedAlertIds = <int>{};
  }

  /// Recarga las asignaciones. Con [silent] no muestra el estado de carga
  /// (se usa en el refresco automático cada 15 segundos).
  ///
  /// Antes de recargar intenta enviar los trabajos guardados sin conexión.
  Future<void> refreshAssignments({bool silent = false}) async {
    if (!isAuthenticated || _refreshing) return;

    _refreshing = true;
    if (!silent) {
      loadingAssignments = true;
      assignmentsError = null;
      notifyListeners();
    }

    try {
      await syncPendingWork();
      await _loadAssignments();
      assignmentsError = null;
      isOffline = false;
      lastSyncAt = DateTime.now();
    } on ApiException catch (error) {
      if (error.status == 401) {
        // El cliente ya cerró la sesión; no hay nada más que hacer.
      } else if (error.isNetwork) {
        isOffline = true;
        await _restoreCachedAssignments();
        if (!silent) {
          assignmentsError =
              'Sin conexión. Estás viendo las asignaciones guardadas.';
        }
      } else {
        assignmentsError = error.message;
      }
    } catch (_) {
      isOffline = true;
      await _restoreCachedAssignments();
      if (!silent) {
        assignmentsError = 'No se pudieron cargar las asignaciones.';
      }
    } finally {
      _refreshing = false;
      loadingAssignments = false;
      notifyListeners();
    }
  }

  Future<void> _loadAssignments() async {
    final data = await api.get('assignments', query: {'filter': 'all'});
    if (data is! Map<String, dynamic>) {
      throw const ApiException('Respuesta inesperada del servidor.');
    }

    final rawList = data['assignments'];
    final parsed = <Assignment>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          try {
            parsed.add(Assignment.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {
            // Ignora un elemento dañado y sigue con el resto.
          }
        }
      }
    }

    // Se compara la lista cruda del servidor, antes de aplicar los envíos
    // pendientes del teléfono, para no confundir estados locales con cambios
    // reales hechos por el administrador.
    final current = user;
    final alerts = current == null
        ? const <AssignmentAlert>[]
        : await _detectAssignmentAlerts(parsed, current);

    assignments = _applyPendingToAssignments(parsed);

    final rawAssignmentSummary = data['summary'];
    if (rawAssignmentSummary is Map) {
      summary = AssignmentSummary.fromJson(
        Map<String, dynamic>.from(rawAssignmentSummary),
      );
    }

    if (current != null) {
      try {
        await _offline.saveAssignments(
          current.id,
          rawList,
          rawAssignmentSummary,
        );
      } catch (_) {
        // La caché es una ayuda: si falla, la app sigue funcionando.
      }
    }

    if (alerts.isNotEmpty) {
      unawaited(
        NotificationService.instance.showAssignmentAlerts(
          alerts,
          options: notificationSettings,
        ),
      );
    }
  }

  /// Compara los estados del servidor con la última instantánea guardada y
  /// actualiza la instantánea. Nunca lanza: un fallo de avisos no debe romper
  /// la carga de asignaciones.
  Future<List<AssignmentAlert>> _detectAssignmentAlerts(
    List<Assignment> parsed,
    AppUser current,
  ) async {
    try {
      final previous = await _offline.loadNotificationState(current.id);
      final alerts = computeAssignmentAlerts(
        current: parsed,
        previous: previous,
        suppressed: _suppressedAlertIds,
      );

      _suppressedAlertIds = <int>{};
      await _offline.clearSuppressedAlerts(current.id);
      await _offline.saveNotificationState(
        current.id,
        assignmentStatusSnapshot(parsed),
      );

      if (!notificationSettings.enabled) return const [];
      NotificationService.instance.settings = notificationSettings;
      return alerts;
    } catch (_) {
      return const [];
    }
  }

  /// Marca internamente un trabajo como acción propia para no avisar de su
  /// cambio. Se guarda en el teléfono por si la app se cierra antes de enviar
  /// el cambio al servidor.
  Future<void> _suppressSelfAlert(int id) async {
    _suppressedAlertIds.add(id);
    final current = user;
    if (current == null) return;
    try {
      await _offline.saveSuppressedAlerts(current.id, _suppressedAlertIds);
    } catch (_) {
      // La supresión en memoria basta para esta sesión.
    }
  }

  /// Carga la última lista guardada en el teléfono y le aplica los envíos
  /// pendientes para que el trabajador vea el estado real sin conexión.
  Future<void> _restoreCachedAssignments() async {
    final current = user;
    if (current == null) return;

    try {
      final cached = await _offline.loadAssignments(current.id);
      if (cached == null) return;

      final rawList = cached['assignments'];
      if (rawList is List) {
        final parsed = <Assignment>[];
        for (final item in rawList) {
          if (item is Map) {
            try {
              parsed.add(Assignment.fromJson(Map<String, dynamic>.from(item)));
            } catch (_) {
              // Ignora un elemento dañado y sigue con el resto.
            }
          }
        }
        assignments = _applyPendingToAssignments(parsed);
      }

      final rawSummary = cached['summary'];
      if (rawSummary is Map) {
        summary = AssignmentSummary.fromJson(
          Map<String, dynamic>.from(rawSummary),
        );
      }
    } catch (_) {
      // Si la caché está dañada, se intentará de nuevo al recuperar señal.
    }
  }

  List<Assignment> _applyPendingToAssignments(List<Assignment> source) {
    return [
      for (final assignment in source) _applyPendingToAssignment(assignment),
    ];
  }

  Assignment _applyPendingToAssignment(Assignment assignment) {
    var result = assignment;
    for (final job in _pendingJobs) {
      result = _applyPendingJob(result, job);
    }
    return result;
  }

  Assignment _applyPendingJob(Assignment assignment, PendingJob job) {
    if (job.assignmentId != assignment.id) return assignment;

    switch (job.type) {
      case 'finalize':
        return assignment.copyWith(
          status: 'finalizada',
          statusLabel: 'Finalizada',
          pendingSync: true,
          evidenceCount: assignment.evidenceCount + job.files.length,
        );
      case 'report':
        return assignment.copyWith(
          reportCount: assignment.reportCount + 1,
          pendingSync: true,
        );
      case 'evidence':
        return assignment.copyWith(
          evidenceCount: assignment.evidenceCount + 1,
          pendingSync: true,
        );
      case 'status':
        final status = job.fields['status'] ?? '';
        if (status == 'no_completada') {
          return assignment.copyWith(
            status: 'no_completada',
            statusLabel: 'No completada',
            pendingSync: true,
          );
        }
        if (status == 'en_proceso') {
          return assignment.copyWith(
            status: 'en_proceso',
            statusLabel: 'En proceso',
            pendingSync: true,
          );
        }
        return assignment;
      default:
        return assignment;
    }
  }

  /// Refleja de inmediato en la lista el envío que acaba de quedar en cola.
  void _markPending(PendingJob job) {
    final index = assignments.indexWhere((item) => item.id == job.assignmentId);
    if (index < 0) return;

    final next = List<Assignment>.of(assignments);
    next[index] = _applyPendingJob(next[index], job);
    assignments = next;
  }

  Future<void> _bindUser(int? userId) async {
    _pendingJobs = const [];
    pendingCount = 0;
    assignments = const [];
    summary = const AssignmentSummary.empty();
    syncError = null;
    isOffline = false;
    notificationSettings = const NotificationSettings();
    _suppressedAlertIds = <int>{};

    if (userId == null || userId <= 0) return;

    try {
      _pendingJobs = await _offline.loadQueue(userId);
      pendingCount = _pendingJobs.length;
    } catch (_) {
      // Sin almacenamiento disponible: se sigue en línea.
    }

    try {
      notificationSettings =
          await _offline.loadNotificationSettings(userId) ??
          const NotificationSettings();
      _suppressedAlertIds = await _offline.loadSuppressedAlerts(userId);
    } catch (_) {
      notificationSettings = const NotificationSettings();
      _suppressedAlertIds = <int>{};
    }
    NotificationService.instance.settings = notificationSettings;

    await _restoreCachedAssignments();
  }

  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _locationTimer?.cancel();
    if (!isAuthenticated) return;
    _refreshTimer = Timer.periodic(_autoRefreshEvery, (_) {
      refreshAssignments(silent: true);
    });
    // Ubicaci?n de seguridad: se reporta peri?dicamente (con app abierta).
    _locationTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      reportLocation();
    });
    unawaited(reportLocation(requestPermission: false));
  }

  void _stopAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _locationTimer?.cancel();
    _locationTimer = null;
  }

  Future<void> reportLocation({bool requestPermission = false}) async {
    if (!isAuthenticated || _reportingLocation) return;
    _reportingLocation = true;
    try {
      await refreshLocationAccess(request: requestPermission);
      await _location.sendCurrentLocation(requestPermission: false);
    } finally {
      _reportingLocation = false;
    }
  }

  Future<LocationAccess> refreshLocationAccess({bool request = false}) async {
    final access = await _location.ensurePermission(request: request);
    locationAccess = access;
    locationChecked = true;
    notifyListeners();
    return access;
  }

  Future<LocationAccess> ensureLocationPermission({bool request = true}) {
    return refreshLocationAccess(request: request);
  }

  Future<bool> openLocationSettings() => _location.openLocationSettings();
  Future<bool> openAppSettings() => _location.openAppSettings();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (isAuthenticated) {
        _startAutoRefresh();
        refreshAssignments(silent: true);
        unawaited(
          refreshLocationAccess().then((access) {
            if (access == LocationAccess.granted) {
              reportLocation();
            }
          }),
        );
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // La app pasa a segundo plano/cerrada: reportar ubicación una vez y
      // programar chequeo en background para mantener rastreo por seguridad.
      if (isAuthenticated) {
        unawaited(reportLocation());
        unawaited(BackgroundWorker.scheduleQuickCheck());
      }
      // Solo detenemos el timer periódico cuando ya no está visible.
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden ||
          state == AppLifecycleState.detached) {
        _stopAutoRefresh();
      }
    }
  }

  /* -----------------------------------------------------------------------
   * Cola de envíos sin conexión
   * -------------------------------------------------------------------- */

  Future<void> syncPendingWork() async {
    final current = user;
    if (current == null || syncing) return;

    List<PendingJob> jobs;
    try {
      jobs = await _lockedQueue(() => _offline.loadQueue(current.id));
    } catch (_) {
      return;
    }

    _pendingJobs = jobs;
    pendingCount = jobs.length;
    if (jobs.isEmpty) {
      notifyListeners();
      return;
    }

    syncing = true;
    notifyListeners();

    final snapshotIds = {for (final job in jobs) job.id};
    final remaining = <PendingJob>[];
    var stop = false;
    var hadFailure = false;

    /// Guarda la cola y conserva los envíos que se hayan agregado mientras
    /// esta sincronización estaba en curso (por ejemplo, otra acción offline).
    Future<void> persist(List<PendingJob> rest) {
      return _lockedQueue(() async {
        final queued = [...remaining, ...rest];
        try {
          final onDisk = await _offline.loadQueue(current.id);
          for (final extra in onDisk) {
            if (snapshotIds.contains(extra.id)) continue;
            if (queued.any((item) => item.id == extra.id)) continue;
            queued.add(extra);
          }
        } catch (_) {
          // Si no se puede releer, se guarda al menos lo que está en memoria.
        }

        _pendingJobs = queued;
        pendingCount = queued.length;
        try {
          await _offline.saveQueue(current.id, queued);
        } catch (_) {
          // La cola sigue en memoria y se reintenta en el próximo ciclo.
        }
      });
    }

    try {
      for (var i = 0; i < jobs.length; i++) {
        final job = jobs[i];

        if (stop) {
          remaining.add(job);
        } else {
          try {
            if (!await _jobFilesAvailable(job)) {
              // Sin la foto no se puede enviar: se descarta para no bloquear
              // los demás envíos pendientes.
              await _offline.deleteAttachments(job.files);
              syncError = 'Una foto de un envío pendiente ya no está en el teléfono, así que no se pudo enviar.';
              hadFailure = true;
            } else {
              await _runPendingJob(job);
              await _offline.deleteAttachments(job.files);
              lastSyncAt = DateTime.now();
              isOffline = false;
            }
          } on ApiException catch (error) {
            // 409 al finalizar: otro envío ya llegó al servidor. Se descarta.
            if (job.type == 'finalize' && error.status == 409) {
              await _offline.deleteAttachments(job.files);
            } else if (error.isNetwork ||
                error.status == 401 ||
                (error.status != null && error.status! >= 500)) {
              stop = true;
              remaining.add(job.copyWith(attempts: job.attempts + 1));
              if (error.isNetwork) isOffline = true;
            } else {
              // Error definitivo (datos rechazados): no bloquea los demás.
              await _offline.deleteAttachments(job.files);
              syncError = error.message;
              hadFailure = true;
            }
          } catch (_) {
            stop = true;
            remaining.add(job.copyWith(attempts: job.attempts + 1));
          }
        }

        await persist(jobs.skip(i + 1).toList(growable: false));
      }

      if (!hadFailure) syncError = null;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _runPendingJob(PendingJob job) async {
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

  Future<bool> _jobFilesAvailable(PendingJob job) async {
    for (final file in job.files) {
      try {
        if (!await File(file.path).exists()) return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  Future<PendingJob> _enqueueJob({
    required String type,
    required int assignmentId,
    Map<String, String> fields = const {},
    List<PendingFile> files = const [],
  }) async {
    final current = user;
    if (current == null) {
      throw const ApiException('Tu sesión ya no está activa.');
    }

    final jobId = '${DateTime.now().microsecondsSinceEpoch}';
    final stored = await _offline.copyAttachments(current.id, jobId, files);

    final job = PendingJob(
      id: jobId,
      type: type,
      assignmentId: assignmentId,
      fields: fields,
      files: stored,
      createdAt: DateTime.now().toIso8601String(),
    );

    await _lockedQueue(() async {
      List<PendingJob> queued;
      try {
        queued = await _offline.loadQueue(current.id);
      } catch (_) {
        queued = List<PendingJob>.of(_pendingJobs);
      }
      if (!queued.any((item) => item.id == job.id)) queued.add(job);

      _pendingJobs = queued;
      pendingCount = queued.length;
      isOffline = true;
      syncError = null;
      try {
        await _offline.saveQueue(current.id, queued);
      } catch (_) {
        // La cola sigue en memoria y se reintenta en el próximo ciclo.
      }
    });

    notifyListeners();
    return job;
  }

  Future<AssignmentDetail> fetchAssignment(int id) async {
    final current = user;

    // Sin internet conocido: abre directo desde caché/lista local para no
    // hacer esperar al usuario con un timeout de red.
    if (isOffline && current != null) {
      final localDetail = await _offline.loadDetail(current.id, id);
      if (localDetail != null) {
        final detail = AssignmentDetail.fromJson(localDetail);
        return AssignmentDetail(
          assignment: _applyPendingToAssignment(detail.assignment),
          evidence: detail.evidence,
          reports: detail.reports,
        );
      }
      final local = _assignmentFromMemory(id);
      if (local != null) {
        return AssignmentDetail(
          assignment: _applyPendingToAssignment(local),
          evidence: const [],
          reports: const [],
        );
      }
    }

    try {
      final data = await api.get('assignment', query: {'id': '$id'});
      if (data is! Map<String, dynamic>) {
        throw const ApiException('No se pudo leer la asignación.');
      }

      if (current != null) {
        try {
          await _offline.saveDetail(current.id, id, data);
        } catch (_) {
          // La caché es opcional.
        }
      }

      final detail = AssignmentDetail.fromJson(data);
      return AssignmentDetail(
        assignment: _applyPendingToAssignment(detail.assignment),
        evidence: detail.evidence,
        reports: detail.reports,
      );
    } on ApiException catch (error) {
      if (!error.isNetwork || current == null) rethrow;

      final cached = await _offline.loadDetail(current.id, id);
      if (cached != null) {
        isOffline = true;
        final detail = AssignmentDetail.fromJson(cached);
        return AssignmentDetail(
          assignment: _applyPendingToAssignment(detail.assignment),
          evidence: detail.evidence,
          reports: detail.reports,
        );
      }

      // Sin caché del detalle: usar la asignación ya cargada en memoria/lista
      // para que el trabajador pueda abrirla, ver la info y tomar evidencias
      // aunque nunca la haya abierto con internet.
      final local = _assignmentFromMemory(id);
      if (local != null) {
        isOffline = true;
        notifyListeners();
        return AssignmentDetail(
          assignment: _applyPendingToAssignment(local),
          evidence: const [],
          reports: const [],
        );
      }

      isOffline = true;
      notifyListeners();
      rethrow;
    } catch (_) {
      // Cualquier otro fallo (p. ej. parseo) intenta caer a la copia local.
      final local = _assignmentFromMemory(id);
      if (local != null) {
        isOffline = true;
        return AssignmentDetail(
          assignment: _applyPendingToAssignment(local),
          evidence: const [],
          reports: const [],
        );
      }
      rethrow;
    }
  }

  Assignment? _assignmentFromMemory(int id) {
    for (final item in assignments) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Actualiza el estado. Devuelve `true` si quedó en espera por falta de
  /// conexión.
  Future<bool> updateStatus(int id, String status, {String note = ''}) async {
    try {
      final data = await api.postJson('assignment_status', {
        'id': id,
        'status': status,
        'note': note,
      });

      if (data is! Map<String, dynamic> || data['assignment'] is! Map) {
        throw const ApiException('No se pudo actualizar la asignación.');
      }

      await _suppressSelfAlert(id);
      await refreshAssignments(silent: true);
      return false;
    } on ApiException catch (error) {
      if (!error.isNetwork) rethrow;

      final job = await _enqueueJob(
        type: 'status',
        assignmentId: id,
        fields: {'status': status, 'note': note},
      );
      await _suppressSelfAlert(id);
      _markPending(job);
      notifyListeners();
      return true;
    }
  }

  /// Devuelve `true` si la evidencia quedó guardada para enviarse después.
  Future<bool> uploadEvidence({
    required int assignmentId,
    required String type,
    required String note,
    required String filePath,
    required String fileName,
  }) async {
    try {
      await api.postMultipart(
        'evidence_upload',
        {'assignment_id': '$assignmentId', 'type': type, 'note': note},
        filePath: filePath,
        fileName: fileName,
      );
      await refreshAssignments(silent: true);
      return false;
    } on ApiException catch (error) {
      // Sin internet o error temporal del servidor: guardar localmente.
      final canQueue =
          error.isNetwork ||
          error.status == 408 ||
          error.status == 409 ||
          error.status == 429 ||
          (error.status != null && error.status! >= 500);
      if (!canQueue) rethrow;

      final job = await _enqueueJob(
        type: 'evidence',
        assignmentId: assignmentId,
        fields: {'type': type, 'note': note},
        files: [PendingFile(field: 'file', path: filePath, fileName: fileName)],
      );
      _markPending(job);
      notifyListeners();
      return true;
    }
  }

  /// Devuelve `true` si el reporte quedó guardado para enviarse después.
  Future<bool> createReport({
    required int assignmentId,
    required String note,
    String? filePath,
    String? fileName,
  }) async {
    try {
      await api.postMultipart(
        'report_create',
        {'assignment_id': '$assignmentId', 'note': note},
        filePath: filePath,
        fileName: fileName,
      );
      await refreshAssignments(silent: true);
      return false;
    } on ApiException catch (error) {
      // Sin internet o error temporal: guardar localmente para no perder el reporte.
      final canQueue =
          error.isNetwork ||
          error.status == 408 ||
          error.status == 409 ||
          error.status == 429 ||
          (error.status != null && error.status! >= 500);
      if (!canQueue) rethrow;

      final job = await _enqueueJob(
        type: 'report',
        assignmentId: assignmentId,
        fields: {'note': note},
        files: [
          if (filePath != null && filePath.isNotEmpty)
            PendingFile(
              field: 'file',
              path: filePath,
              fileName: fileName ?? 'reporte.jpg',
            ),
        ],
      );
      _markPending(job);
      notifyListeners();
      return true;
    }
  }

  /// Finaliza una asignación. Devuelve `true` cuando el envío (fotos +
  /// reporte) quedó en espera porque no hay conexión.
  Future<bool> finalizeAssignment({
    required int assignmentId,
    required String note,
    required List<PendingPhoto> photos,
  }) async {
    final files = <UploadFile>[];
    final types = <String>[];

    for (var i = 0; i < photos.length; i++) {
      files.add(
        UploadFile(
          field: 'file$i',
          path: photos[i].path,
          fileName: photos[i].fileName,
        ),
      );
      types.add(photos[i].type);
    }

    try {
      await api.postMultipart(
        'finalize_assignment',
        {
          'assignment_id': '$assignmentId',
          'note': note,
          'types': types.join(','),
        },
        files: files,
        timeout: const Duration(minutes: 4),
      );

      await _suppressSelfAlert(assignmentId);
      await refreshAssignments(silent: true);
      return false;
    } on ApiException catch (error) {
      // Sin internet: guardar para enviar después automáticamente.
      if (error.isNetwork) {
        final job = await _enqueueJob(
          type: 'finalize',
          assignmentId: assignmentId,
          fields: {'note': note, 'types': types.join(',')},
          files: [
            for (var i = 0; i < photos.length; i++)
              PendingFile(
                field: 'file$i',
                path: photos[i].path,
                fileName: photos[i].fileName,
              ),
          ],
        );
        await _suppressSelfAlert(assignmentId);
        _markPending(job);
        notifyListeners();
        return true;
      }

      // Ya se envió antes (se perdió la respuesta) o ya está finalizada.
      if (error.status == 409) {
        await _suppressSelfAlert(assignmentId);
        await refreshAssignments(silent: true);
        return false;
      }

      // Compatibilidad: algunas cuentas/endpoints no permiten `finalize_assignment`
      // (p. ej. asignaciones creadas por el propio trabajador). Intentamos enviar
      // reporte y evidencias por los endpoints individuales.
      final canFallback =
          error.status == 400 ||
          error.status == 403 ||
          error.status == 404 ||
          error.status == 422;
      if (canFallback) {
        // `true` = quedó algo en la cola; `false` = se envió por los
        // endpoints individuales (aunque el cierre no esté disponible).
        return _finalizeByIndividualUploads(
          assignmentId: assignmentId,
          note: note,
          photos: photos,
        );
      }

      // Error temporal del servidor: guardar localmente para no perder el trabajo.
      final transient =
          error.status == 408 ||
          error.status == 429 ||
          (error.status != null && error.status! >= 500);
      if (transient) {
        final queued = await _enqueueFinalizeFallback(
          assignmentId: assignmentId,
          note: note,
          photos: photos,
        );
        if (queued) return true;
      }

      rethrow;
    }
  }

  /// Compatibilidad para cuando `finalize_assignment` no está disponible.
  /// Sube evidencias y reporte por separado; si falta internet, los encola.
  Future<bool> _finalizeByIndividualUploads({
    required int assignmentId,
    required String note,
    required List<PendingPhoto> photos,
  }) async {
    final trimmed = note.trim();
    var queuedAny = false;

    // Subir fotos primero (cada una como evidencia individual).
    for (final photo in photos) {
      try {
        await api.postMultipart(
          'evidence_upload',
          {'assignment_id': '$assignmentId', 'type': photo.type, 'note': ''},
          filePath: photo.path,
          fileName: photo.fileName,
        );
      } on ApiException {
        // El endpoint individual tampoco aceptó la foto: se conserva en la
        // cola para no perder la evidencia y se reintenta al sincronizar.
        await _enqueueJob(
          type: 'evidence',
          assignmentId: assignmentId,
          fields: {'type': photo.type, 'note': ''},
          files: [
            PendingFile(
              field: 'file',
              path: photo.path,
              fileName: photo.fileName,
            ),
          ],
        );
        queuedAny = true;
      }
    }

    // Luego enviar reporte.
    if (trimmed.isNotEmpty) {
      try {
        await api.postMultipart('report_create', {
          'assignment_id': '$assignmentId',
          'note': trimmed,
        });
      } on ApiException {
        await _enqueueJob(
          type: 'report',
          assignmentId: assignmentId,
          fields: {'note': trimmed},
        );
        queuedAny = true;
      }
    }

    await _suppressSelfAlert(assignmentId);
    if (queuedAny) {
      // Hay partes pendientes; se verán como pendientes de envío.
      isOffline = true;
      notifyListeners();
      return true;
    }

    await refreshAssignments(silent: true);
    return false;
  }

  /// Respaldo cuando no se puede llamar a `finalize_assignment`: guarda el
  /// reporte y las evidencias como trabajos pendientes (compatibilidad).
  Future<bool> _enqueueFinalizeFallback({
    required int assignmentId,
    required String note,
    required List<PendingPhoto> photos,
  }) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty && photos.isEmpty) return false;

    PendingJob? lastJob;
    if (trimmed.isNotEmpty) {
      lastJob = await _enqueueJob(
        type: 'report',
        assignmentId: assignmentId,
        fields: {'note': trimmed},
      );
    }
    for (final photo in photos) {
      lastJob = await _enqueueJob(
        type: 'evidence',
        assignmentId: assignmentId,
        fields: {'type': photo.type, 'note': ''},
        files: [
          PendingFile(
            field: 'file',
            path: photo.path,
            fileName: photo.fileName,
          ),
        ],
      );
    }

    if (lastJob == null) return false;
    await _suppressSelfAlert(assignmentId);
    _markPending(lastJob);
    notifyListeners();
    return true;
  }

  /// Crea una asignación propia desde la app (trabajo extra o incidencia).
  /// El servidor la asigna automáticamente al trabajador que la crea.
  Future<Assignment> createAssignment({
    required String title,
    required String notes,
    PendingPhoto? photo,
  }) async {
    final files = <UploadFile>[];
    if (photo != null) {
      files.add(
        UploadFile(field: 'file', path: photo.path, fileName: photo.fileName),
      );
    }

    final data = await api.postMultipart(
      'create_assignment',
      {'title': title, 'notes': notes},
      files: files,
      timeout: const Duration(minutes: 3),
    );

    if (data is! Map<String, dynamic> || data['assignment'] is! Map) {
      throw const ApiException('El servidor no devolvió la asignación creada.');
    }

    final created = Assignment.fromJson(
      Map<String, dynamic>.from(data['assignment'] as Map),
    );

    // La asignación que el propio trabajador crea no debe sonar como aviso.
    await _suppressSelfAlert(created.id);
    // Guardar detalle local para que pueda abrirse y recibir evidencias sin internet.
    final current = user;
    if (current != null) {
      try {
        await _offline.saveDetail(current.id, created.id, {
          'assignment': (data['assignment'] as Map).cast<String, dynamic>(),
          'evidence': const [],
          'reports': const [],
        });
      } catch (_) {}
    }
    await refreshAssignments();
    return created;
  }

  Future<void> deleteEvidence(int id) async {
    await api.postJson('evidence_delete', {'id': id});
    await refreshAssignments();
  }

  Future<void> changePassword(String current, String next) async {
    await api.postJson('change_password', {
      'current_password': current,
      'new_password': next,
    });
  }

  Future<void> uploadAvatar({
    required String filePath,
    required String fileName,
  }) async {
    final data = await api.postMultipart(
      'avatar_upload',
      const {},
      filePath: filePath,
      fileName: fileName,
    );

    if (data is Map) {
      final rawUser = data['user'];
      if (rawUser is Map) {
        user = AppUser.fromJson(Map<String, dynamic>.from(rawUser));
      } else if (user != null) {
        final avatarPath =
            data['avatar_path'] ?? data['avatar_url'] ?? data['file_url'];
        if (avatarPath != null) {
          final json = user!.toJson();
          json['avatar_path'] = avatarPath.toString();
          json['avatar_url'] = data['avatar_url']?.toString() ?? '';
          user = AppUser.fromJson(json);
        }
      }
    }

    await _persistUser();
    notifyListeners();
  }

  /* -----------------------------------------------------------------------
   * Avisos
   * -------------------------------------------------------------------- */

  /// Guarda y aplica las preferencias de avisos del trabajador.
  Future<void> applyNotificationSettings(NotificationSettings next) async {
    notificationSettings = next;
    NotificationService.instance.settings = next;
    notifyListeners();

    final current = user;
    if (current == null) return;
    try {
      await _offline.saveNotificationSettings(current.id, next);
    } catch (_) {
      // Las preferencias siguen vigentes en esta sesión.
    }
  }

  /// Pide permiso al sistema (Android 13+/iOS) y recuerda que ya se preguntó.
  Future<bool> requestNotificationPermission() async {
    final granted = await NotificationService.instance.requestPermission();
    await applyNotificationSettings(
      notificationSettings.copyWith(permissionAsked: true),
    );
    try {
      await _offline.saveGlobalWelcomeAccepted(notifications: true);
    } catch (_) {}
    return granted;
  }

  Future<bool> loadGlobalWelcomeAccepted() =>
      _offline.loadGlobalWelcomeAccepted();
  Future<void> saveGlobalWelcomeAccepted({bool notifications = false}) =>
      _offline.saveGlobalWelcomeAccepted(notifications: notifications);

  Future<bool> areSystemNotificationsEnabled() {
    return NotificationService.instance.areNotificationsEnabled();
  }

  /// Muestra una notificación de ejemplo con el sonido y la vibración actuales.
  Future<bool> sendTestNotification() {
    NotificationService.instance.settings = notificationSettings;
    return NotificationService.instance.showTestNotification(
      options: notificationSettings,
    );
  }

  Future<void> setBaseUrl(String value) async {
    baseUrl = ApiClient.normalizeBaseUrl(value);
    api.baseUrl = baseUrl;
    await _write(_baseKey, baseUrl);
    notifyListeners();
  }

  void _handleUnauthorized() {
    if (user == null && token == null) return;
    _resetLocalSession();
    user = null;
    token = null;
    api.token = null;
    assignments = const [];
    summary = const AssignmentSummary.empty();
    _delete(_tokenKey);
    _delete(_userKey);
    notifyListeners();
  }

  Future<void> _clearSession() async {
    _resetLocalSession();
    user = null;
    token = null;
    api.token = null;
    assignments = const [];
    summary = const AssignmentSummary.empty();
    assignmentsError = null;
    authError = null;
    await _delete(_tokenKey);
    await _delete(_userKey);
    await NotificationService.instance.cancelAll();
  }

  Future<void> _persistUser() async {
    if (user == null) return;
    await _write(_userKey, jsonEncode(user!.toJson()));
  }

  Future<String?> _read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // Si el almacenamiento seguro no está disponible, la app sigue en memoria.
    }
  }

  Future<void> _delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // Silencioso.
    }
  }

  @override
  void dispose() {
    _stopAutoRefresh();
    WidgetsBinding.instance.removeObserver(this);
    api.close();
    super.dispose();
  }
}
