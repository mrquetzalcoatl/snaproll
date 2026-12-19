import '../models/models.dart';

/// Tipo de aviso que se genera al comparar dos revisiones de la lista.
enum AssignmentAlertKind { created, approved, failed, reopened }

/// Aviso listo para mostrarse como notificación local.
class AssignmentAlert {
  const AssignmentAlert({
    required this.assignmentId,
    required this.kind,
    required this.title,
    required this.message,
  });

  final int assignmentId;
  final AssignmentAlertKind kind;

  /// Título corto de la notificación (por ejemplo, "Nueva asignación").
  final String title;

  /// Detalle con el nombre del trabajo.
  final String message;
}

/// Instantánea de estados por asignación. Es lo que se guarda en el teléfono
/// para detectar cambios en la siguiente revisión, incluso en segundo plano.
Map<String, String> assignmentStatusSnapshot(List<Assignment> assignments) {
  return {for (final assignment in assignments) '${assignment.id}': assignment.status};
}

/// Compara la lista actual contra la última instantánea guardada.
///
/// [previous] en `null` significa que es la primera revisión de este usuario:
/// no se avisa de nada para no disparar notificaciones masivas al instalar o
/// iniciar sesión por primera vez.
///
/// [suppressed] contiene los trabajos que el propio trabajador acaba de mover
/// (finalizar, marcar no completada, crear), para no avisarle de sus acciones.
List<AssignmentAlert> computeAssignmentAlerts({
  required List<Assignment> current,
  required Map<String, String>? previous,
  Set<int> suppressed = const {},
}) {
  if (previous == null) return const [];

  final alerts = <AssignmentAlert>[];
  for (final assignment in current) {
    if (suppressed.contains(assignment.id)) continue;

    final message = _describe(assignment);
    final before = previous['${assignment.id}'];

    if (before == null) {
      alerts.add(
        AssignmentAlert(
          assignmentId: assignment.id,
          kind: AssignmentAlertKind.created,
          title: 'Nueva asignación',
          message: message,
        ),
      );
      continue;
    }

    if (before == assignment.status) continue;

    switch (assignment.status) {
      case 'aprobada':
      case 'finalizada':
        alerts.add(
          AssignmentAlert(
            assignmentId: assignment.id,
            kind: AssignmentAlertKind.approved,
            title: 'Trabajo aprobado',
            message: message,
          ),
        );
      case 'no_completada':
        alerts.add(
          AssignmentAlert(
            assignmentId: assignment.id,
            kind: AssignmentAlertKind.failed,
            title: 'Trabajo no completado',
            message: message,
          ),
        );
      case 'en_proceso':
        // Solo es reapertura si antes estaba cerrado; iniciar un trabajo
        // asignado es una acción normal y no genera aviso.
        if (before == 'aprobada' ||
            before == 'finalizada' ||
            before == 'no_completada') {
          alerts.add(
            AssignmentAlert(
              assignmentId: assignment.id,
              kind: AssignmentAlertKind.reopened,
              title: 'Trabajo reabierto',
              message: message,
            ),
          );
        }
    }
  }

  return alerts;
}

String _describe(Assignment assignment) {
  final title = assignment.title.trim();
  final company = assignment.companyName.trim();
  if (title.isEmpty) {
    return company.isEmpty ? 'Revisa tu bandeja de asignaciones.' : company;
  }
  return company.isEmpty ? title : '$title · $company';
}
