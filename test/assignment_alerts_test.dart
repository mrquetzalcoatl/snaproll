import 'package:flutter_test/flutter_test.dart';
import 'package:snaproll/core/assignment_alerts.dart';
import 'package:snaproll/models/models.dart';

Assignment assignment({
  int id = 1,
  String status = 'asignada',
  String title = 'Instalación',
  String company = 'Clínica Central',
}) {
  return Assignment(
    id: id,
    title: title,
    type: 'camaras',
    typeLabel: 'Cámaras',
    priority: 'Alta',
    status: status,
    statusLabel: status,
    address: '',
    notes: '',
    dueDate: null,
    evidenceRequired: false,
    companyId: null,
    companyName: company,
    companyLocation: '',
    companyPhone: '',
    evidenceCount: 0,
    reportCount: 0,
    lastReportStatus: null,
    createdAt: null,
    updatedAt: null,
    completedAt: null,
  );
}

void main() {
  test('la primera revisión no genera avisos', () {
    final alerts = computeAssignmentAlerts(
      current: [assignment(id: 1), assignment(id: 2)],
      previous: null,
    );

    expect(alerts, isEmpty);
  });

  test('detecta una asignación nueva', () {
    final alerts = computeAssignmentAlerts(
      current: [assignment(id: 3, title: 'Cambio de switch')],
      previous: {'1': 'asignada'},
    );

    expect(alerts, hasLength(1));
    expect(alerts.first.assignmentId, 3);
    expect(alerts.first.kind, AssignmentAlertKind.created);
    expect(alerts.first.title, 'Nueva asignación');
    expect(alerts.first.message, contains('Cambio de switch'));
  });

  test('detecta trabajos aprobados y finalizados', () {
    for (final status in ['aprobada', 'finalizada']) {
      final alerts = computeAssignmentAlerts(
        current: [assignment(status: status)],
        previous: {'1': 'enviada'},
      );

      expect(alerts, hasLength(1));
      expect(alerts.first.kind, AssignmentAlertKind.approved);
      expect(alerts.first.title, 'Trabajo aprobado');
    }
  });

  test('detecta trabajos no completados', () {
    final alerts = computeAssignmentAlerts(
      current: [assignment(status: 'no_completada')],
      previous: {'1': 'enviada'},
    );

    expect(alerts, hasLength(1));
    expect(alerts.first.kind, AssignmentAlertKind.failed);
    expect(alerts.first.title, 'Trabajo no completado');
  });

  test('detecta una reapertura solo si antes estaba cerrado', () {
    final reopened = computeAssignmentAlerts(
      current: [assignment(status: 'en_proceso')],
      previous: {'1': 'aprobada'},
    );
    expect(reopened, hasLength(1));
    expect(reopened.first.kind, AssignmentAlertKind.reopened);

    final started = computeAssignmentAlerts(
      current: [assignment(status: 'en_proceso')],
      previous: {'1': 'asignada'},
    );
    expect(started, isEmpty);
  });

  test('enviada y cambios sin aviso no generan notificaciones', () {
    final sent = computeAssignmentAlerts(
      current: [assignment(status: 'enviada')],
      previous: {'1': 'en_proceso'},
    );
    expect(sent, isEmpty);

    final unchanged = computeAssignmentAlerts(
      current: [assignment(status: 'asignada')],
      previous: {'1': 'asignada'},
    );
    expect(unchanged, isEmpty);
  });

  test('respeta los trabajos suprimidos por acciones propias', () {
    final alerts = computeAssignmentAlerts(
      current: [assignment(status: 'no_completada')],
      previous: {'1': 'enviada'},
      suppressed: {1},
    );

    expect(alerts, isEmpty);
  });

  test('la instantánea guarda el estado por asignación', () {
    final snapshot = assignmentStatusSnapshot([
      assignment(id: 4, status: 'asignada'),
      assignment(id: 9, status: 'aprobada'),
    ]);

    expect(snapshot, {'4': 'asignada', '9': 'aprobada'});
  });
}
