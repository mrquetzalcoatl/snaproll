import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'document_scan_screen.dart';

const List<String> evidenceTypes = [
  'Antes',
  'Proceso',
  'Después',
  'Instalación',
  'Cierre',
];

IconData evidenceTypeIcon(String type) {
  switch (type) {
    case 'Antes':
      return Icons.history_rounded;
    case 'Proceso':
      return Icons.sync_rounded;
    case 'Después':
      return Icons.check_circle_outline_rounded;
    case 'Instalación':
      return Icons.build_circle_outlined;
    case 'Cierre':
      return Icons.lock_outline_rounded;
    default:
      return Icons.photo_camera_back_outlined;
  }
}

Future<XFile?> _pickPhoto(BuildContext context, ImageSource source, {bool document = false}) async {
  try {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: source,
      maxWidth: 2200,
      maxHeight: 2200,
      imageQuality: 82,
    );
    if (picked == null || !document || !context.mounted) return picked;
    final scanned = await openDocumentScanner(context, picked);
    return scanned; // null = usuario canceló el recorte
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo abrir la cámara o la galería del teléfono.',
          ),
        ),
      );
    }
    return null;
  }
}
class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.file,
    required this.onChanged,
    required this.label,
    this.optional = false,
  });

  final XFile? file;
  final ValueChanged<XFile?> onChanged;
  final String label;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    if (file != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              children: [
                Image.file(
                  File(file!.path),
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Material(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Quitar foto',
                      onPressed: () => onChanged(null),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickPhoto(
                      context,
                      ImageSource.camera,
                    );
                    if (picked != null) onChanged(picked);
                  },
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Repetir'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickPhoto(
                      context,
                      ImageSource.gallery,
                    );
                    if (picked != null) onChanged(picked);
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Cambiar'),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SrColors.surface2,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: SrColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          if (optional) ...[
            const SizedBox(height: 2),
            const Text(
              'Opcional, pero recomendado para respaldar el trabajo.',
              style: TextStyle(
                fontSize: 11.2,
                color: SrColors.muted,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickPhoto(context, ImageSource.camera);
                    if (picked != null) onChanged(picked);
                  },
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Cámara'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await _pickPhoto(context, ImageSource.gallery);
                    if (picked != null) onChanged(picked);
                  },
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Galería'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final picked = await _pickPhoto(context, ImageSource.camera, document: true);
                if (picked != null) onChanged(picked);
              },
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              icon: const Icon(Icons.document_scanner_outlined, size: 18),
              label: const Text('Escanear documento'),
            ),
          ),        ],
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Subir evidencia
 * ---------------------------------------------------------------------- */

Future<bool?> showEvidenceSheet(BuildContext context, int assignmentId) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _EvidenceSheet(assignmentId: assignmentId),
  );
}

class _EvidenceSheet extends StatefulWidget {
  const _EvidenceSheet({required this.assignmentId});

  final int assignmentId;

  @override
  State<_EvidenceSheet> createState() => _EvidenceSheetState();
}

class _EvidenceSheetState extends State<_EvidenceSheet> {
  final _note = TextEditingController();

  String _type = evidenceTypes.first;
  XFile? _file;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    if (_file == null) {
      setState(() => _error = 'Selecciona o toma una foto para la evidencia.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await context.read<AppState>().uploadEvidence(
        assignmentId: widget.assignmentId,
        type: _type,
        note: _note.text.trim(),
        filePath: _file!.path,
        fileName: _file!.name,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo subir la evidencia. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Subir evidencia',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            const Text(
              'Documenta el trabajo con una foto clara.',
              style: TextStyle(
                fontSize: 12.5,
                color: SrColors.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            if (_error != null) ...[
              ErrorBanner(message: _error!),
              const SizedBox(height: 14),
            ],
            const Text(
              'Tipo de evidencia',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final type in evidenceTypes)
                  ChoiceChip(
                    label: Text(type),
                    selected: _type == type,
                    showCheckmark: false,
                    avatar: Icon(
                      evidenceTypeIcon(type),
                      size: 16,
                      color: _type == type
                          ? SrColors.orangeDark
                          : SrColors.muted,
                    ),
                    onSelected: (_) => setState(() => _type = type),
                    backgroundColor: Colors.white,
                    selectedColor: SrColors.orange.withValues(alpha: 0.13),
                    side: BorderSide(
                      color: _type == type
                          ? SrColors.orange.withValues(alpha: 0.4)
                          : SrColors.line,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _type == type
                          ? SrColors.orangeDark
                          : SrColors.muted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _PhotoPicker(
              file: _file,
              label: 'Foto de la evidencia',
              onChanged: (value) => setState(() {
                _file = value;
                _error = null;
              }),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _note,
              maxLines: 3,
              minLines: 2,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nota (opcional)',
                hintText: 'Ej. Cámara instalada en la recepción.',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Subir evidencia'),
            ),
          ],
        ),
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Enviar reporte
 * ---------------------------------------------------------------------- */

Future<bool?> showReportSheet(BuildContext context, int assignmentId) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ReportSheet(assignmentId: assignmentId),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.assignmentId});

  final int assignmentId;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();

  XFile? _file;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    if (_note.text.trim().length < 3) {
      setState(() => _error = 'Escribe una descripción del trabajo realizado.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await context.read<AppState>().createReport(
        assignmentId: widget.assignmentId,
        note: _note.text.trim(),
        filePath: _file?.path,
        fileName: _file?.name,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo enviar el reporte. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enviar reporte',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            const Text(
              'Describe lo que hiciste. El reporte se enviará al administrador para su revisión.',
              style: TextStyle(
                fontSize: 12.5,
                color: SrColors.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            if (_error != null) ...[
              ErrorBanner(message: _error!),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _note,
              maxLines: 6,
              minLines: 4,
              maxLength: 2000,
              autofocus: false,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Reporte del trabajo',
                hintText: 'Ej. Se instalaron 4 cámaras, se configuró el grabador y se probó la grabación.',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 6),
            _PhotoPicker(
              file: _file,
              label: 'Foto del reporte',
              optional: true,
              onChanged: (value) => setState(() {
                _file = value;
                _error = null;
              }),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Enviar reporte'),
            ),
          ],
        ),
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Utilidades visuales de evidencia
 * ---------------------------------------------------------------------- */

Future<void> showEvidenceViewer(
  BuildContext context, {
  required String url,
  required String title,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Flexible(
            child: InteractiveViewer(
              maxScale: 5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const SizedBox(
                      height: 240,
                      child: Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    );
                  },
                  errorBuilder: (context, error, stack) => Container(
                    height: 220,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: SrColors.ink2,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      'No se pudo cargar la imagen.',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );
}
