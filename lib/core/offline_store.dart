import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'notification_settings.dart';

/// Archivo adjunto a un trabajo pendiente de sincronización.
class PendingFile {
  const PendingFile({
    required this.field,
    required this.path,
    required this.fileName,
  });

  final String field;
  final String path;
  final String fileName;

  Map<String, dynamic> toJson() => {
    'field': field,
    'path': path,
    'file_name': fileName,
  };

  static PendingFile? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final field = '${raw['field'] ?? ''}'.trim();
    final path = '${raw['path'] ?? ''}'.trim();
    if (field.isEmpty || path.isEmpty) return null;
    return PendingFile(
      field: field,
      path: path,
      fileName: '${raw['file_name'] ?? ''}'.trim(),
    );
  }
}

/// Operación realizada sin conexión que se enviará al recuperar internet.
class PendingJob {
  const PendingJob({
    required this.id,
    required this.type,
    required this.assignmentId,
    this.fields = const {},
    this.files = const [],
    this.createdAt = '',
    this.attempts = 0,
  });

  final String id;
  final String type;
  final int assignmentId;
  final Map<String, String> fields;
  final List<PendingFile> files;
  final String createdAt;
  final int attempts;

  PendingJob copyWith({
    String? id,
    Map<String, String>? fields,
    List<PendingFile>? files,
    int? attempts,
  }) {
    return PendingJob(
      id: id ?? this.id,
      type: type,
      assignmentId: assignmentId,
      fields: fields ?? this.fields,
      files: files ?? this.files,
      createdAt: createdAt,
      attempts: attempts ?? this.attempts,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'assignment_id': assignmentId,
    'fields': fields,
    'files': [for (final file in files) file.toJson()],
    'created_at': createdAt,
    'attempts': attempts,
  };

  static PendingJob? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    final type = '${raw['type'] ?? ''}'.trim();
    if (id.isEmpty || type.isEmpty) return null;

    final rawFields = raw['fields'];
    final fields = <String, String>{};
    if (rawFields is Map) {
      rawFields.forEach((key, value) {
        if (key != null) fields['$key'] = '$value';
      });
    }

    final rawFiles = raw['files'];
    final files = <PendingFile>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        final file = PendingFile.fromJson(item);
        if (file != null) files.add(file);
      }
    }

    return PendingJob(
      id: id,
      type: type,
      assignmentId: int.tryParse('${raw['assignment_id']}') ?? 0,
      fields: fields,
      files: files,
      createdAt: '${raw['created_at'] ?? ''}',
      attempts: int.tryParse('${raw['attempts']}') ?? 0,
    );
  }
}

/// Almacenamiento local para que la app funcione sin internet.
///
/// Guarda las asignaciones vistas, el detalle de cada trabajo y la cola de
/// envíos pendientes. Todo se separa por usuario para que la cola de un
/// trabajador nunca se envíe con la sesión de otro.
class OfflineStore {
  OfflineStore({this.baseDirectory});

  /// Carpeta base alternativa (útil en pruebas). Si es `null` se usa el
  /// directorio de soporte de la app.
  final Future<Directory> Function()? baseDirectory;
  Future<Directory>? _root;

  Future<Directory> _rootDirectory() async {
    return _root ??= _resolveRoot();
  }

