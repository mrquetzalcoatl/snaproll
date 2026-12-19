import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'document_scan_screen.dart';

/// Abre el formulario para que el trabajador registre una asignación propia.
/// Devuelve `true` si se creó correctamente.
Future<bool?> showCreateAssignmentSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const CreateAssignmentSheet(),
  );
}

class CreateAssignmentSheet extends StatefulWidget {
  const CreateAssignmentSheet({super.key});

  @override
  State<CreateAssignmentSheet> createState() => _CreateAssignmentSheetState();
}

class _CreateAssignmentSheetState extends State<CreateAssignmentSheet> {
  final _title = TextEditingController();
  final _notes = TextEditingController();

  XFile? _photo;
  bool _saving = false;
  bool _picking = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool get _busy => _saving || _picking;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

    Future<void> _pick(ImageSource source, {bool document = false}) async {
    if (_busy) return;
    setState(() => _picking = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: 2200,
        maxHeight: 2200,
        imageQuality: 86,
      );
      if (picked == null || !mounted) return;
      XFile result = picked;
      if (document) {
        final scanned = await openDocumentScanner(context, picked);
        if (scanned == null) return; // canceló el escáner
        result = scanned;
      }
      if (!mounted) return;
      setState(() {
        _photo = result;
        _error = null;
      });
    } catch (_) {
      _showMessage('No se pudo abrir la cámara o la galería del teléfono.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }
Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    final title = _title.text.trim();
    final notes = _notes.text.trim();

    if (title.length < 3) {
      setState(() => _error = 'Escribe un título para la asignación.');
      return;
    }
    if (notes.length < 3) {
      setState(() => _error = 'Describe brevemente el trabajo a realizar.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await context.read<AppState>().createAssignment(
        title: title,
        notes: notes,
        photo: _photo == null
            ? null
            : PendingPhoto(
                path: _photo!.path,
                fileName: _photo!.name,
                type: 'Antes',
              ),
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo crear la asignación. Revisa tu conexión e inténtalo de nuevo.',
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
      padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(top: 6, bottom: 14),
                decoration: BoxDecoration(
                  color: SrColors.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: SrColors.infoSoft,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: SrColors.cyanDark.withValues(alpha: 0.22),
                    ),
                  ),
                  child: const Icon(
                    Icons.add_task_rounded,
                    color: SrColors.cyanDark,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Crear asignación',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Registra un trabajo extra o una incidencia.',
                        style: TextStyle(fontSize: 12, color: SrColors.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _saving
                      ? null
                      : () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close_rounded),
                  color: SrColors.muted,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              ErrorBanner(message: _error!),
              const SizedBox(height: 14),
            ],
            const Text(
              'Título',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _title,
              maxLength: 150,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Ej. Revisar fuga de agua en sucursal Centro',
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Descripción',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _notes,
              maxLines: 4,
              minLines: 3,
              maxLength: 1200,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Describe qué hay que hacer, dónde y cualquier detalle útil.',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                const Text(
                  'Foto inicial',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: SrColors.bg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'Opcional',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: SrColors.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Puedes adjuntar una foto del sitio o del problema. También puedes crearla sin foto.',
              style: TextStyle(
                fontSize: 11.6,
                color: SrColors.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            if (_photo == null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: SrColors.line),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_a_photo_outlined,
                      size: 20,
                      color: SrColors.mutedSoft,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Sin foto por ahora.',
                        style: TextStyle(
                          fontSize: 12,
                          color: SrColors.muted,
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (_picking)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: SrColors.orange,
                        ),
                      ),
                  ],
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.file(
                      File(_photo!.path),
                      width: 96,
                      height: 96,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        const Text(
                          'Foto lista para enviarse',
                          style: TextStyle(
                            fontSize: 12.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Se guardará como evidencia inicial.',
                          style: TextStyle(
                            fontSize: 11.2,
                            color: SrColors.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextButton.icon(
                          onPressed: _saving
                              ? null
                              : () => setState(() => _photo = null),
                          style: TextButton.styleFrom(
                            foregroundColor: SrColors.danger,
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 30),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                          ),
                          label: const Text('Quitar foto'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _pick(ImageSource.camera),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('Cámara'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: SrColors.infoSoft,
                      foregroundColor: SrColors.cyanDark,
                    ),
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
                onPressed: _busy ? null : () => _pick(ImageSource.camera, document: true),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                icon: const Icon(Icons.document_scanner_outlined, size: 18),
                label: const Text('Escanear documento'),
              ),
            ),            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: SrColors.tealSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.assignment_ind_outlined,
                    size: 17,
                    color: SrColors.teal,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'La asignación se te asignará automáticamente y aparecerá en tu bandeja.',
                      style: TextStyle(
                        fontSize: 11.6,
                        fontWeight: FontWeight.w500,
                        color: SrColors.teal,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _saving ? null : _submit,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
              icon: _saving
                  ? const SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.add_task_rounded, size: 20),
              label: Text(_saving ? 'Creando asignación…' : 'Crear asignación'),
            ),
            const SizedBox(height: 4),
            const Text(
              'El administrador podrá verla en la bandeja de trabajadores.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.8, color: SrColors.mutedSoft),
            ),
          ],
        ),
      ),
    );
  }
}
