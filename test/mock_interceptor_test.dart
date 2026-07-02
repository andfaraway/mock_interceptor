import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mock_interceptor/mock_interceptor.dart';

void main() {
  test('returns mocked data before the request reaches the adapter', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/users', data: {'name': 'mock'}),
          ],
          enabled: true,
        ),
      );

    final response = await dio.get('/users');

    expect(response.data, {'name': 'mock'});
    expect(response.statusCode, 200);
    expect(adapter.fetchCount, 0);
  });

  test('matches query string before path-only fallback', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/users', data: {'id': 0}),
            const DioMock.get('/users?id=1', data: {'id': 1}),
          ],
          enabled: true,
        ),
      );

    final response = await dio.get('/users', queryParameters: {'id': 1});

    expect(response.data, {'id': 1});
  });

  test('matches query string regardless of parameter order', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/users?b=2&a=1', data: {'id': 1}),
          ],
          enabled: true,
        ),
      );

    final response = await dio.get(
      '/users',
      queryParameters: {
        'a': 1,
        'b': 2,
      },
    );

    expect(response.data, {'id': 1});
  });

  test('supports full mock response metadata', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.post(
              '/users',
              data: {'error': 'invalid'},
              statusCode: 422,
              statusMessage: 'Unprocessable Content',
              headers: {
                'x-mock': ['true'],
              },
            ),
          ],
          enabled: true,
        ),
      );

    final response = await dio.post('/users');

    expect(response.data, {'error': 'invalid'});
    expect(response.statusCode, 422);
    expect(response.statusMessage, 'Unprocessable Content');
    expect(response.headers.value('x-mock'), 'true');
  });

  test('rejects with configured Dio exception type', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://example.com',
        receiveTimeout: const Duration(milliseconds: 20),
      ),
    )
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get(
              '/slow',
              delay: Duration(milliseconds: 25),
              exceptionType: DioExceptionType.receiveTimeout,
            ),
          ],
          enabled: true,
        ),
      );

    await expectLater(
      dio.get('/slow'),
      throwsA(
        isA<DioException>()
            .having(
                (error) => error.type, 'type', DioExceptionType.receiveTimeout)
            .having(
              (error) => error.requestOptions.path,
              'request path',
              '/slow',
            ),
      ),
    );
    expect(adapter.fetchCount, 0);
  });

  test('rejects delayed mock when request is cancelled', () async {
    final adapter = _CountingAdapter();
    final cancelToken = CancelToken();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get(
              '/slow',
              data: {'name': 'mock'},
              delay: Duration(seconds: 30),
            ),
          ],
          enabled: true,
        ),
      );

    final request = dio.get('/slow', cancelToken: cancelToken);
    cancelToken.cancel('cancelled by test');

    await expectLater(
      request,
      throwsA(
        isA<DioException>()
            .having((error) => error.type, 'type', DioExceptionType.cancel)
            .having((error) => error.error, 'reason', 'cancelled by test'),
      ),
    );
    expect(adapter.fetchCount, 0);
  });

  test('supports null mock data', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/empty'),
          ],
          enabled: true,
        ),
      );

    final response = await dio.get('/empty');

    expect(response.data, isNull);
    expect(adapter.fetchCount, 0);
  });

  test('lets unmocked requests continue to the adapter', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/mocked', data: {'mocked': true}),
          ],
          enabled: true,
        ),
      );

    final response = await dio.get('/real');

    expect(response.data, 'real');
    expect(adapter.fetchCount, 1);
  });

  test('lets requests continue when disabled', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        DioMockInterceptor(
          [
            const DioMock.get('/users', data: {'name': 'mock'}),
          ],
          enabled: false,
        ),
      );

    final response = await dio.get('/users');

    expect(response.data, 'real');
    expect(adapter.fetchCount, 1);
  });
}

class _CountingAdapter implements HttpClientAdapter {
  int fetchCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    fetchCount++;

    return ResponseBody.fromString(
      'real',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
