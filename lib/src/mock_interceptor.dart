import 'package:dio/dio.dart';

import 'dio_mock.dart';

class DioMockInterceptor extends Interceptor {
  DioMockInterceptor(
    List<DioMock> mocks, {
    this.enabled = false,
  }) : _mocks = List.unmodifiable(mocks);

  final List<DioMock> _mocks;
  final bool enabled;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) {
    if (!enabled || _mocks.isEmpty) {
      handler.next(options);
      return;
    }

    final mock = _findMock(options);
    if (mock == null) {
      handler.next(options);
      return;
    }

    final response = Response<Object?>(
      data: mock.data,
      requestOptions: options,
      statusCode: mock.statusCode,
      statusMessage: mock.statusMessage,
      headers: mock.headers == null ? null : Headers.fromMap(mock.headers!),
    );

    void completeMock() {
      final cancelError = options.cancelToken?.cancelError;
      if (cancelError != null) {
        handler.reject(cancelError);
        return;
      }

      final exceptionType = mock.exceptionType;
      if (exceptionType != null) {
        handler
            .reject(_createException(exceptionType, mock, options, response));
        return;
      }

      handler.resolve(response);
    }

    if (mock.delay != null) {
      final cancelToken = options.cancelToken;
      if (cancelToken == null) {
        Future<void>.delayed(mock.delay!, completeMock);
      } else {
        Future.any([
          Future<void>.delayed(mock.delay!),
          cancelToken.whenCancel,
        ]).then((_) => completeMock());
      }
      return;
    }

    completeMock();
  }

  DioMock? _findMock(RequestOptions options) {
    if (options.uri.hasQuery) {
      for (final mock in _mocks) {
        if (mock.hasQuery && mock.matches(options)) {
          return mock;
        }
      }
    }

    for (final mock in _mocks) {
      if (mock.matches(options)) {
        return mock;
      }
    }

    return null;
  }

  DioException _createException(
    DioExceptionType type,
    DioMock mock,
    RequestOptions options,
    Response<Object?> response,
  ) {
    switch (type) {
      case DioExceptionType.connectionTimeout:
        return DioException.connectionTimeout(
          timeout: options.connectTimeout ?? mock.delay ?? Duration.zero,
          requestOptions: options,
        );
      case DioExceptionType.sendTimeout:
        return DioException.sendTimeout(
          timeout: options.sendTimeout ?? mock.delay ?? Duration.zero,
          requestOptions: options,
        );
      case DioExceptionType.receiveTimeout:
        return DioException.receiveTimeout(
          timeout: options.receiveTimeout ?? mock.delay ?? Duration.zero,
          requestOptions: options,
        );
      case DioExceptionType.transformTimeout:
        return DioException.transformTimeout(
          timeout: options.transformTimeout ?? mock.delay ?? Duration.zero,
          requestOptions: options,
        );
      case DioExceptionType.badCertificate:
        return DioException.badCertificate(requestOptions: options);
      case DioExceptionType.badResponse:
        return DioException.badResponse(
          statusCode: mock.statusCode,
          requestOptions: options,
          response: response,
        );
      case DioExceptionType.cancel:
        return DioException.requestCancelled(
          requestOptions: options,
          reason: 'Mock request cancelled',
        );
      case DioExceptionType.connectionError:
        return DioException.connectionError(
          requestOptions: options,
          reason: 'Mock connection error',
        );
      case DioExceptionType.unknown:
        return DioException(
          requestOptions: options,
          response: response,
          type: DioExceptionType.unknown,
          message: 'Mock exception',
        );
    }
  }
}
