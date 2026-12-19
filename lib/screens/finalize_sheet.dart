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

/// Resultado de finalizar una asignación: enviada al servidor o guardada en
/// el teléfono para enviarse cuando vuelva la conexión.
enum FinalizeResult { sent, queued }

/// Abre la hoja para finalizar la asignación: reporte + evidencias en un
/// solo envío.
Future<FinalizeResult?> showFinalizeSheet(
  BuildContext context,
  Assignment assignment,
) {
  return showModalBottomSheet<FinalizeResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FinalizeSheet(assignment: assignment),
  );
}

class _Shot {
  const _Shot({required this.file, required this.document});

  final XFile file;
  final bool document;

  String get type => document ? 'Reporte' : 'Cierre';
  String get label => document ? 'Documento' : 'Foto';
}

class FinalizeSheet extends StatefulWidget {
  const FinalizeSheet({super.key, required this.assignment});

  final Assignment assignment;

  @override
  State<FinalizeSheet> createState() => _FinalizeSheetState();
}

class _FinalizeSheetState extends State<FinalizeSheet> {
  static const int _maxPhotos = 8;

  final _note = TextEditingController();
  final List<_Shot> _shots = [];

  bool _saving = false;
  bool _picking = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  bool get _busy => _saving || _picking;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<XFile?> _pick(ImageSource source, {bool document = false}) async {
    try {
      return await ImagePicker().pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.rear,
        maxWidth: document ? 2000 : 1800,
        maxHeight: document ? 2000 : 1800,
        imageQuality: document ? 88 : 78,
      );
    } catch (_) {
      _showMessage('No se pudo abrir la cámara o la galería del teléfono.');
      return null;
    }
  }

  void _addShot(XFile file, {required bool document}) {
    if (!mounted) return;
    setState(() {
      _shots.add(_Shot(file: file, document: document));
      _error = null;
    });
  }

  bool get _canAdd => _shots.length < _maxPhotos;

  Future<void> _addPhoto() async {
    if (_busy) return;
    if (!_canAdd) {
      setState(() => _error = 'Puedes adjuntar hasta $_maxPhotos fotos.');
      return;
    }

    setState(() => _picking = true);
    final picked = await _pick(ImageSource.camera);
    if (mounted) setState(() => _picking = false);
    if (picked == null) return;

    _addShot(picked, document: false);
  }

  Future<void> _addFromGallery() async {
    if (_busy) return;
    if (!_canAdd) {
      setState(() => _error = 'Puedes adjuntar hasta $_maxPhotos fotos.');
      return;
    }

    setState(() => _picking = true);
    final picked = await _pick(ImageSource.gallery);
    if (mounted) setState(() => _picking = false);
    if (picked == null) return;

    _addShot(picked, document: false);
  }

  Future<void> _addDocument() async {
    if (_busy) return;
    if (!_canAdd) {
      setState(() => _error = 'Puedes adjuntar hasta $_maxPhotos fotos.');
      return;
    }

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Escanear documento',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tomaremos la foto y podrás ajustar las 4 esquinas para enderezarla.',
                style: TextStyle(
                  fontSize: 12,
                  color: SrColors.muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const SoftIcon(
                  icon: Icons.photo_camera_outlined,
                  color: SrColors.orange,
                  size: 40,
                ),
                title: const Text(
                  'Tomar foto',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Con la cámara del teléfono'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const SoftIcon(
                  icon: Icons.photo_library_outlined,
                  color: SrColors.cyanDark,
                  size: 40,
                ),
                title: const Text(
                  'Elegir de galería',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Una foto que ya tengas guardada'),
                onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) return;

    setState(() => _picking = true);
    final picked = await _pick(source, document: true);
    if (mounted) setState(() => _picking = false);
    if (picked == null || !mounted) return;

    final corrected = await openDocumentScanner(context, picked);
    if (corrected == null) return;

    _addShot(corrected, document: true);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();

    final note = _note.text.trim();
    if (note.length < 3) {
      setState(() => _error = 'Escribe el reporte del trabajo realizado.');
      return;
    }
    if (_shots.isEmpty && widget.assignment.evidenceRequired) {
      setState(
        () => _error = 'Agrega al menos una foto del trabajo para finalizar.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final queued = await context.read<AppState>().finalizeAssignment(
        assignmentId: widget.assignment.id,
        note: note,
        photos: [
          for (final shot in _shots)
            PendingPhoto(
              path: shot.file.path,
              fileName: shot.file.name,
              type: shot.type,
            ),
        ],
      );
      if (mounted) {
        Navigator.pop(
          context,
          queued ? FinalizeResult.queued : FinalizeResult.sent,
        );
      }
    } on ApiException catch (error) {
      if (error.status == 409) {
        // La asignación ya se envió (por ejemplo, se perdió la respuesta
        // anterior por la red). Se trata como finalizada para no duplicar.
        if (mounted) Navigator.pop(context, FinalizeResult.sent);
        return;
      }
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo guardar el envío. Revisa el espacio del teléfono e inténtalo de nuevo.',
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
                    color: SrColors.orangeSoft,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: SrColors.orange.withValues(alpha: 0.22),
                    ),
                  ),
                  child: const Icon(
                    Icons.task_alt_rounded,
                    color: SrColors.orangeDark,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Finalizar asignación',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Fotos y reporte se envían juntos, en un solo paso.',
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
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
              decoration: BoxDecoration(
                color: SrColors.surface2,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: SrColors.line),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.assignment_outlined,
                    size: 18,
                    color: SrColors.teal,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.assignment.companyName.isEmpty
                          ? widget.assignment.title
                          : '${widget.assignment.title} · ${widget.assignment.companyName}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.4,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              ErrorBanner(message: _error!),
              const SizedBox(height: 14),
            ],
            Row(
              children: [
                const Text(
                  'Fotos del trabajo',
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
                  child: Text(
                    '${_shots.length}/$_maxPhotos',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: SrColors.muted,
                    ),
                  ),
                ),
                const Spacer(),
                if (widget.assignment.evidenceRequired)
                  const Text(
                    'Requeridas',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: SrColors.orangeDark,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Agrega fotos del antes, durante y después. Usa “Documento” para hojas o reportes firmados: se enderezan automáticamente.',
              style: TextStyle(
                fontSize: 11.6,
                color: SrColors.muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            if (_shots.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: SrColors.line),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.add_a_photo_outlined,
                      size: 20,
                      color: SrColors.mutedSoft,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Aún no has agregado fotos. Toca “Foto” o “Documento”.',
                        style: TextStyle(
                          fontSize: 12,
                          color: SrColors.muted,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  for (var i = 0; i < _shots.length; i++)
                    _ShotTile(
                      shot: _shots[i],
                      onRemove: _saving
                          ? null
                          : () => setState(() {
                              _shots.removeAt(i);
                              _error = null;
                            }),
                      onTap: () => _preview(_shots[i]),
                    ),
                  if (_canAdd)
                    _AddTile(onTap: _busy ? null : _addPhoto, busy: _picking),
                ],
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _addPhoto,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('Foto'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : _addDocument,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                      backgroundColor: SrColors.tealSoft,
                      foregroundColor: SrColors.teal,
                    ),
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Documento'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 48,
                  height: 46,
                  child: IconButton.outlined(
                    tooltip: 'Elegir de galería',
                    onPressed: _busy ? null : _addFromGallery,
                    icon: const Icon(Icons.photo_library_outlined, size: 19),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Reporte del trabajo',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _note,
              maxLines: 5,
              minLines: 3,
              maxLength: 2000,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Ej. Se instalaron 4 cámaras, se configuró el grabador y se probó la grabación.',
                alignLabelWithHint: true,
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: SrColors.tealSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.send_rounded,
                    size: 17,
                    color: SrColors.teal,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _shots.isEmpty
                          ? 'El reporte se enviará al administrador para revisión.'
                          : 'Se enviarán ${_shots.length} foto${_shots.length == 1 ? '' : 's'} y el reporte al administrador.',
                      style: const TextStyle(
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
                  : const Icon(Icons.task_alt_rounded, size: 20),
              label: Text(
                _saving
                    ? 'Enviando evidencias y reporte…'
                    : 'Finalizar asignación',
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Al finalizar, el administrador recibirá las fotos y el reporte juntos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.8, color: SrColors.mutedSoft),
            ),
          ],
        ),
      ),
    );
  }

  void _preview(_Shot shot) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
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
                    shot.document ? 'Documento enderezado' : 'Foto del trabajo',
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
            Flexible(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Image.file(File(shot.file.path), fit: BoxFit.contain),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShotTile extends StatelessWidget {
  const _ShotTile({required this.shot, required this.onTap, this.onRemove});

  final _Shot shot;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 96,
        height: 96,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: SrColors.line),
          color: SrColors.surface2,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(File(shot.file.path), fit: BoxFit.cover),
            Positioned(
              left: 5,
              bottom: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  shot.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 3,
              top: 3,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap, this.busy = false});

  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: SrColors.orangeSoft,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: SrColors.orange.withValues(alpha: 0.35),
            width: 1.4,
          ),
        ),
        child: Center(
          child: busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: SrColors.orangeDark,
                  ),
                )
              : const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_a_photo_outlined,
                      color: SrColors.orangeDark,
                      size: 21,
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Agregar',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: SrColors.orangeDark,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
