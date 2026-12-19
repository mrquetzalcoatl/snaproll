import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';

class ApiException implements Exception {
  const ApiException(this.message, [this.status, this.isNetwork = false]);

  final String message;
  final int? status;

  /// `true` cuando el fallo fue de red (sin conexión o tiempo de espera).
  final bool isNetwork;

  @override
  String toString() => message;
}

/// Archivo que se adjunta a una petición multipart.
class UploadFile {
  const UploadFile({
    required this.field,
    required this.path,
    required this.fileName,
  });

  final String field;
  final String path;
  final String fileName;
}

/// Cliente HTTP de la API JSON de SnapRoll.
class ApiClient {
  ApiClient({required this.baseUrl});

  String baseUrl;
  String? token;

  /// Se dispara cuando el servidor responde 401 en una petición autenticada.
  void Function()? onUnauthorized;

  final http.Client _client = http.Client();

  static final RegExp _slashes = RegExp(r'/+$');

  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) value = AppConfig.defaultBaseUrl;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'https://$value';
    }
    value = value.replaceFirst(_slashes, '');
    if (value.endsWith('/api/index.php')) {
      value = value.substring(0, value.length - '/api/index.php'.length);
    } else if (value.endsWith('/api')) {
      value = value.substring(0, value.length - '/api'.length);
    }
    return value.replaceFirst(_slashes, '');
  }

  Uri _endpoint(String action, [Map<String, String>? query]) {
    final params = <String, String>{'action': action};
    if (query != null) params.addAll(query);
    return Uri.parse('$baseUrl${AppConfig.apiPath}')
        .replace(queryParameters: params);
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  String absoluteUrl(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final clean = path.replaceFirst(RegExp(r'^/+'), '');
    return '$baseUrl/$clean';
  }

  /// URL de un archivo subido (avatares, evidencias, logos).
  /// Tolera rutas antiguas que no incluían la carpeta `uploads/`.
  String mediaUrl(String path) {
    final value = path.trim().replaceAll('\\', '/');
    if (value.isEmpty) return '';
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }

    var clean = value.replaceFirst(RegExp(r'^/+'), '');
    if (clean.startsWith('api/')) clean = clean.substring(4);
    if (!clean.startsWith('uploads/') && !clean.startsWith('assets/')) {
      clean = 'uploads/$clean';
    }
    return '$baseUrl/$clean';
  }

  Future<dynamic> get(String action, {Map<String, String>? query}) {
    return _send(
      () => _client.get(_endpoint(action, query), headers: _headers),
    );
  }

  Future<dynamic> postJson(
    String action,
    Map<String, dynamic> body, {
    bool isLogin = false,
  }) {
    return _send(
      () => _client.post(
        _endpoint(action),
        headers: {
          ..._headers,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(body),
      ),
      isLogin: isLogin,
    );
  }

  Future<dynamic> postMultipart(
    String action,
    Map<String, String> fields, {
    String? filePath,
    String? fileName,
    List<UploadFile> files = const [],
    Duration timeout = const Duration(seconds: 90),
  }) async {
    try {
      final request = http.MultipartRequest('POST', _endpoint(action));
      request.headers.addAll(_headers);
      request.fields.addAll(fields);
      if (filePath != null && filePath.isNotEmpty) {
        request.files.add(
          await http.MultipartFile.fromPath(
            'file',
            filePath,
            filename: fileName,
          ),
        );
      }
      for (final file in files) {
        request.files.add(
          await http.MultipartFile.fromPath(
            file.field,
            file.path,
            filename: file.fileName,
          ),
        );
      }

      final streamed = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed);
      return _decode(response);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'El servidor tardó demasiado en responder. Revisa tu conexión e inténtalo de nuevo.',
        null,
        true,
      );
    } catch (_) {
      throw const ApiException(
        'No se pudo conectar con el servidor. Revisa tu internet y la dirección del servidor.',
        null,
        true,
      );
    }
  }

  Future<dynamic> _send(
    Future<http.Response> Function() request, {
    bool isLogin = false,
  }) async {
    try {
      final response = await request().timeout(const Duration(seconds: 35));
      return _decode(response, isLogin: isLogin);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'El servidor tardó demasiado en responder. Revisa tu conexión e inténtalo de nuevo.',
        null,
        true,
      );
    } catch (_) {
      throw const ApiException(
        'No se pudo conectar con el servidor. Revisa tu internet y la dirección del servidor.',
        null,
        true,
      );
    }
  }

  dynamic _decode(http.Response response, {bool isLogin = false}) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {
      body = null;
    }

    if (response.statusCode == 401 && !isLogin) {
      onUnauthorized?.call();
    }

    if (body == null) {
      throw ApiException(
        'El servidor respondió algo inesperado (${response.statusCode}).',
        response.statusCode,
      );
    }

    if (body['ok'] == true) return body['data'];

    final message = (body['error'] ?? 'No se pudo completar la operación.')
        .toString();
    throw ApiException(message, response.statusCode);
  }

  void close() => _client.close();
}
