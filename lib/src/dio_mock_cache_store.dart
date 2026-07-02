import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';

import 'dio_mock.dart';

class DioMockCacheStore {
  DioMockCacheStore(this._box);

  static const defaultBoxName = 'dio_mock_cache';

  final Box<Map> _box;

  static Future<DioMockCacheStore> open({
    String boxName = defaultBoxName,
    String? path,
  }) async {
    final box = await Hive.openBox<Map>(
      boxName,
      path: path,
    );
    return DioMockCacheStore(box);
  }

  static String cacheKeyForRequest(RequestOptions options) {
    return cacheKeyForUri(
      method: options.method,
      uri: options.uri,
      data: options.data,
    );
  }

  static String cacheKeyForUri({
    required String method,
    required Uri uri,
    Object? data,
  }) {
    final bodyHash = _bodyHash(data);
    final bodyPart = bodyHash == null ? '' : ' #body=$bodyHash';
    return '${method.toUpperCase()} ${_normalizedPathAndQuery(uri)}$bodyPart';
  }

  static String cacheKeyForPath({
    required String method,
    required String path,
    Map<String, Object?>? queryParameters,
    Object? data,
  }) {
    return cacheKeyForUri(
      method: method,
      uri: _uriFromPath(path, queryParameters),
      data: data,
    );
  }

  Future<void> write(
    RequestOptions requestOptions,
    Response<Object?> response,
  ) async {
    final entry = DioMockCacheEntry.fromDio(
      requestOptions: requestOptions,
      response: response,
    );
    await _box.put(entry.key, entry.toMap());
  }

  DioMockCacheEntry? read(RequestOptions options) {
    return readByKey(cacheKeyForRequest(options));
  }

  DioMockCacheEntry? readByKey(String key) {
    final value = _box.get(key);
    if (value == null) {
      return null;
    }

    return DioMockCacheEntry.fromMap(Map<String, Object?>.from(value));
  }

  Object? readResponse({
    required String method,
    required String path,
    Map<String, Object?>? queryParameters,
    Object? data,
  }) {
    return readMock(
      method: method,
      path: path,
      queryParameters: queryParameters,
      data: data,
    )?.data;
  }

  DioMock? readMock({
    required String method,
    required String path,
    Map<String, Object?>? queryParameters,
    Object? data,
  }) {
    return readByKey(
      cacheKeyForPath(
        method: method,
        path: path,
        queryParameters: queryParameters,
        data: data,
      ),
    )?.toMock();
  }

  Future<void> updateResponse({
    required String method,
    required String path,
    Map<String, Object?>? queryParameters,
    Object? requestData,
    Object? data,
    bool clearData = false,
    int? statusCode,
    String? statusMessage,
    bool clearStatusMessage = false,
    Map<String, List<String>>? headers,
    bool clearHeaders = false,
  }) async {
    final uri = _uriFromPath(path, queryParameters);
    final key = cacheKeyForUri(method: method, uri: uri, data: requestData);
    final current = readByKey(key);
    final now = DateTime.now();

    var mock = current?.toMock() ??
        DioMock(
          method: method,
          path: uri.toString(),
        );
    if (data != null || clearData) {
      mock = mock.copyWith(
        data: data,
        clearData: clearData,
      );
    }
    if (statusCode != null) {
      mock = mock.copyWith(statusCode: statusCode);
    }
    if (statusMessage != null || clearStatusMessage) {
      mock = mock.copyWith(
        statusMessage: statusMessage,
        clearStatusMessage: clearStatusMessage,
      );
    }
    if (headers != null || clearHeaders) {
      mock = mock.copyWith(
        headers: headers,
        clearHeaders: clearHeaders,
      );
    }

    final entry = DioMockCacheEntry.fromMock(
      mock: mock,
      requestData: requestData,
      current: current,
      updatedAt: now,
    );
    await _box.put(key, entry.toMap());
  }

  Future<void> delete({
    required String method,
    required String path,
    Map<String, Object?>? queryParameters,
    Object? data,
  }) {
    return _box.delete(
      cacheKeyForPath(
        method: method,
        path: path,
        queryParameters: queryParameters,
        data: data,
      ),
    );
  }

