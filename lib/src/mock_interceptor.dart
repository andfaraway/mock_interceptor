import 'package:dio/dio.dart';

import 'dio_mock.dart';
import 'dio_mock_cache_store.dart';

class MockInterceptor extends Interceptor {
  MockInterceptor(
    List<DioMock> mocks, {
    this.enabled = false,
    this.cacheStore,
    bool? recordResponses,
    this.replayCachedResponses = false,
    List<DioMock> cacheableRequests = const [],
    this.defaultMockDelay = defaultMockDelayDuration,
  })  : recordResponses = recordResponses ?? cacheStore != null,
        _cacheableRequests = List.unmodifiable(cacheableRequests),
        _mocks = List.unmodifiable(mocks);

  static const defaultMockDelayDuration = Duration(milliseconds: 500);

  final List<DioMock> _mocks;
  final bool enabled;
  final DioMockCacheStore? cacheStore;
  final bool recordResponses;
  final bool replayCachedResponses;
  final Duration defaultMockDelay;
  final List<DioMock> _cacheableRequests;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (enabled && _mocks.isNotEmpty) {
      final mock = _findMock(options);
      if (mock != null) {
        final response = Response<Object?>(
          data: mock.data,
          requestOptions: options,
          statusCode: mock.statusCode,
          statusMessage: mock.statusMessage,
          headers: mock.headers == null ? null : Headers.fromMap(mock.headers!),
        );

        Future<void> completeMock(Duration mockDelay) async {
          final cancelError = options.cancelToken?.cancelError;
          if (cancelError != null) {
            handler.reject(cancelError);
            return;
          }

          final exceptionType = mock.exceptionType;
          if (exceptionType != null) {
            handler.reject(
              _createException(
                exceptionType,
                mock,
                options,
                response,
                mockDelay,
              ),
            );
            return;
          }

          await _writeCache(options, response);
          handler.resolve(response);
        }

        final effectiveDelay = mock.delay ?? defaultMockDelay;
        if (effectiveDelay > Duration.zero) {
          final cancelToken = options.cancelToken;
          if (cancelToken == null) {
            Future<void>.delayed(effectiveDelay).then(
              (_) => completeMock(effectiveDelay),
            );
          } else {
            Future.any([
              Future<void>.delayed(effectiveDelay),
              cancelToken.whenCancel,
            ]).then((_) => completeMock(effectiveDelay));
          }
          return;
        }

        await completeMock(effectiveDelay);
        return;
      }
    }

    if (replayCachedResponses) {
      final cachedResponse = _readCache(options);
      if (cachedResponse != null) {
        handler.resolve(cachedResponse);
        return;
      }
    }

    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await _writeCache(response.requestOptions, response);
    handler.next(response);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    if (response != null) {
      await _writeCache(response.requestOptions, response);
    }
    handler.next(err);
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

  Response<Object?>? _readCache(RequestOptions options) {
    final store = cacheStore;
    if (store == null || !_isCacheable(options)) {
      return null;
    }

    try {
      return store.read(options)?.toResponse(options);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(
    RequestOptions options,
    Response response,
  ) async {
    final store = cacheStore;
    if (!recordResponses || store == null || !_isCacheable(options)) {
      return;
    }

    try {
      await store.write(
        options,
        Response<Object?>(
          data: response.data,
          requestOptions: response.requestOptions,
          statusCode: response.statusCode,
          statusMessage: response.statusMessage,
          headers: response.headers,
        ),
      );
    } catch (_) {
      return;
    }
  }

  bool _isCacheable(RequestOptions options) {
    return _cacheableRequests.isEmpty ||
        _cacheableRequests.any((request) => request.matches(options));
  }

  DioException _createException(
    DioExceptionType type,
    DioMock mock,
    RequestOptions options,
    Response<Object?> response,
    Duration mockDelay,
  ) {
    switch (type) {
      case DioExceptionType.connectionTimeout:
        return DioException.connectionTimeout(
          timeout: options.connectTimeout ?? mockDelay,
          requestOptions: options,
        );
      case DioExceptionType.sendTimeout:
        return DioException.sendTimeout(
          timeout: options.sendTimeout ?? mockDelay,
          requestOptions: options,
        );
      case DioExceptionType.receiveTimeout:
        return DioException.receiveTimeout(
          timeout: options.receiveTimeout ?? mockDelay,
          requestOptions: options,
        );
      case DioExceptionType.transformTimeout:
        return DioException.transformTimeout(
          timeout: options.transformTimeout ?? mockDelay,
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
