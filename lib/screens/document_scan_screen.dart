import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';

/// Abre el editor de recorte en perspectiva para una foto de documento.
/// Devuelve un archivo JPG ya enderezado, o `null` si se cancela.
Future<XFile?> openDocumentScanner(BuildContext context, XFile source) {
  return Navigator.of(context).push<XFile>(
    MaterialPageRoute(builder: (_) => DocumentScanScreen(source: source)),
  );
}

/// Imagen preparada para el editor: una copia de trabajo (JPG reducido) para
/// aplicar la homografía, píxeles RGBA para la vista previa y una copia ligera
/// para calcular los filtros sin bloquear la interfaz.
class PreparedDocumentImage {
  const PreparedDocumentImage({
    required this.workingBytes,
    required this.previewRgba,
    required this.previewWidth,
    required this.previewHeight,
    required this.filterBytes,
  });

  final Uint8List workingBytes;
  final Uint8List previewRgba;
  final int previewWidth;
  final int previewHeight;
  final Uint8List filterBytes;
}

/// Filtros que se pueden aplicar después de enderezar el documento.
enum DocumentFilter {
  original('Original', Icons.image_outlined),
  enhance('Mejorar', Icons.auto_awesome_rounded),
  shadowless('Sin sombras', Icons.wb_sunny_outlined),
  grayscale('Grises', Icons.tonality_rounded),
  blackWhite('Texto', Icons.text_fields_rounded);

  const DocumentFilter(this.label, this.icon);

  final String label;
  final IconData icon;

  static DocumentFilter fromName(String? name) {
    for (final filter in values) {
      if (filter.name == name) return filter;
    }
    return original;
  }
}

PreparedDocumentImage? prepareDocumentImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;

  final baked = img.bakeOrientation(decoded);
  final width = baked.width;
  final height = baked.height;
  if (width < 2 || height < 2) return null;

  double scaleFor(int maxSide) =>
      math.min(1.0, maxSide / math.max(width, height));

  final workingScale = scaleFor(2000);
  final working = workingScale < 1
      ? img.copyResize(
          baked,
          width: math.max(2, (width * workingScale).round()),
          height: math.max(2, (height * workingScale).round()),
          interpolation: img.Interpolation.average,
        )
      : baked;

  final previewScale = scaleFor(1400);
  final preview = previewScale < 1
      ? img.copyResize(
          baked,
          width: math.max(2, (width * previewScale).round()),
          height: math.max(2, (height * previewScale).round()),
          interpolation: img.Interpolation.average,
        )
      : baked;

  // Los filtros se previsualizan a 760 px: suficiente para valorar el
  // resultado y rápido incluso en teléfonos modestos.
  final filterScale = scaleFor(760);
  final filterPreview = filterScale < 1
      ? img.copyResize(
          baked,
          width: math.max(2, (width * filterScale).round()),
          height: math.max(2, (height * filterScale).round()),
          interpolation: img.Interpolation.average,
        )
      : baked;

  return PreparedDocumentImage(
    workingBytes: Uint8List.fromList(img.encodeJpg(working, quality: 88)),
    previewRgba: preview.getBytes(order: img.ChannelOrder.rgba),
    previewWidth: preview.width,
    previewHeight: preview.height,
    filterBytes: Uint8List.fromList(img.encodeJpg(filterPreview, quality: 84)),
  );
}

bool isValidDocumentQuadrilateral(List<double> coordinates) {
  if (coordinates.length != 8 ||
      coordinates.any((value) => !value.isFinite || value < 0 || value > 1)) {
    return false;
  }

  final points = [
    for (var i = 0; i < 4; i++)
      Offset(coordinates[i * 2], coordinates[i * 2 + 1]),
  ];
  var area = 0.0;
  var winding = 0;

  for (var i = 0; i < points.length; i++) {
    final a = points[i];
    final b = points[(i + 1) % points.length];
    final c = points[(i + 2) % points.length];
    area += a.dx * b.dy - b.dx * a.dy;

    final cross = (b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx);
    if (cross.abs() < 0.0001) return false;
    final currentWinding = cross.sign.toInt();
    if (winding != 0 && currentWinding != winding) return false;
    winding = currentWinding;
  }

  return area.abs() / 2 >= 0.02;
}

/// Editor de documentos: detecta el borde de la hoja y permite ajustar las
/// cuatro esquinas antes de aplicar la corrección de perspectiva (homografía).
class DocumentScanScreen extends StatefulWidget {
  const DocumentScanScreen({super.key, required this.source});

  final XFile source;