  List<DioMockCacheEntry> exportMocks() {
    return _box.values
        .map((value) => DioMockCacheEntry.fromMap(
              Map<String, Object?>.from(value),
            ))
        .toList(growable: false);
  }

  List<Map<String, Object?>> exportMockMaps() {
    return exportMocks().map((entry) => entry.toMap()).toList(growable: false);
  }

  Future<int> clear() {
    return _box.clear();
  }

  Future<void> close() {
    return _box.close();
  }
}

class DioMockCacheEntry {
  const DioMockCacheEntry({
    required this.key,
    required this.request,
    required this.response,
    required this.createdAt,
    required this.updatedAt,
  });

  final String key;
  final Map<String, Object?> request;
  final Map<String, Object?> response;
  final DateTime createdAt;
  final DateTime updatedAt;

  Object? get responseData => response['data'];

  int get statusCode => response['statusCode'] as int? ?? 200;

  String? get statusMessage => response['statusMessage'] as String?;

  Map<String, List<String>> get responseHeaders {
    final rawHeaders = response['headers'];
    if (rawHeaders is! Map) {
      return const {};
    }

    return rawHeaders.map((key, value) {
      final values = value is Iterable
          ? value.map((item) => item.toString()).toList(growable: false)
          : <String>[value.toString()];
      return MapEntry(key.toString(), values);
    });
  }

  DioMock toMock() {
    final uri = Uri.parse(request['uri'] as String);
    return DioMock(
      method: request['method'] as String,
      path: _normalizedPathAndQuery(uri),
      data: responseData,
      statusCode: statusCode,
      statusMessage: statusMessage,
      headers: responseHeaders.isEmpty ? null : responseHeaders,
    );
  }

  Response<Object?> toResponse(RequestOptions options) {
    return Response<Object?>(
      data: responseData,
      requestOptions: options,
      statusCode: statusCode,
      statusMessage: statusMessage,
      headers:
          responseHeaders.isEmpty ? null : Headers.fromMap(responseHeaders),
    );
  }

  Map<String, Object?> toMap() {
    return {
      'key': key,
      'request': request,
      'response': response,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory DioMockCacheEntry.fromMap(Map<String, Object?> map) {
    return DioMockCacheEntry(
      key: map['key'] as String,
      request: Map<String, Object?>.from(map['request'] as Map),
      response: Map<String, Object?>.from(map['response'] as Map),
      createdAt: _dateTimeFromMap(map['createdAt']),
      updatedAt: _dateTimeFromMap(map['updatedAt']),
    );
  }

  factory DioMockCacheEntry.fromDio({
    required RequestOptions requestOptions,
    required Response<Object?> response,
  }) {
    final now = DateTime.now();
    return DioMockCacheEntry(
      key: DioMockCacheStore.cacheKeyForRequest(requestOptions),
      request: _requestMap(
        method: requestOptions.method,
        uri: requestOptions.uri,
        headers: requestOptions.headers,
        data: requestOptions.data,
      ),
      response: _responseMap(
        data: response.data,
        statusCode: response.statusCode ?? 200,
        statusMessage: response.statusMessage,
        headers: _headersToMap(response.headers),
      ),
      createdAt: now,
      updatedAt: now,
    );
  }

  factory DioMockCacheEntry.fromMock({
    required DioMock mock,
    required Object? requestData,
    DioMockCacheEntry? current,
    DateTime? updatedAt,
  }) {
    final now = updatedAt ?? DateTime.now();
    final uri = Uri.parse(mock.path);
    return DioMockCacheEntry(
      key: DioMockCacheStore.cacheKeyForUri(
        method: mock.method,
        uri: uri,
        data: requestData,
      ),
      request: current?.request ??
          _requestMap(
            method: mock.method,
            uri: uri,
            headers: const {},
            data: requestData,
          ),
      response: _responseMap(
        data: mock.data,
        statusCode: mock.statusCode,
        statusMessage: mock.statusMessage,
        headers: mock.headers ?? const {},
      ),
      createdAt: current?.createdAt ?? now,
      updatedAt: now,
    );
  }
}

Map<String, Object?> _requestMap({
  required String method,
  required Uri uri,
  required Map<String, Object?> headers,
  Object? data,
}) {
  return {
    'method': method.toUpperCase(),
    'uri': uri.toString(),
    'path': uri.path,
    'queryParameters': _queryParametersAll(uri),
    'headers': _toHiveValue(headers),
    'data': _toHiveValue(data),
    'dataHash': _bodyHash(data),
  };
}

Map<String, Object?> _responseMap({
  required Object? data,
  required int statusCode,
  required String? statusMessage,
  required Map<String, List<String>> headers,
}) {
  return {
    'data': _toHiveValue(data),
    'statusCode': statusCode,
    'statusMessage': statusMessage,
    'headers': _toHiveValue(headers),
  };
}

Map<String, List<String>> _headersToMap(Headers headers) {
  final result = <String, List<String>>{};
  headers.forEach((name, values) {
    result[name] = values;
  });
  return result;
}

Object? _toHiveValue(Object? value) {
  if (value == null ||
      value is String ||
      value is num ||
      value is bool ||
      value is Uint8List) {
    return value;
  }

  if (value is DateTime) {
    return value.toIso8601String();
  }

  if (value is Map) {
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), _toHiveValue(item)),
    );
  }

  if (value is Iterable) {
    return value.map(_toHiveValue).toList(growable: false);
  }

  return value.toString();
}

