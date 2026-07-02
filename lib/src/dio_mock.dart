import 'package:dio/dio.dart';

class DioMock {
  const DioMock({
    required this.method,
    required this.path,
    this.data,
    this.statusCode = 200,
    this.statusMessage,
    this.headers,
    this.delay,
    this.exceptionType,
  });

  const DioMock.get(
    String path, {
    Object? data,
    int statusCode = 200,
    String? statusMessage,
    Map<String, List<String>>? headers,
    Duration? delay,
    DioExceptionType? exceptionType,
  }) : this(
          method: 'GET',
          path: path,
          data: data,
          statusCode: statusCode,
          statusMessage: statusMessage,
          headers: headers,
          delay: delay,
          exceptionType: exceptionType,
        );

  const DioMock.post(
    String path, {
    Object? data,
    int statusCode = 200,
    String? statusMessage,
    Map<String, List<String>>? headers,
    Duration? delay,
    DioExceptionType? exceptionType,
  }) : this(
          method: 'POST',
          path: path,
          data: data,
          statusCode: statusCode,
          statusMessage: statusMessage,
          headers: headers,
          delay: delay,
          exceptionType: exceptionType,
        );

  final String method;
  final String path;
  final Object? data;
  final int statusCode;
  final String? statusMessage;
  final Map<String, List<String>>? headers;
  final Duration? delay;
  final DioExceptionType? exceptionType;

  bool get hasQuery => Uri.parse(path).hasQuery;

  bool matches(RequestOptions options) {
    if (method.toUpperCase() != options.method.toUpperCase()) {
      return false;
    }

    final mockUri = Uri.parse(path);
    if (mockUri.path != options.uri.path) {
      return false;
    }

    return !mockUri.hasQuery ||
        _queryParametersEqual(
          mockUri.queryParametersAll,
          options.uri.queryParametersAll,
        );
  }

  bool _queryParametersEqual(
    Map<String, List<String>> first,
    Map<String, List<String>> second,
  ) {
    if (first.length != second.length) {
      return false;
    }

    for (final entry in first.entries) {
      final values = second[entry.key];
      if (values == null || !_valuesEqual(entry.value, values)) {
        return false;
      }
    }

    return true;
  }

  bool _valuesEqual(List<String> first, List<String> second) {
    if (first.length != second.length) {
      return false;
    }

    final sortedFirst = [...first]..sort();
    final sortedSecond = [...second]..sort();
    for (var index = 0; index < sortedFirst.length; index++) {
      if (sortedFirst[index] != sortedSecond[index]) {
        return false;
      }
    }

    return true;
  }
}