  @override
  State<DocumentScanScreen> createState() => _DocumentScanScreenState();
}

class _DocumentScanScreenState extends State<DocumentScanScreen> {
  static const _inset = [
    Offset(0.06, 0.06),
    Offset(0.94, 0.06),
    Offset(0.94, 0.94),
    Offset(0.06, 0.94),
  ];

  final List<Offset> _corners = List<Offset>.of(_inset);

  Uint8List? _bytes;
  Uint8List? _filterBytes;
  ui.Image? _preview;
  ui.Image? _filteredPreview;
  bool _loading = true;
  bool _detecting = false;
  bool _saving = false;
  bool _filtering = false;
  bool _autoDetected = false;
  String? _error;
  int? _dragIndex;
  DocumentFilter _filter = DocumentFilter.original;
  int _filterRequest = 0;
  final Map<DocumentFilter, ui.Image> _filterCache = {};

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _filterRequest++;
    _clearFilterCache();
    _filteredPreview = null;
    _preview?.dispose();
    _preview = null;
    super.dispose();
  }

  /// Libera las miniaturas ya calculadas cuando se recarga o se cierra el
  /// editor para no retener imágenes en memoria.
  void _clearFilterCache() {
    for (final image in _filterCache.values) {
      image.dispose();
    }
    _filterCache.clear();
  }

  Future<void> _prepare() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final bytes = await widget.source.readAsBytes();

      // El trabajo pesado (decodificar, orientar y reducir) se hace en un
      // isolate para no bloquear la interfaz ni duplicar la memoria del
      // archivo original en el hilo principal.
      final prepared = await compute(
        prepareDocumentImage,
        bytes,
        debugLabel: 'snaproll-doc-prepare',
      );
      if (prepared == null) {
        throw const FormatException('La imagen no se pudo leer.');
      }

      final preview = await _toUiImage(
        prepared.previewRgba,
        prepared.previewWidth,
        prepared.previewHeight,
      );

      if (!mounted) return;
      setState(() {
        _bytes = prepared.workingBytes;
        _filterBytes = prepared.filterBytes;
        _preview = preview;
        _filteredPreview = null;
        _filter = DocumentFilter.original;
        _clearFilterCache();
        _autoDetected = false;
      });

      await _detect();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo abrir la imagen. Vuelve e intenta con otra foto.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<ui.Image> _toUiImage(Uint8List rgba, int width, int height) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  Future<ui.Image> _decodeUiImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  void _selectFilter(DocumentFilter filter) {
    if (_filter == filter && !_filtering) return;
    HapticFeedback.selectionClick();

    if (filter == DocumentFilter.original) {
      _filterRequest++;
      setState(() {
        _filter = filter;
        _filteredPreview = null;
        _filtering = false;
      });
      return;
    }

    final cached = _filterCache[filter];
    if (cached != null) {
      setState(() {
        _filter = filter;
        _filteredPreview = cached;
        _filtering = false;
      });
      return;
    }

    final bytes = _filterBytes;
    if (bytes == null) return;

    final request = ++_filterRequest;
    setState(() {
      _filter = filter;
      _filtering = true;
    });

    () async {
      try {
        final filtered = await compute(filterDocumentImage, <String, dynamic>{
          'bytes': bytes,
          'filter': filter.name,
          'quality': 82,
        }, debugLabel: 'snaproll-doc-filter-preview');
        final image = await _decodeUiImage(filtered);
        if (!mounted || request != _filterRequest) return;
        _filterCache[filter] = image;
        setState(() {
          _filteredPreview = image;
          _filtering = false;
        });
      } catch (_) {
        if (!mounted || request != _filterRequest) return;
        setState(() => _filtering = false);
      }
    }();
  }

  // Recorte obligatorio: no se permite usar la foto original sin recortar.

  Future<void> _detect() async {
    final bytes = _bytes;
    if (bytes == null || _detecting) return;

    setState(() => _detecting = true);
    try {
      final detected = await compute(
        detectDocumentCorners,
        bytes,
        debugLabel: 'snaproll-doc-detect',
      );
      if (!mounted) return;
      if (detected.length == 8 && isValidDocumentQuadrilateral(detected)) {
        const fallback = <double>[
          0.06,
          0.06,
          0.94,
          0.06,
          0.94,
          0.94,
          0.06,
          0.94,
        ];
        var auto = false;
        for (var i = 0; i < 8; i++) {
          if ((detected[i] - fallback[i]).abs() > 0.002) {
            auto = true;
            break;
          }
        }
        setState(() {
          for (var i = 0; i < 4; i++) {
            _corners[i] = Offset(detected[i * 2], detected[i * 2 + 1]);
          }
          _autoDetected = auto;
          _error = null;
        });
      }
    } catch (_) {
      // La detección automática es una ayuda: si falla, el usuario puede
      // ajustar las esquinas a mano las veces que sea necesario.
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  void _resetCorners() {
    setState(() {
      for (var i = 0; i < 4; i++) {
        _corners[i] = _inset[i];
      }
    });
  }

  Future<void> _apply() async {
    final bytes = _bytes;
    if (bytes == null || _saving) return;

    final coordinates = [
      for (final corner in _corners) ...[corner.dx, corner.dy],
    ];
    if (!isValidDocumentQuadrilateral(coordinates)) {
      setState(() => _error = 'Marca bien las cuatro esquinas del documento.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final output = await compute(warpDocument, <String, dynamic>{
        'bytes': bytes,
        'corners': coordinates,
        'filter': _filter.name,
      }, debugLabel: 'snaproll-doc-warp');

      final dir = await Directory.systemTemp.createTemp('snaproll_doc_');
      final file = File(
        '${dir.path}/documento_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(output, flush: true);

      if (mounted) {
        Navigator.pop(
          context,
          XFile(file.path, name: 'documento.jpg', mimeType: 'image/jpeg'),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo enderezar el documento. Ajusta las 4 esquinas e inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final original = _preview;
    final preview = _filteredPreview ?? original;

    return Scaffold(
      backgroundColor: const Color(0xFF070B0C),
      appBar: AppBar(
        backgroundColor: const Color(0xFF070B0C),
        foregroundColor: Colors.white,
        title: const Text('Escanear documento'),
        actions: [
          TextButton(
            onPressed: _detecting || _saving ? null : _detect,
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF8FF1F7),
            ),
            child: const Text('Detectar'),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: SrColors.orange),
              )
            : preview == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.image_not_supported_outlined,
                        color: Colors.white54,
                        size: 42,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _error ?? 'No se pudo abrir la imagen.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Volver y tomar otra'),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                            child: _Editor(
                              image: preview,
                              corners: _corners,
                              dragIndex: _dragIndex,
                              onDragStart: (index) {
                                HapticFeedback.selectionClick();
                                setState(() => _dragIndex = index);
                              },
                              onDrag: (index, delta, size) {
                                final next = Offset(
                                  (_corners[index].dx + delta.dx / size.width)
                                      .clamp(0.0, 1.0),
                                  (_corners[index].dy + delta.dy / size.height)
                                      .clamp(0.0, 1.0),
                                );
                                setState(() => _corners[index] = next);
                              },
                              onDragEnd: () =>
                                  setState(() => _dragIndex = null),
                            ),
                          ),
                        ),
                        if (_filtering)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xE60A0F10),
                                    borderRadius: BorderRadius.circular(30),
                                    border: Border.all(
                                      color: const Color(0xFF2A3A3E),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Color(0xFF8FF1F7),
                                        ),
                                      ),
                                      SizedBox(width: 9),
                                      Text(
                                        'Aplicando filtro…',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0D1416),
                      border: Border(top: BorderSide(color: Color(0xFF1C2A2D))),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null) ...[
                            Text(
                              _error!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFFFB4A2),
                                fontSize: 11.5,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          SizedBox(
                            height: 32,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: DocumentFilter.values.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 6),
                              itemBuilder: (context, index) {
                                final filter = DocumentFilter.values[index];
                                return _FilterChip(
                                  filter: filter,
                                  selected: filter == _filter,
                                  onTap: _saving ? null : () => _selectFilter(filter),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(
                                _autoDetected
                                    ? Icons.check_circle_rounded
                                    : Icons.crop_free_rounded,
                                size: 13,
                                color: _autoDetected
                                    ? const Color(0xFF62D68B)
                                    : Colors.white38,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  _detecting
                                      ? 'Buscando bordes...'
                                      : _autoDetected
                                          ? 'Bordes detectados. Ajusta las esquinas y recorta.'
                                          : 'Ajusta las 4 esquinas y pulsa “Recortar y enderezar”.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 10.8,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              if (_detecting || _filtering)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFF8FF1F7),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: FilledButton.icon(
                              onPressed: _saving || _detecting ? null : _apply,
                              style: FilledButton.styleFrom(
                                backgroundColor: SrColors.orange,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: _saving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                    )
                                  : const Icon(Icons.crop_rounded, size: 20),
                              label: Text(
                                _saving ? 'Recortando...' : 'Recortar y enderezar',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: _saving ? null : _resetCorners,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white54,
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                textStyle: const TextStyle(fontSize: 11.5),
                              ),
                              child: const Text('Restablecer esquinas'),
                            ),
                          ),
                          const Text('Ajusta las 4 esquinas y toca el botón naranja para recortar.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 10.5, height: 1.2)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/* -------------------------------------------------------------------------
 * Visor con esquinas arrastrables
 * ---------------------------------------------------------------------- */

class _Editor extends StatelessWidget {
  const _Editor({
    required this.image,
    required this.corners,
    required this.dragIndex,
    required this.onDragStart,
    required this.onDrag,
    required this.onDragEnd,
  });

  final ui.Image image;
  final List<Offset> corners;
  final int? dragIndex;
  final ValueChanged<int> onDragStart;
  final void Function(int index, Offset delta, Size size) onDrag;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: image.width / image.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final points = [
            for (final corner in corners)
              Offset(corner.dx * size.width, corner.dy * size.height),
          ];

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RawImage(image: image, fit: BoxFit.fill),
              ),
              Positioned.fill(
                child: CustomPaint(painter: _QuadPainter(points: points)),
              ),
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: points[i].dx - 24,
                  top: points[i].dy - 24,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => onDragStart(i),
                    onPanUpdate: (details) => onDrag(i, details.delta, size),
                    onPanEnd: (_) => onDragEnd(),
                    onPanCancel: onDragEnd,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: dragIndex == i
                                  ? SrColors.orange
                                  : const Color(0xFF8FF1F7),
                              width: 3.5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (dragIndex != null)
                Positioned(
                  left: (points[dragIndex!].dx - 48)
                      .clamp(0.0, math.max(0.0, size.width - 96))
                      .toDouble(),
                  top: points[dragIndex!].dy > 132
                      ? points[dragIndex!].dy - 118
                      : (points[dragIndex!].dy + 34)
                            .clamp(0.0, math.max(0.0, size.height - 96))
                            .toDouble(),
                  child: IgnorePointer(
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: SrColors.orange, width: 2.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x99000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipOval(
                        child: CustomPaint(
                          painter: _LoupePainter(
                            image: image,
                            focus: corners[dragIndex!],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Lupa que aparece junto a la esquina activa para colocarla con precisión.
class _LoupePainter extends CustomPainter {
  const _LoupePainter({required this.image, required this.focus});

  final ui.Image image;
  final Offset focus;

  static const _zoom = 2.6;

  @override
  void paint(Canvas canvas, Size size) {
    final srcWidth = size.width / _zoom;
    final srcHeight = size.height / _zoom;
    final center = Offset(focus.dx * image.width, focus.dy * image.height);
    final left = (center.dx - srcWidth / 2)
        .clamp(0.0, math.max(0.0, image.width - srcWidth))
        .toDouble();
    final top = (center.dy - srcHeight / 2)
        .clamp(0.0, math.max(0.0, image.height - srcHeight))
        .toDouble();

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(left, top, srcWidth, srcHeight),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.high,
    );

    final cross = Paint()
      ..color = const Color(0xCCFF7A4D)
      ..strokeWidth = 1.2;
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawLine(c.translate(-9, 0), c.translate(9, 0), cross);
    canvas.drawLine(c.translate(0, -9), c.translate(0, 9), cross);
  }

  @override
  bool shouldRepaint(covariant _LoupePainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.focus != focus;
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.filter,
    required this.selected,
    required this.onTap,
  });

  final DocumentFilter filter;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? SrColors.orange : const Color(0xFF162024),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? SrColors.orange : const Color(0xFF2A3A3E),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                filter.icon,
                size: 15,
                color: selected ? Colors.white : const Color(0xFF8FF1F7),
              ),
              const SizedBox(width: 6),
              Text(
                filter.label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuadPainter extends CustomPainter {
  const _QuadPainter({required this.points});

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length != 4) return;

    final quad = Path()..addPolygon(points, true);
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addPolygon(points, true);

    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.52),
    );

    canvas.drawPath(
      quad,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = const Color(0xFF8FF1F7),
    );
  }

  @override
  bool shouldRepaint(covariant _QuadPainter oldDelegate) {
    if (oldDelegate.points.length != points.length) return true;
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}

/* -------------------------------------------------------------------------
 * Detección automática de bordes (componente claro más grande)
 * ---------------------------------------------------------------------- */

/// Devuelve 8 valores normalizados [x1,y1, x2,y2, x3,y3, x4,y4] en el orden
/// superior-izquierda, superior-derecha, inferior-derecha, inferior-izquierda.
List<double> detectDocumentCorners(Uint8List bytes) {
  const fallback = <double>[0.06, 0.06, 0.94, 0.06, 0.94, 0.94, 0.06, 0.94];

  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return fallback;

    final source = img.bakeOrientation(decoded);
    final longest = math.max(source.width, source.height);
    if (longest < 16) return fallback;

    final scale = math.min(1.0, 360 / longest);
    final small = scale < 1
        ? img.copyResize(
            source,
            width: math.max(2, (source.width * scale).round()),
            height: math.max(2, (source.height * scale).round()),
            interpolation: img.Interpolation.average,
          )
        : source;

    final w = small.width;
    final h = small.height;
    if (w < 16 || h < 16) return fallback;

    final gray = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        gray[y * w + x] = small.getPixel(x, y).luminance.round().clamp(0, 255);
      }
    }

    final candidates = <_QuadCandidate>[];

    // Estrategia 1: región clara más grande (hoja blanca sobre fondo oscuro).
    final threshold = _otsuThreshold(gray);
    _addComponentCandidate(
      candidates,
      _largestComponent(_thresholdMask(gray, threshold, true), w, h),
      w,
      h,
    );

    // Estrategia 2: diferencia contra el color del borde (funciona con hojas
    // oscuras, fondos claros y sombras suaves).
    final distance = _backgroundDistance(gray, w, h);
    final distanceThreshold = _otsuThreshold(distance);
    if (distanceThreshold >= 6) {
      _addComponentCandidate(
        candidates,
        _largestComponent(
          _thresholdMask(distance, distanceThreshold, true),
          w,
          h,
        ),
        w,
        h,
      );
    }

    if (candidates.isEmpty) return fallback;
    candidates.sort((a, b) => b.score.compareTo(a.score));
    final best = candidates.first;
    if (best.score <= 0) return fallback;

    // Si la hoja llena casi toda la foto, no hay borde que recortar.
    if (best.touches == 15 && best.area >= 0.92) {
      return <double>[0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0];
    }

    return best.coordinates;
  } catch (_) {
    return fallback;
  }
}

class _Component {
  const _Component(this.count, this.touches, this.pixels);

  final int count;
  final int touches;
  final List<int> pixels;
}

class _QuadCandidate {
  const _QuadCandidate({
    required this.coordinates,
    required this.score,
    required this.area,
    required this.touches,
  });

  final List<double> coordinates;
  final double score;
  final double area;
  final int touches;
}

Uint8List _thresholdMask(Uint8List gray, int threshold, bool bright) {
  final mask = Uint8List(gray.length);
  if (bright) {
    for (var i = 0; i < gray.length; i++) {
      mask[i] = gray[i] >= threshold ? 1 : 0;
    }
  } else {
    for (var i = 0; i < gray.length; i++) {
      mask[i] = gray[i] < threshold ? 1 : 0;
    }
  }
  return mask;
}

_Component? _largestComponent(Uint8List mask, int w, int h) {
  final total = w * h;
  final visited = Uint8List(total);
  final stack = <int>[];
  _Component? best;

  for (var start = 0; start < total; start++) {
    if (mask[start] != 1 || visited[start] == 1) continue;

    stack
      ..clear()
      ..add(start);
    visited[start] = 1;

    var count = 0;
    var touches = 0;
    final pixels = <int>[];

    while (stack.isNotEmpty) {
      final index = stack.removeLast();
      count++;
      pixels.add(index);

      final x = index % w;
      final y = index ~/ w;
      if (x == 0) touches |= 1;
      if (x == w - 1) touches |= 2;
      if (y == 0) touches |= 4;
      if (y == h - 1) touches |= 8;

      if (x > 0 && mask[index - 1] == 1 && visited[index - 1] == 0) {
        visited[index - 1] = 1;
        stack.add(index - 1);
      }
      if (x < w - 1 && mask[index + 1] == 1 && visited[index + 1] == 0) {
        visited[index + 1] = 1;
        stack.add(index + 1);
      }
      if (y > 0 && mask[index - w] == 1 && visited[index - w] == 0) {
        visited[index - w] = 1;
        stack.add(index - w);
      }
      if (y < h - 1 && mask[index + w] == 1 && visited[index + w] == 0) {
        visited[index + w] = 1;
        stack.add(index + w);
      }
    }

    if (best == null || count > best.count) {
      best = _Component(count, touches, pixels);
    }
  }

  return best;
}

void _addComponentCandidate(
  List<_QuadCandidate> candidates,
  _Component? component,
  int w,
  int h,
) {
  if (component == null) return;

  final total = w * h;
  if (component.count < total * 0.08) return;

  if (component.touches == 15 && component.count >= total * 0.92) {
    candidates.add(
      const _QuadCandidate(
        coordinates: <double>[0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0],
        score: 1.0,
        area: 1.0,
        touches: 15,
      ),
    );
    return;
  }

  var minSum = double.infinity;
  var maxSum = -double.infinity;
  var minDiff = double.infinity;
  var maxDiff = -double.infinity;
  var tl = -1, tr = -1, br = -1, bl = -1;

  for (final index in component.pixels) {
    final x = (index % w).toDouble();
    final y = (index ~/ w).toDouble();
    final sum = x + y;
    final diff = x - y;

    if (sum < minSum) {
      minSum = sum;
      tl = index;
    }
    if (sum > maxSum) {
      maxSum = sum;
      br = index;
    }
    if (diff > maxDiff) {
      maxDiff = diff;
      tr = index;
    }
    if (diff < minDiff) {
      minDiff = diff;
      bl = index;
    }
  }

  if (tl < 0 || tr < 0 || br < 0 || bl < 0) return;

  final raw = <Offset>[
    Offset((tl % w) / w, (tl ~/ w) / h),
    Offset((tr % w) / w, (tr ~/ w) / h),
    Offset((br % w) / w, (br ~/ w) / h),
    Offset((bl % w) / w, (bl ~/ w) / h),
  ];
  final ordered = _orderCorners(raw);
  final coordinates = <double>[
    for (final corner in ordered) ...[corner.dx, corner.dy],
  ];

  if (!isValidDocumentQuadrilateral(coordinates)) return;

  final widthSpan = math.max(
    (ordered[1] - ordered[0]).distance,
    (ordered[2] - ordered[3]).distance,
  );
  final heightSpan = math.max(
    (ordered[3] - ordered[0]).distance,
    (ordered[2] - ordered[1]).distance,
  );
  if (widthSpan < 0.3 || heightSpan < 0.3) return;

  final area = _quadArea(ordered);
  var score = 1.0 - (area - 0.55).abs();
  if (component.touches == 15) {
    score -= 0.35;
  } else if (component.touches != 0) {
    score -= 0.06;
  }

  final aspect = widthSpan / math.max(0.000001, heightSpan);
  if (aspect < 0.25 || aspect > 4.5) score -= 0.4;

  candidates.add(
    _QuadCandidate(
      coordinates: coordinates,
      score: score,
      area: area,
      touches: component.touches,
    ),
  );
}

List<Offset> _orderCorners(List<Offset> raw) {
  final center = Offset(
    raw.fold<double>(0, (sum, p) => sum + p.dx) / raw.length,
    raw.fold<double>(0, (sum, p) => sum + p.dy) / raw.length,
  );

  final sorted = List<Offset>.of(raw)
    ..sort((a, b) {
      final angleA = math.atan2(a.dy - center.dy, a.dx - center.dx);
      final angleB = math.atan2(b.dy - center.dy, b.dx - center.dx);
      return angleA.compareTo(angleB);
    });

  var area = 0.0;
  for (var i = 0; i < sorted.length; i++) {
    final a = sorted[i];
    final b = sorted[(i + 1) % sorted.length];
    area += a.dx * b.dy - b.dx * a.dy;
  }
  if (area < 0) {
    final reversed = sorted.reversed.toList();
    sorted
      ..clear()
      ..addAll(reversed);
  }

  var start = 0;
  var best = double.infinity;
  for (var i = 0; i < sorted.length; i++) {
    final sum = sorted[i].dx + sorted[i].dy;
    if (sum < best) {
      best = sum;
      start = i;
    }
  }

  return <Offset>[...sorted.sublist(start), ...sorted.sublist(0, start)];
}

double _quadArea(List<Offset> points) {
  var area = 0.0;
  for (var i = 0; i < points.length; i++) {
    final a = points[i];
    final b = points[(i + 1) % points.length];
    area += a.dx * b.dy - b.dx * a.dy;
  }
  return area.abs() / 2;
}

Uint8List _backgroundDistance(Uint8List gray, int w, int h) {
  final histogram = List<int>.filled(256, 0);
  for (var x = 0; x < w; x++) {
    histogram[gray[x]]++;
    histogram[gray[(h - 1) * w + x]]++;
  }
  for (var y = 0; y < h; y++) {
    histogram[gray[y * w]]++;
    histogram[gray[y * w + w - 1]]++;
  }

  final borderCount = 2 * w + 2 * h - 4;
  var accumulated = 0;
  var median = 128;
  for (var i = 0; i < 256; i++) {
    accumulated += histogram[i];
    if (accumulated * 2 >= borderCount) {
      median = i;
      break;
    }
  }

  final distance = Uint8List(w * h);
  for (var i = 0; i < distance.length; i++) {
    distance[i] = (gray[i] - median).abs().clamp(0, 255);
  }
  return distance;
}

int _otsuThreshold(Uint8List gray) {
  final histogram = List<int>.filled(256, 0);
  for (final value in gray) {
    histogram[value]++;
  }

  final total = gray.length;
  var sum = 0;
  for (var i = 0; i < 256; i++) {
    sum += i * histogram[i];
  }

  var sumBackground = 0;
  var weightBackground = 0;
  var bestVariance = -1.0;
  var threshold = 128;

  for (var t = 0; t < 256; t++) {
    weightBackground += histogram[t];
    if (weightBackground == 0) continue;

    final weightForeground = total - weightBackground;
    if (weightForeground == 0) break;

    sumBackground += t * histogram[t];

    final meanBackground = sumBackground / weightBackground;
    final meanForeground = (sum - sumBackground) / weightForeground;
    final variance =
        weightBackground *
        weightForeground *
        (meanBackground - meanForeground) *
        (meanBackground - meanForeground);

    if (variance > bestVariance) {
      bestVariance = variance;
      threshold = t;
    }
  }

  return threshold;
}

/* -------------------------------------------------------------------------
 * Corrección de perspectiva (homografía)
 * ---------------------------------------------------------------------- */

/// Aplica una transformación de perspectiva y devuelve un JPG enderezado.
/* -------------------------------------------------------------------------
 * Filtros de mejora del documento
 * ---------------------------------------------------------------------- */

/// Aplica un filtro a una imagen ya enderezada.
img.Image applyDocumentFilter(img.Image source, DocumentFilter filter) {
  switch (filter) {
    case DocumentFilter.original:
      return source;
    case DocumentFilter.enhance:
      img.normalize(source, min: 0, max: 255);
      return img.adjustColor(
        source,
        contrast: 1.12,
        saturation: 1.06,
        brightness: 1.02,
      );
    case DocumentFilter.shadowless:
      return _removeDocumentShadows(source);
    case DocumentFilter.grayscale:
      final gray = img.grayscale(source);
      img.normalize(gray, min: 0, max: 255);
      return img.adjustColor(gray, contrast: 1.16);
    case DocumentFilter.blackWhite:
      return _adaptiveDocumentThreshold(source);
  }
}

/// Punto de entrada para isolates: recibe y devuelve bytes JPG.
Uint8List filterDocumentImage(Map<String, dynamic> args) {
  final bytes = args['bytes'] as Uint8List;
  final filter = DocumentFilter.fromName(args['filter'] as String?);
  final quality = ((args['quality'] as num?)?.toInt() ?? 86).clamp(40, 95);

  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('No se pudo leer la imagen.');
  }

  final filtered = applyDocumentFilter(img.bakeOrientation(decoded), filter);
  return Uint8List.fromList(img.encodeJpg(filtered, quality: quality));
}

