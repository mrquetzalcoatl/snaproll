import 'package:flutter_test/flutter_test.dart';
import 'package:snaproll/models/models.dart';

void main() {
  test('Assignment interpreta el JSON de la API', () {
    final assignment = Assignment.fromJson({
      'id': 7,
      'title': 'Instalación de cámaras',
      'type': 'camaras',
      'type_label': 'Cámaras',
      'priority': 'Alta',
      'status': 'asignada',
      'status_label': 'Asignada',
      'address': 'Av. Reforma 123',
      'notes': 'Instalar 4 cámaras.',
      'due_date': '2026-12-11',
      'evidence_required': 1,
      'company_id': 1,
      'company_name': 'Clínica Central',
      'company_location': 'Av. Reforma 123',
      'company_phone': '5559876543',
      'evidence_count': 2,
      'report_count': 1,
      'last_report_status': 'pendiente',
      'created_at': '2026-12-08 09:00:00',
      'updated_at': '2026-12-08 09:30:00',
      'completed_at': null,
    });

    expect(assignment.id, 7);
    expect(assignment.title, 'Instalación de cámaras');
    expect(assignment.evidenceRequired, isTrue);
    expect(assignment.isActive, isTrue);
    expect(assignment.isClosed, isFalse);
    expect(assignment.evidenceCount, 2);
  });

  test('AssignmentSummary interpreta los contadores', () {
    final summary = AssignmentSummary.fromJson({
      'total': 6,
      'active': 2,
      'waiting': 1,
      'done': 3,
      'failed': 0,
    });

    expect(summary.total, 6);
    expect(summary.active, 2);
    expect(summary.waiting, 1);
    expect(summary.done, 3);
    expect(summary.failed, 0);
  });

  test('AssignmentDetail tolera listas vacías', () {
    final detail = AssignmentDetail.fromJson({
      'assignment': {
        'id': 1,
        'title': 'Servicio',
        'status': 'aprobada',
        'status_label': 'Aprobada',
      },
      'evidence': const [],
      'reports': const [],
    });

    expect(detail.assignment.id, 1);
    expect(detail.evidence, isEmpty);
    expect(detail.reports, isEmpty);
  });
}