DateTime _dateTimeFromMap(Object? value) {
  if (value is DateTime) {
    return value;
  }

  if (value is String) {
    return DateTime.parse(value);
  }

  throw ArgumentError.value(value, 'value', 'Expected ISO date string');
}

String? _bodyHash(Object? value) {
  if (value == null) {
    return null;
  }

  final normalizedValue = _normalizeForHash(value);
  final bytes = utf8.encode(normalizedValue);
  return sha256.convert(bytes).toString();
}

String _normalizeForHash(Object? value) {
  if (value == null || value is String || value is num || value is bool) {
    return jsonEncode(value);
  }

  if (value is DateTime) {
    return jsonEncode(value.toIso8601String());
  }

  if (value is Uint8List) {
    return jsonEncode(base64Encode(value));
  }

  if (value is Map) {
    final entries = value.entries.toList()
      ..sort((first, second) {
        return first.key.toString().compareTo(second.key.toString());
      });
    return '{${entries.map((entry) {
      return '${jsonEncode(entry.key.toString())}:${_normalizeForHash(entry.value)}';
    }).join(',')}}';
  }

  if (value is Iterable) {
    return '[${value.map(_normalizeForHash).join(',')}]';
  }

  return jsonEncode(value.toString());
}

Uri _uriFromPath(String path, Map<String, Object?>? queryParameters) {
  final uri = Uri.parse(path);
  if (queryParameters == null || queryParameters.isEmpty) {
    return uri;
  }

  final mergedQueryParameters = <String, List<String>>{
    ...uri.queryParametersAll,
  };
  queryParameters.forEach((key, value) {
    if (value is Iterable) {
      mergedQueryParameters[key] =
          value.map((item) => item.toString()).toList(growable: false);
    } else if (value != null) {
      mergedQueryParameters[key] = [value.toString()];
    }
  });

  final query = _encodedQuery(mergedQueryParameters);
  return uri.replace(query: query.isEmpty ? null : query);
}

String _normalizedPathAndQuery(Uri uri) {
  final query = _queryParametersAll(uri);
  if (query.isEmpty) {
    return uri.path;
  }

  final parts = <String>[];
  for (final key in query.keys.toList()..sort()) {
    final values = [...query[key]!]..sort();
    for (final value in values) {
      parts.add(_encodedQueryPair(key, value));
    }
  }

  return '${uri.path}?${parts.join('&')}';
}

String _encodedQuery(Map<String, List<String>> queryParameters) {
  final parts = <String>[];
  queryParameters.forEach((key, values) {
    for (final value in values) {
      parts.add(_encodedQueryPair(key, value));
    }
  });
  return parts.join('&');
}

String _encodedQueryPair(String key, String value) {
  return '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(value)}';
}

Map<String, List<String>> _queryParametersAll(Uri uri) {
  return uri.queryParametersAll.map(
    (key, value) => MapEntry(key, value.toList(growable: false)),
  );
}