/// Elimina sombras suaves estimando la iluminación de fondo por bloques y
/// dividiendo cada píxel entre ese fondo. Mantiene el color del documento.
img.Image _removeDocumentShadows(img.Image source) {
  final w = source.width;
  final h = source.height;
  if (w < 4 || h < 4) return source;

  final block = math.max(12, (math.max(w, h) / 18).round());
  final gridW = math.max(1, (w / block).ceil());
  final gridH = math.max(1, (h / block).ceil());
  final smallBackground = img.Image(
    width: gridW,
    height: gridH,
    numChannels: 3,
  );

  for (var gy = 0; gy < gridH; gy++) {
    for (var gx = 0; gx < gridW; gx++) {
      final x0 = gx * block;
      final y0 = gy * block;
      final x1 = math.min(w, x0 + block);
      final y1 = math.min(h, y0 + block);

      var maxValue = 0;
      var sum = 0;
      var count = 0;
      for (var y = y0; y < y1; y += 2) {
        for (var x = x0; x < x1; x += 2) {
          final value = source.getPixel(x, y).luminance.round();
          if (value > maxValue) maxValue = value;
          if (value < 244) {
            sum += value;
            count++;
          }
        }
      }

      final mean = count > 0 ? sum / count : maxValue.toDouble();
      final background = (maxValue * 0.65 + mean * 0.35).round().clamp(20, 255);

      smallBackground.setPixelRgb(gx, gy, background, background, background);
    }
  }

  final background = img.copyResize(
    smallBackground,
    width: w,
    height: h,
    interpolation: img.Interpolation.linear,
  );

  final output = img.Image(width: w, height: h, numChannels: 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final pixel = source.getPixel(x, y);
      final level = math.max(20.0, background.getPixel(x, y).r.toDouble());
      final gain = 245 / level;
      output.setPixelRgb(
        x,
        y,
        (pixel.r * gain).round().clamp(0, 255),
        (pixel.g * gain).round().clamp(0, 255),
        (pixel.b * gain).round().clamp(0, 255),
      );
    }
  }

  return img.adjustColor(output, contrast: 1.06);
}

