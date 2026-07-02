import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mock_interceptor/mock_interceptor.dart';

void main() {
  test('copies DioMock fields and supports explicit nullable updates', () {
    const mock = DioMock.get(
      '/users',
      data: {'name': 'cached'},
      statusCode: 202,
      statusMessage: 'Accepted',
      headers: {
        'x-cache': ['cached'],
      },
      delay: Duration(milliseconds: 10),
      exceptionType: DioExceptionType.badResponse,
    );

    final copied = mock.copyWith(
      clearData: true,
      clearStatusMessage: true,
      clearHeaders: true,
      clearDelay: true,
      clearExceptionType: true,
    );

    expect(copied.method, 'GET');
    expect(copied.path, '/users');
    expect(copied.data, isNull);
    expect(copied.statusCode, 202);
    expect(copied.statusMessage, isNull);
    expect(copied.headers, isNull);
    expect(copied.delay, isNull);
    expect(copied.exceptionType, isNull);
  });

  test('returns mocked data before the request reaches the adapter', () async {
    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        MockInterceptor(
          [
            const DioMock.get('/users', data: {'name': 'mock'}),
          ],
          enabled: true,
          defaultMockDelay: Duration.zero,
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
        MockInterceptor(
          [
            const DioMock.get('/users', data: {'id': 0}),
            const DioMock.get('/users?id=1', data: {'id': 1}),
          ],
          enabled: true,
          defaultMockDelay: Duration.zero,
        ),
      );

    final response = await dio.get('/users', queryParameters: {'id': 1});

    expect(response.data, {'id': 1});
  });

  test('matches query string regardless of parameter order', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..interceptors.add(
        MockInterceptor(
          [
            const DioMock.get('/users?b=2&a=1', data: {'id': 1}),
          ],
          enabled: true,
          defaultMockDelay: Duration.zero,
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
        MockInterceptor(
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
          defaultMockDelay: Duration.zero,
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
        MockInterceptor(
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
        MockInterceptor(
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
        MockInterceptor(
          [
            const DioMock.get('/empty'),
          ],
          enabled: true,
          defaultMockDelay: Duration.zero,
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
        MockInterceptor(
          [
            const DioMock.get('/mocked', data: {'mocked': true}),
          ],
          enabled: true,
          defaultMockDelay: Duration.zero,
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
        MockInterceptor(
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

  test('uses a 500ms default mock response delay', () {
    final interceptor = MockInterceptor(const []);

    expect(
      interceptor.defaultMockDelay,
      const Duration(milliseconds: 500),
    );
  });

  test('allows overriding the default mock response delay', () {
    final interceptor = MockInterceptor(
      const [],
      defaultMockDelay: const Duration(milliseconds: 100),
    );

    expect(
      interceptor.defaultMockDelay,
      const Duration(milliseconds: 100),
    );
  });

  test('records successful responses and replays them from Hive cache',
      () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    final onlineAdapter = _CountingAdapter();
    final onlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = onlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
        ),
      );

    final onlineResponse = await onlineDio.get(
      '/cached',
      queryParameters: {
        'b': 2,
        'a': 1,
      },
    );

    expect(onlineResponse.data, 'real');
    expect(onlineAdapter.fetchCount, 1);
    expect(
      store.readResponse(
        method: 'GET',
        path: '/cached',
        queryParameters: {
          'a': 1,
          'b': 2,
        },
      ),
      'real',
    );
    final cachedMock = store.readMock(
      method: 'GET',
      path: '/cached',
      queryParameters: {
        'a': 1,
        'b': 2,
      },
    );
    expect(cachedMock?.method, 'GET');
    expect(cachedMock?.path, '/cached?a=1&b=2');
    expect(cachedMock?.data, 'real');

    final offlineAdapter = _CountingAdapter();
    final offlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = offlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          replayCachedResponses: true,
        ),
      );

    final cachedResponse = await offlineDio.get(
      '/cached',
      queryParameters: {
        'a': 1,
        'b': 2,
      },
    );

    expect(cachedResponse.data, 'real');
    expect(offlineAdapter.fetchCount, 0);
  });

  test('records and replays only matching cacheable requests', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    final onlineAdapter = _CountingAdapter();
    final onlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = onlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          cacheableRequests: const [
            DioMock.get('/goal'),
          ],
        ),
      );

    await onlineDio.get('/goal');
    await onlineDio.get('/users');

    expect(store.readResponse(method: 'GET', path: '/goal'), 'real');
    expect(store.readResponse(method: 'GET', path: '/users'), isNull);

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      data: 'cached users',
    );

    final offlineAdapter = _CountingAdapter();
    final offlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = offlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          cacheableRequests: const [
            DioMock.get('/goal'),
          ],
          replayCachedResponses: true,
        ),
      );

    final goalResponse = await offlineDio.get('/goal');
    final usersResponse = await offlineDio.get('/users');

    expect(goalResponse.data, 'real');
    expect(usersResponse.data, 'real');
    expect(offlineAdapter.fetchCount, 1);
  });

  test('uses request body hash to separate cached post responses', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    final onlineAdapter = _BodyEchoAdapter();
    final onlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = onlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
        ),
      );

    await onlineDio.post('/login', data: {'user': 'alice'});
    await onlineDio.post('/login', data: {'user': 'bob'});

    expect(
      store.readResponse(
        method: 'POST',
        path: '/login',
        data: {'user': 'alice'},
      ),
      'real:alice',
    );
    expect(
      store.readResponse(
        method: 'POST',
        path: '/login',
        data: {'user': 'bob'},
      ),
      'real:bob',
    );

    final offlineAdapter = _CountingAdapter();
    final offlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = offlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          replayCachedResponses: true,
        ),
      );

    final aliceResponse = await offlineDio.post(
      '/login',
      data: {'user': 'alice'},
    );
    final bobResponse = await offlineDio.post(
      '/login',
      data: {'user': 'bob'},
    );

    expect(aliceResponse.data, 'real:alice');
    expect(bobResponse.data, 'real:bob');
    expect(offlineAdapter.fetchCount, 0);
  });

  test('records error responses and replays them from Hive cache', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    final onlineAdapter = _StatusAdapter(
      body: 'missing',
      statusCode: 404,
    );
    final onlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = onlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
        ),
      );

    await expectLater(
      onlineDio.get('/missing'),
      throwsA(
        isA<DioException>()
            .having((error) => error.response?.statusCode, 'statusCode', 404)
            .having((error) => error.response?.data, 'data', 'missing'),
      ),
    );
    expect(store.readResponse(method: 'GET', path: '/missing'), 'missing');

    final offlineAdapter = _CountingAdapter();
    final offlineDio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = offlineAdapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          replayCachedResponses: true,
        ),
      );

    final cachedResponse = await offlineDio.get('/missing');

    expect(cachedResponse.data, 'missing');
    expect(cachedResponse.statusCode, 404);
    expect(offlineAdapter.fetchCount, 0);
  });

  test('updates, reads, and exports a specified cached response', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      data: {'name': 'edited'},
      statusCode: 202,
      statusMessage: 'Accepted',
      headers: {
        'x-cache': ['edited'],
      },
    );

    expect(
      store.readResponse(method: 'GET', path: '/users'),
      {'name': 'edited'},
    );
    final mock = store.readMock(method: 'GET', path: '/users');
    expect(mock?.method, 'GET');
    expect(mock?.path, '/users');
    expect(mock?.data, {'name': 'edited'});
    expect(mock?.statusCode, 202);
    expect(mock?.statusMessage, 'Accepted');
    expect(mock?.headers, {
      'x-cache': ['edited'],
    });

    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          replayCachedResponses: true,
        ),
      );

    final response = await dio.get('/users');

    expect(response.data, {'name': 'edited'});
    expect(response.statusCode, 202);
    expect(response.statusMessage, 'Accepted');
    expect(response.headers.value('x-cache'), 'edited');
    expect(adapter.fetchCount, 0);

    final exported = store.exportMockMaps();
    expect(exported, hasLength(1));
    expect(
      (exported.single['request'] as Map)['path'],
      '/users',
    );
    expect(
      ((exported.single['response'] as Map)['data'] as Map)['name'],
      'edited',
    );
    expect(exported.single['createdAt'], isA<String>());
    expect(exported.single['updatedAt'], isA<String>());
    expect(
      DateTime.tryParse(exported.single['createdAt'] as String),
      isNotNull,
    );
  });

  test('keeps cached response fields when update parameters are omitted',
      () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      data: {'name': 'cached'},
      statusCode: 202,
      statusMessage: 'Accepted',
      headers: {
        'x-cache': ['cached'],
      },
    );

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      data: {'name': 'edited'},
    );

    final adapter = _CountingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com'))
      ..httpClientAdapter = adapter
      ..interceptors.add(
        MockInterceptor(
          const [],
          cacheStore: store,
          replayCachedResponses: true,
        ),
      );

    final response = await dio.get('/users');

    expect(response.data, {'name': 'edited'});
    expect(response.statusCode, 202);
    expect(response.statusMessage, 'Accepted');
    expect(response.headers.value('x-cache'), 'cached');
    expect(adapter.fetchCount, 0);
  });

  test('clears cached nullable response fields when requested', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final store = await DioMockCacheStore.open(
      boxName: 'cache_${DateTime.now().microsecondsSinceEpoch}',
      path: tempDir.path,
    );
    addTearDown(() async {
      await store.close();
      await tempDir.delete(recursive: true);
    });

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      data: {'name': 'cached'},
      statusCode: 202,
      statusMessage: 'Accepted',
      headers: {
        'x-cache': ['cached'],
      },
    );

    await store.updateResponse(
      method: 'GET',
      path: '/users',
      clearData: true,
      clearStatusMessage: true,
      clearHeaders: true,
    );

    final mock = store.readMock(method: 'GET', path: '/users');

    expect(mock?.data, isNull);
    expect(mock?.statusCode, 202);
    expect(mock?.statusMessage, isNull);
    expect(mock?.headers, isNull);
  });

  test('keeps cached responses after the Hive box is reopened', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'mock_interceptor_cache_test_',
    );
    final boxName = 'cache_${DateTime.now().microsecondsSinceEpoch}';
    final store = await DioMockCacheStore.open(
      boxName: boxName,
      path: tempDir.path,
    );

    await store.updateResponse(
      method: 'POST',
      path: '/login',
      data: {'token': 'persisted'},
    );
    await store.close();

    final reopenedStore = await DioMockCacheStore.open(
      boxName: boxName,
      path: tempDir.path,
    );
    addTearDown(() async {
      await reopenedStore.close();
      await tempDir.delete(recursive: true);
    });

    expect(
      reopenedStore.readResponse(method: 'POST', path: '/login'),
      {'token': 'persisted'},
    );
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

class _BodyEchoAdapter implements HttpClientAdapter {
  int fetchCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    fetchCount++;

    return ResponseBody.fromString(
      'real:${(options.data as Map)['user']}',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter({
    required this.body,
    required this.statusCode,
  });

  final String body;
  final int statusCode;
  int fetchCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    fetchCount++;

    return ResponseBody.fromString(
      body,
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