  Future<Directory> _resolveRoot() async {
    final base =
        await (baseDirectory?.call() ?? getApplicationSupportDirectory());
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}snaproll_offline',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _userDirectory(int userId) async {
    final root = await _rootDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}user_$userId');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _file(int userId, String name) async {
    final dir = await _userDirectory(userId);
    return File('${dir.path}${Platform.pathSeparator}$name');
  }

  Future<Map<String, dynamic>?> _readJson(File file) async {
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeJson(File file, Object data) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    try {
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
    } catch (_) {
      // En algunos sistemas Android el rename falla si el archivo existe.
      await file.writeAsString(jsonEncode(data), flush: true);
      try {
        await tmp.delete();
      } catch (_) {
        // Silencioso.
      }
    }
  }

  /* -----------------------------------------------------------------------
   * Cola de envíos pendientes
   * -------------------------------------------------------------------- */

  Future<List<PendingJob>> loadQueue(int userId) async {
    final data = await _readJson(await _file(userId, 'queue.json'));
    final raw = data?['jobs'];
    if (raw is! List) return <PendingJob>[];

    final jobs = <PendingJob>[];
    for (final item in raw) {
      final job = PendingJob.fromJson(item);
      if (job != null) jobs.add(job);
    }
    return jobs;
  }

  Future<void> saveQueue(int userId, List<PendingJob> jobs) async {
    await _writeJson(await _file(userId, 'queue.json'), {
      'version': 1,
      'jobs': [for (final job in jobs) job.toJson()],
    });
  }

  /// Copia los archivos temporales (cámara/escáner) a una carpeta persistente
  /// para que no se pierdan si el teléfono borra la caché o reinicia la app.
  Future<List<PendingFile>> copyAttachments(
    int userId,
    String jobId,
    List<PendingFile> files,
  ) async {
    if (files.isEmpty) return const [];

    final userDir = await _userDirectory(userId);
    final targetDir = Directory(
      '${userDir.path}${Platform.pathSeparator}attachments',
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final stored = <PendingFile>[];
    for (var index = 0; index < files.length; index++) {
      final file = files[index];
      final source = File(file.path);
      if (!await source.exists()) {
        throw FileSystemException(
          'La foto ya no está disponible en el teléfono.',
          file.path,
        );
      }

      final extension = _safeExtension(file.fileName, file.path);
      final target = File(
        '${targetDir.path}${Platform.pathSeparator}${jobId}_$index$extension',
      );
      await source.copy(target.path);
      stored.add(
        PendingFile(
          field: file.field,
          path: target.path,
          fileName: file.fileName,
        ),
      );
    }
    return stored;
  }

  Future<void> deleteAttachments(Iterable<PendingFile> files) async {
    for (final file in files) {
      try {
        final target = File(file.path);
        if (await target.exists()) await target.delete();
      } catch (_) {
        // Silencioso: un archivo huérfano no debe romper la sincronización.
      }
    }
  }

  /* -----------------------------------------------------------------------
   * Caché de asignaciones y detalles
   * -------------------------------------------------------------------- */

  Future<Map<String, dynamic>?> loadAssignments(int userId) async {
    return _readJson(await _file(userId, 'assignments.json'));
  }

  Future<void> saveAssignments(
    int userId,
    Object? assignments,
    Object? summary,
  ) async {
    await _writeJson(await _file(userId, 'assignments.json'), {
      'version': 1,
      'saved_at': DateTime.now().toIso8601String(),
      'assignments': assignments,
      'summary': summary,
    });
  }

  Future<Map<String, dynamic>?> loadDetail(int userId, int assignmentId) async {
    final cache = await _readJson(await _file(userId, 'details.json'));
    final items = cache?['items'];
    if (items is! Map) return null;
    final item = items['$assignmentId'];
    return item is Map<String, dynamic> ? item : null;
  }

  Future<void> saveDetail(
    int userId,
    int assignmentId,
    Map<String, dynamic> data,
  ) async {
    final cache = await _readJson(await _file(userId, 'details.json')) ?? {};
    final rawItems = cache['items'];
    final items = <String, dynamic>{};
    if (rawItems is Map) {
      rawItems.forEach((key, value) {
        if (key != null) items['$key'] = value;
      });
    }

    items['$assignmentId'] = data;

    // Conserva los detalles más recientes para no crecer sin límite.
    while (items.length > 80) {
      items.remove(items.keys.first);
    }

    await _writeJson(await _file(userId, 'details.json'), {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'items': items,
    });
  }

  /* -----------------------------------------------------------------------
   * Avisos y preferencias de notificaciones
   * -------------------------------------------------------------------- */

  /// Preferencias de avisos del usuario. Devuelve `null` si nunca se guardaron.
  Future<NotificationSettings?> loadNotificationSettings(int userId) async {
    final data = await _readJson(
      await _file(userId, 'notification_settings.json'),
    );
    if (data == null) return null;
    return NotificationSettings.fromJson(data);
  }

  Future<bool> loadWelcomeAccepted(int userId) async {
    final data = await _readJson(await _file(userId, 'welcome.json'));
    return data?['accepted'] == true;
  }

  Future<void> saveWelcomeAccepted(int userId) async {
    await _writeJson(await _file(userId, 'welcome.json'), {
      'version': 1,
      'accepted': true,
      'accepted_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> saveNotificationSettings(
    int userId,
    NotificationSettings settings,
  ) async {
    await _writeJson(
      await _file(userId, 'notification_settings.json'),
      settings.toJson(),
    );
  }

  /// Último estado conocido de cada asignación. Se usa para detectar cambios.
  /// Devuelve `null` en la primera revisión del usuario.
  Future<Map<String, String>?> loadNotificationState(int userId) async {
    final data = await _readJson(
      await _file(userId, 'notification_state.json'),
    );
    final raw = data?['statuses'];
    if (raw is! Map) return null;

    final statuses = <String, String>{};
    raw.forEach((key, value) {
      if (key != null) statuses['$key'] = '$value';
    });
    return statuses;
  }

  Future<void> saveNotificationState(
    int userId,
    Map<String, String> statuses,
  ) async {
    await _writeJson(await _file(userId, 'notification_state.json'), {
      'version': 1,
      'saved_at': DateTime.now().toIso8601String(),
      'statuses': statuses,
    });
  }

  Future<File> _globalFile(String name) async {
    final root = await _rootDirectory();
    return File('${root.path}${Platform.pathSeparator}$name');
  }

  Future<bool> loadGlobalWelcomeAccepted() async {
    final data = await _readJson(await _globalFile('welcome_global.json'));
    return data?['accepted'] == true;
  }

  Future<void> saveGlobalWelcomeAccepted({bool notifications = false}) async {
    await _writeJson(await _globalFile('welcome_global.json'), {
      'version': 1,
      'accepted': true,
      'notifications': notifications,
      'accepted_at': DateTime.now().toIso8601String(),
    });
  }

  /// Trabajos que el propio usuario movió y que no deben generar aviso en la
  /// próxima comparación (por ejemplo, un trabajo marcado sin conexión).
  Future<Set<int>> loadSuppressedAlerts(int userId) async {
    final data = await _readJson(
      await _file(userId, 'notification_suppress.json'),
    );
    final raw = data?['ids'];
    if (raw is! List) return <int>{};

    final ids = <int>{};
    for (final item in raw) {
      final id = int.tryParse('$item');
      if (id != null && id > 0) ids.add(id);
    }
    return ids;
  }

  Future<void> saveSuppressedAlerts(int userId, Set<int> ids) async {
    await _writeJson(await _file(userId, 'notification_suppress.json'), {
      'version': 1,
      'ids': ids.toList(growable: false),
    });
  }

  Future<void> clearSuppressedAlerts(int userId) async {
    try {
      final file = await _file(userId, 'notification_suppress.json');
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Silencioso: se limpiarán en la siguiente comparación.
    }
  }

  String _safeExtension(String fileName, String path) {
    var name = fileName.trim();
    if (name.isEmpty) name = path;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '.jpg';
    final extension = name.substring(dot).toLowerCase();
    if (extension.length > 6 || extension.contains(RegExp(r'[\\/:*?"<>|]'))) {
      return '.jpg';
    }
    return extension;
  }
}
