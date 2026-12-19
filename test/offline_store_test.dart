import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snaproll/core/notification_settings.dart';
import 'package:snaproll/core/offline_store.dart';

void main() {
  late Directory tempDir;
  late OfflineStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('snaproll_offline_test');
    store = OfflineStore(baseDirectory: () async => tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('guarda y recupera la cola de envíos pendientes', () async {
    const job = PendingJob(
      id: 'job-1',
      type: 'finalize',
      assignmentId: 42,
      fields: {'note': 'Trabajo listo', 'types': 'Antes,Después'},
      files: [
        PendingFile(
          field: 'file0',
          path: 'C:/tmp/foto0.jpg',
          fileName: 'foto0.jpg',
        ),
      ],
      createdAt: '2026-12-12T10:00:00.000',
      attempts: 2,
    );

    await store.saveQueue(7, [job]);
    final loaded = await store.loadQueue(7);

    expect(loaded, hasLength(1));
    expect(loaded.first.id, 'job-1');
    expect(loaded.first.type, 'finalize');
    expect(loaded.first.assignmentId, 42);
    expect(loaded.first.fields['types'], 'Antes,Después');
    expect(loaded.first.files.single.fileName, 'foto0.jpg');
    expect(loaded.first.attempts, 2);
  });

  test('separa la cola por usuario', () async {
    await store.saveQueue(1, const [
      PendingJob(id: 'a', type: 'report', assignmentId: 1),
    ]);
    await store.saveQueue(2, const [
      PendingJob(id: 'b', type: 'report', assignmentId: 2),
      PendingJob(id: 'c', type: 'status', assignmentId: 3),
    ]);

    expect((await store.loadQueue(1)).map((job) => job.id), ['a']);
    expect((await store.loadQueue(2)).map((job) => job.id), ['b', 'c']);
    expect(await store.loadQueue(99), isEmpty);
  });

  test('copia los adjuntos a almacenamiento persistente y los borra', () async {
    final source = File('${tempDir.path}${Platform.pathSeparator}original.jpg');
    await source.writeAsBytes([1, 2, 3, 4]);

    final stored = await store.copyAttachments(5, 'job-9', [
      PendingFile(field: 'file0', path: source.path, fileName: 'original.jpg'),
    ]);

    expect(stored, hasLength(1));
    final copied = File(stored.single.path);
    expect(await copied.exists(), isTrue);
    expect(await copied.readAsBytes(), [1, 2, 3, 4]);
    expect(stored.single.path, isNot(source.path));

    await store.deleteAttachments(stored);
    expect(await copied.exists(), isFalse);
  });

  test('falla si el adjunto ya no existe para no perder el envío', () async {
    await expectLater(
      store.copyAttachments(5, 'job-10', [
        PendingFile(
          field: 'file0',
          path: '${tempDir.path}${Platform.pathSeparator}no_existe.jpg',
          fileName: 'no_existe.jpg',
        ),
      ]),
      throwsA(isA<FileSystemException>()),
    );
  });

  test('guarda y recupera asignaciones y detalles por usuario', () async {
    await store.saveAssignments(
      3,
      [
        {'id': 1, 'title': 'Cambiar equipo'},
      ],
      {'pending': 1},
    );
    await store.saveDetail(3, 1, {
      'assignment': {'id': 1, 'title': 'Cambiar equipo'},
      'evidence': [],
      'reports': [],
    });

    final cached = await store.loadAssignments(3);
    expect(cached?['summary'], {'pending': 1});
    expect((cached?['assignments'] as List).single['title'], 'Cambiar equipo');

    final detail = await store.loadDetail(3, 1);
    expect((detail?['assignment'] as Map)['title'], 'Cambiar equipo');

    expect(await store.loadAssignments(4), isNull);
    expect(await store.loadDetail(4, 1), isNull);
  });

  test('guarda preferencias, instantánea y avisos suprimidos por usuario', () async {
    expect(await store.loadNotificationSettings(8), isNull);
    expect(await store.loadNotificationState(8), isNull);
    expect(await store.loadSuppressedAlerts(8), isEmpty);

    const settings = NotificationSettings(
      enabled: false,
      sound: false,
      vibration: true,
      permissionAsked: true,
    );
    await store.saveNotificationSettings(8, settings);
    await store.saveNotificationState(8, {'1': 'aprobada', '2': 'enviada'});
    await store.saveSuppressedAlerts(8, {3, 4});

    expect(await store.loadNotificationSettings(8), settings);
    expect(await store.loadNotificationState(8), {
      '1': 'aprobada',
      '2': 'enviada',
    });
    expect(await store.loadSuppressedAlerts(8), {3, 4});

    await store.clearSuppressedAlerts(8);
    expect(await store.loadSuppressedAlerts(8), isEmpty);

    expect(await store.loadNotificationSettings(9), isNull);
    expect(await store.loadNotificationState(9), isNull);
  });
}