/// Umbral adaptativo (Bradley) para dejar el texto negro sobre blanco limpio,
/// aunque la hoja tenga sombras o iluminación desigual.
img.Image _adaptiveDocumentThreshold(img.Image source) {
  final w = source.width;
  final h = source.height;

  final gray = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      gray[y * w + x] = source.getPixel(x, y).luminance.round().clamp(0, 255);
    }
  }

  final stride = w + 1;
  final integral = Int32List(stride * (h + 1));
  for (var y = 1; y <= h; y++) {
    var rowSum = 0;
    for (var x = 1; x <= w; x++) {
      rowSum += gray[(y - 1) * w + (x - 1)];
      integral[y * stride + x] = integral[(y - 1) * stride + x] + rowSum;
    }
  }

  final radius = math.max(10, (math.min(w, h) / 18).round());
  final output = img.Image(width: w, height: h, numChannels: 3);

  for (var y = 0; y < h; y++) {
    final y0 = math.max(0, y - radius);
    final y1 = math.min(h - 1, y + radius);
    for (var x = 0; x < w; x++) {
      final x0 = math.max(0, x - radius);
      final x1 = math.min(w - 1, x + radius);
      final count = (x1 - x0 + 1) * (y1 - y0 + 1);
      final sum =
          integral[(y1 + 1) * stride + (x1 + 1)] -
          integral[y0 * stride + (x1 + 1)] -
          integral[(y1 + 1) * stride + x0] +
          integral[y0 * stride + x0];
      final mean = sum / count;
      final value = gray[y * w + x] < mean * 0.87 ? 0 : 255;
      output.setPixelRgb(x, y, value, value, value);
    }
  }

  return output;
}

