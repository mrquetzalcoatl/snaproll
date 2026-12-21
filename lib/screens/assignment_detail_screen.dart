import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/directions.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'finalize_sheet.dart';
import 'upload_sheets.dart';

class AssignmentDetailScreen extends StatefulWidget {
  const AssignmentDetailScreen({super.key, required this.assignmentId});

  final int assignmentId;

  @override
  State<AssignmentDetailScreen> createState() => _AssignmentDetailScreenState();
}

class _AssignmentDetailScreenState extends State<AssignmentDetailScreen> {
  AssignmentDetail? _detail;
  bool _loading = true;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final detail = await context.read<AppState>().fetchAssignment(
        widget.assignmentId,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar la asignaci�n.';
        _loading = false;
      });
    }
  }

  Future<void> _markIncomplete(Assignment assignment) async {
    final controller = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('No se complet�'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cu�ntanos brevemente por qu� no se pudo completar el trabajo.',
              style: TextStyle(
                fontSize: 13,
                color: SrColors.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 3,
              minLines: 2,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Motivo',
                hintText: 'Ej. El cliente no se encontraba en el sitio.',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: SrColors.danger,
              minimumSize: const Size(0, 44),
            ),
            child: const Text('Marcar'),
          ),
        ],
      ),
    );

    final reason = controller.text.trim();
    controller.dispose();

    if (confirmed != true) return;
    await _updateStatus(
      assignment,
      'no_completada',
      note: reason.isEmpty ? 'No completada desde la app' : reason,
      success: 'Asignaci�n marcada como no completada.',
    );
  }

  Future<void> _updateStatus(
    Assignment assignment,
    String status, {
    required String note,
    required String success,
  }) async {
    setState(() => _working = true);
    try {
      final queued = await context.read<AppState>().updateStatus(
        assignment.id,
        status,
        note: note,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            queued
                ? 'Sin conexi�n: el cambio qued� en espera y se enviar� autom�ticamente.'
                : success,
          ),
        ),
      );
      await _load();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo actualizar la asignaci�n.')),
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _finalize(Assignment assignment) async {
    final result = await showFinalizeSheet(context, assignment);
    if (result == null || !mounted) return;

    final queued = result == FinalizeResult.queued;
    await _load();
    if (!mounted) return;

    // Some self-created assignments cannot be closed by the API, but their
    // evidence/report can still be uploaded through individual endpoints.
    final stillActive = _detail?.assignment.isActive ?? false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          queued
              ? 'Sin conexión: fotos y reporte quedaron en espera. Se enviarán solos al recuperar internet.'
              : stillActive
              ? 'Evidencias y reporte enviados. La asignación sigue abierta porque el servidor no permitió cerrarla.'
              : 'Asignación finalizada. Evidencias y reporte enviados.',
        ),
      ),
    );
  }

  /// Subir evidencia de forma independiente (útil cuando el servidor no
  /// permite cerrar la asignación, p. ej. asignaciones creadas por el propio
  /// trabajador). Si no hay internet, la foto queda en la cola local.
  Future<void> _uploadEvidence(int assignmentId) async {
    final saved = await showEvidenceSheet(context, assignmentId);
    if (saved != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Evidencia guardada. Si no hay conexión se enviará automáticamente.',
        ),
      ),
    );
    await _load();
  }

  /// Enviar un reporte de forma independiente a la finalización.
  Future<void> _sendReport(int assignmentId) async {
    final saved = await showReportSheet(context, assignmentId);
    if (saved != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Reporte guardado. Si no hay conexión se enviará automáticamente.',
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final assignment = detail?.assignment;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trabajo'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading && detail == null
          ? const Center(child: LoadingBlock(label: 'Cargando asignaci�n.'))
          : _error != null && detail == null
          ? ListView(
              padding: const EdgeInsets.all(20),
              children: [ErrorBanner(message: _error!, onRetry: _load)],
            )
          : RefreshIndicator(
              onRefresh: _load,
              color: SrColors.orange,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
                children: [
                  if (detail == null || assignment == null)
                    const LoadingBlock()
                  else ...[
                    if (_error != null) ...[
                      ErrorBanner(message: _error!, onRetry: _load),
                      const SizedBox(height: 12),
                    ],
                    _HeaderCard(assignment: assignment),
                    const SizedBox(height: 14),
                    if (assignment.pendingSync) ...[
                      const _PendingSyncCard(),
                      const SizedBox(height: 14),
                    ],
                    if (assignment.isActive)
                      _ActionsCard(
                        working: _working,
                        onFinalize: () => _finalize(assignment),
                        onIncomplete: () => _markIncomplete(assignment),
                        onEvidence: () => _uploadEvidence(assignment.id),
                        onReport: () => _sendReport(assignment.id),
                      ),
                    if (assignment.isClosed) ...[
                      OutlinedButton.icon(
                        onPressed: _working
                            ? null
                            : () => _finalize(assignment),
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: const Text(
                          'Agregar evidencias o documentos faltantes',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _working
                                  ? null
                                  : () => _uploadEvidence(assignment.id),
                              icon: const Icon(
                                Icons.photo_camera_outlined,
                                size: 17,
                              ),
                              label: const Text('Evidencia'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _working
                                  ? null
                                  : () => _sendReport(assignment.id),
                              icon: const Icon(
                                Icons.description_outlined,
                                size: 17,
                              ),
                              label: const Text('Reporte'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    _EvidenceSection(
                      evidence: detail.evidence
                          .where((item) => !item.isReportAttachment)
                          .toList(growable: false),
                      api: context.read<AppState>().api,
                    ),
                    const SizedBox(height: 18),
                    _ReportsSection(
                      reports: detail.reports,
                      api: context.read<AppState>().api,
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Encabezado
 * ---------------------------------------------------------------------- */

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.assignment});

  final Assignment assignment;

  @override
  Widget build(BuildContext context) {
    final overdue = assignment.isOpenWork && isOverdue(assignment.dueDate);
    final address = assignment.address.isNotEmpty
        ? assignment.address
        : assignment.companyLocation;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SrColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140A0F10),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            decoration: const BoxDecoration(gradient: SrColors.heroGradient),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Icon(
                        typeIcon(assignment.type),
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            assignment.typeLabel.isEmpty
                                ? 'Asignaci�n'
                                : assignment.typeLabel.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1,
                              color: Color(0xFF8FF1F7),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Trabajo #${assignment.id}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _HeroChip(
                      label: assignment.statusLabel,
                      color: statusColor(assignment.status),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Text(
                  assignment.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 9),
                _HeroLine(
                  icon: Icons.business_rounded,
                  text: assignment.companyName.isEmpty
                      ? 'Sin empresa'
                      : assignment.companyName,
                ),
                if (address.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  _HeroLine(icon: Icons.place_outlined, text: address),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _HeroBadge(
                      icon: Icons.schedule_rounded,
                      label: assignment.dueDate == null
                          ? 'Sin fecha l�mite'
                          : dueLabel(assignment.dueDate),
                      danger: overdue,
                    ),
                    PriorityDot(priority: assignment.priority, light: true),
                  ],
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoLine(
                  icon: Icons.business_rounded,
                  label: 'Empresa',
                  value: assignment.companyName.isEmpty
                      ? 'Sin empresa asignada'
                      : assignment.companyName,
                  color: SrColors.info,
                ),
                InfoLine(
                  icon: Icons.place_outlined,
                  label: 'Direcci�n',
                  value: address,
                  color: SrColors.violet,
                ),
                if (address.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          openAssignmentDirections(context, assignment),
                      icon: const Icon(Icons.directions_rounded, size: 18),
                      label: const Text('Abrir ruta en mapas'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SrColors.violet,
                        side: BorderSide(
                          color: SrColors.violet.withValues(alpha: 0.35),
                        ),
                        minimumSize: const Size.fromHeight(44),
                        textStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                InfoLine(
                  icon: Icons.event_outlined,
                  label: 'Fecha l�mite',
                  value: assignment.dueDate == null
                      ? 'Sin fecha'
                      : '${formatDate(assignment.dueDate)} � ${dueLabel(assignment.dueDate)}',
                  color: overdue ? SrColors.danger : SrColors.orange,
                ),
                if (assignment.companyPhone.isNotEmpty)
                  InfoLine(
                    icon: Icons.phone_outlined,
                    label: 'Tel�fono de contacto',
                    value: assignment.companyPhone,
                    color: SrColors.teal,
                  ),
                if (assignment.notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: SrColors.surface2,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: SrColors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.sticky_note_2_outlined,
                              size: 15,
                              color: SrColors.muted,
                            ),
                            SizedBox(width: 5),
                            Text(
                              'Indicaciones',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.3,
                                color: SrColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          assignment.notes,
                          style: const TextStyle(fontSize: 12.8, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
                if (assignment.evidenceRequired) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: SrColors.orangeSoft,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: SrColors.orange.withValues(alpha: 0.22),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.camera_alt_outlined,
                          size: 16,
                          color: SrColors.orangeDark,
                        ),
                        SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Esta asignaci�n requiere evidencia fotogr�fica.',
                            style: TextStyle(
                              fontSize: 11.6,
                              fontWeight: FontWeight.w600,
                              color: SrColors.orangeDark,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (assignment.companyPhone.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: assignment.companyPhone),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Tel�fono copiado.')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text(
                        'Copiar tel�fono',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
                if (assignment.isClosed) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: statusColor(assignment.status)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor(assignment.status)
                            .withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          assignment.isDone
                              ? Icons.verified_rounded
                              : Icons.cancel_outlined,
                          color: statusColor(assignment.status),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            assignment.status == 'finalizada'
                                ? 'Trabajo finalizado. Queda pendiente de aprobación del administrador.'
                                : assignment.isDone
                                ? 'Asignación cerrada y aprobada por el administrador.'
                                : 'Asignaci�n cerrada como no completada.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: statusColor(assignment.status),
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroLine extends StatelessWidget {
  const _HeroLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 13.5, color: Colors.white.withValues(alpha: 0.75)),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroBadge extends StatelessWidget {
  const _HeroBadge({
    required this.icon,
    required this.label,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFFFC7BA) : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: danger
            ? const Color(0xFF7C2D12).withValues(alpha: 0.55)
            : Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: color == SrColors.muted ? const Color(0xFF8FF1F7) : color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionsCard extends StatelessWidget {
  const _ActionsCard({
    required this.working,
    required this.onFinalize,
    required this.onIncomplete,
    required this.onEvidence,
    required this.onReport,
  });

  final bool working;
  final VoidCallback onFinalize;
  final VoidCallback onIncomplete;
  final VoidCallback onEvidence;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: working ? null : onFinalize,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
          icon: working
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.task_alt_rounded, size: 20),
          label: const Text('Finalizar asignaci�n'),
        ),
        const SizedBox(height: 5),
        const Text(
          'Sube las fotos y env�a el reporte en un solo paso.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10.8, color: SrColors.mutedSoft),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: working ? null : onEvidence,
                icon: const Icon(Icons.photo_camera_outlined, size: 17),
                label: const Text('Evidencia'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: working ? null : onReport,
                icon: const Icon(Icons.description_outlined, size: 17),
                label: const Text('Reporte'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        TextButton.icon(
          onPressed: working ? null : onIncomplete,
          style: TextButton.styleFrom(foregroundColor: SrColors.danger),
          icon: const Icon(Icons.report_problem_outlined, size: 17),
          label: const Text('Marcar como no completada'),
        ),
      ],
    );
  }
}

/* -------------------------------------------------------------------------
 * Evidencias
 * ---------------------------------------------------------------------- */

class _PendingSyncCard extends StatelessWidget {
  const _PendingSyncCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: SrColors.warningSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: SrColors.warning.withValues(alpha: 0.22)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_upload_outlined, size: 19, color: SrColors.warning),
          SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'En espera de conexi�n',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: SrColors.warning,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Este cambio qued� guardado en el tel�fono. Se enviar� solo cuando vuelva el internet.',
                  style: TextStyle(
                    fontSize: 11.4,
                    color: SrColors.warning,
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

class _EvidenceSection extends StatelessWidget {
  const _EvidenceSection({required this.evidence, required this.api});

  final List<Evidence> evidence;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title: 'Evidencias', count: evidence.length),
        const SizedBox(height: 10),
        if (evidence.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SrColors.line),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: SrColors.bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.photo_library_outlined,
                    color: SrColors.muted,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'A�n no hay evidencias. Toma fotos del antes, durante y despu�s del trabajo.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SrColors.muted,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: evidence.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 9,
              mainAxisSpacing: 9,
              childAspectRatio: 1.08,
            ),
            itemBuilder: (context, index) {
              final item = evidence[index];
              final url = api.mediaUrl(
                item.filePath.isNotEmpty ? item.filePath : item.fileUrl,
              );
              return _EvidenceTile(evidence: item, url: url);
            },
          ),
      ],
    );
  }
}

class _EvidenceTile extends StatelessWidget {
  const _EvidenceTile({required this.evidence, required this.url});

  final Evidence evidence;
  final String url;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => showEvidenceViewer(
        context,
        url: url,
        title: '${evidence.type} � ${formatDate(evidence.createdAt)}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Thumbnail(url: url, radius: 13),
                Positioned(
                  left: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      evidence.type,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            relativeTime(evidence.createdAt),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: SrColors.muted),
          ),
        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Reportes
 * ---------------------------------------------------------------------- */

class _ReportsSection extends StatelessWidget {
  const _ReportsSection({required this.reports, required this.api});

  final List<Report> reports;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(title: 'Reportes enviados', count: reports.length),
        const SizedBox(height: 10),
        if (reports.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SrColors.line),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 20,
                  color: SrColors.muted,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Cuando termines el trabajo, env�a un reporte con lo realizado.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: SrColors.muted,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...reports.map(
            (report) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ReportCard(report: report, api: api),
            ),
          ),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, required this.api});

  final Report report;
  final ApiClient api;

  Color get _statusTint {
    switch (report.status) {
      case 'aprobado':
        return SrColors.success;
      case 'rechazado':
        return SrColors.danger;
      case 'en_revision':
        return SrColors.warning;
      default:
        return SrColors.cyanDark;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SrColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: _statusTint.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(
                  Icons.description_outlined,
                  size: 17,
                  color: SrColors.cyanDark,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reporte #${report.id}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      formatDate(report.createdAt, withTime: true),
                      style: const TextStyle(
                        fontSize: 10.8,
                        color: SrColors.mutedSoft,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: report.statusLabel.isEmpty
                    ? 'Pendiente'
                    : report.statusLabel,
                color: _statusTint,
              ),
            ],
          ),
          if (report.note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              report.note,
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
          ],
          if (report.evidence.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 74,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: report.evidence.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final item = report.evidence[index];
                  final url = api.mediaUrl(
                    item.filePath.isNotEmpty ? item.filePath : item.fileUrl,
                  );
                  return SizedBox(
                    width: 74,
                    child: GestureDetector(
                      onTap: () => showEvidenceViewer(
                        context,
                        url: url,
                        title: 'Foto del reporte #${report.id}',
                      ),
                      child: Thumbnail(url: url, radius: 10),
                    ),
                  );
                },
              ),
            ),
          ],
          if (report.reviewedAt != null) ...[
            const SizedBox(height: 8),
            Text(
              'Revisado el ${formatDate(report.reviewedAt, withTime: true)}',
              style: const TextStyle(fontSize: 10.8, color: SrColors.mutedSoft),
            ),
          ],
        ],
      ),
    );
  }
}