/// Aplica una transformación de perspectiva y devuelve un JPG enderezado.
/// El argumento opcional `filter` aplica uno de los filtros del escáner.
Uint8List warpDocument(Map<String, dynamic> args) {
  final bytes = args['bytes'] as Uint8List;
  final rawCorners = (args['corners'] as List).cast<num>();

  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('No se pudo leer la imagen.');
  }

  final source = img.bakeOrientation(decoded);
  final width = source.width.toDouble();
  final height = source.height.toDouble();

  img.Point pointAt(int index) {
    final x = (rawCorners[index * 2].toDouble() * width).clamp(0.0, width - 1);
    final y = (rawCorners[index * 2 + 1].toDouble() * height).clamp(
      0.0,
      height - 1,
    );
    return img.Point(x, y);
  }

  final topLeft = pointAt(0);
  final topRight = pointAt(1);
  final bottomRight = pointAt(2);
  final bottomLeft = pointAt(3);

  double distance(img.Point a, img.Point b) {
    final dx = (a.x - b.x).toDouble();
    final dy = (a.y - b.y).toDouble();
    return math.sqrt(dx * dx + dy * dy);
  }

  var outWidth = math.max(
    distance(topLeft, topRight),
    distance(bottomLeft, bottomRight),
  );
  var outHeight = math.max(
    distance(topLeft, bottomLeft),
    distance(topRight, bottomRight),
  );

  const maxSide = 2000.0;
  final scale = math.min(
    1.0,
    math.min(maxSide / outWidth, maxSide / outHeight),
  );
  final targetWidth = (outWidth * scale).round().clamp(200, 2600);
  final targetHeight = (outHeight * scale).round().clamp(200, 2600);

  final target = img.Image(width: targetWidth, height: targetHeight);
  final warped = img.copyRectify(
    source,
    topLeft: topLeft,
    topRight: topRight,
    bottomLeft: bottomLeft,
    bottomRight: bottomRight,
    toImage: target,
    interpolation: img.Interpolation.linear,
  );

  final filter = DocumentFilter.fromName(args['filter'] as String?);
  final output = applyDocumentFilter(warped, filter);

  return Uint8List.fromList(img.encodeJpg(output, quality: 88));
}










