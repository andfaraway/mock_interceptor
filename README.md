# mock_interceptor

A Dio interceptor for returning local mock responses before a request reaches the network.

It can also persist real request and response data to Hive. After your app completes a flow once while online, you can replay the cached responses later when the network is unavailable.

[中文文档](README.zh-CN.md)

## Installation

Add the package to your `pubspec.yaml`:

```yaml
dependencies:
  mock_interceptor:
    path: ../mock_interceptor
```

Then import it:

```dart
import 'package:mock_interceptor/mock_interceptor.dart';
```

## Basic Usage

By default, static mocks are disabled. Pass `enabled: true` when you want to serve local mock responses.

```dart
final dio = Dio();

dio.interceptors.add(
  MockInterceptor(
    [
      const DioMock.get(
        '/users',
        data: [
          {'id': 1, 'name': 'Alice'},
        ],
      ),
      const DioMock.post(
        '/users',
        data: {'message': 'created'},
        statusCode: 201,
        headers: {
          'x-mock': ['true'],
        },
      ),
    ],
    enabled: true,
  ),
);

final users = await dio.get('/users');
```

## Mock Rules

Each `DioMock` describes the request method, path, and response data:

```dart
const DioMock(
  method: 'PUT',
  path: '/users/1',
  data: {'name': 'Alice'},
)
```

Convenience constructors are available for common methods:

```dart
const DioMock.get('/users', data: []);
const DioMock.post('/users', data: {'message': 'created'});
```

## Matching Rules

Mocks match by method and path. A mock path may include a query string.

When a request has a query string, query-specific mocks are checked before path-only mocks. This keeps broad rules from shadowing more specific rules.

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: {'id': 0}),
    const DioMock.get('/users?id=1', data: {'id': 1}),
    const DioMock.post('/users', data: {'message': 'created'}),
  ],
  enabled: true,
);
```

`GET /users?id=1` returns `{'id': 1}` even though the broader `/users` mock appears first.

Query parameter order does not matter. `/users?a=1&b=2` and `/users?b=2&a=1` are treated as the same request.

## Response Metadata

Use these fields when a mock needs a custom status code, headers, status message, or delay:

```dart
const DioMock.post(
  '/users',
  data: {'error': 'invalid'},
  statusCode: 422,
  statusMessage: 'Unprocessable Content',
  headers: {
    'content-type': ['application/json'],
  },
  delay: Duration(milliseconds: 300),
)
```

Static mock responses use a default delay of 500ms. You can override it on the interceptor:

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
  defaultMockDelay: const Duration(milliseconds: 100),
);
```

Per-mock `delay` has higher priority than `defaultMockDelay`. Set `defaultMockDelay: Duration.zero` if you want mock responses to return immediately.

## Mock Exceptions

Set `exceptionType` to reject the request with a `DioException` instead of returning a normal response.

```dart
const DioMock.get(
  '/users',
  delay: Duration(seconds: 25),
  exceptionType: DioExceptionType.receiveTimeout,
)
```

For timeout exceptions, the interceptor uses the timeout configured on the current `RequestOptions` when available. For example, `receiveTimeout` uses `options.receiveTimeout`.

## Enable Or Disable Static Mocks

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
);
```

Set `enabled: false` to let unmatched requests continue to the real network.

## Hive Persistent Cache

Create a Hive-backed cache store and pass it to the interceptor.

```dart
final cacheStore = await DioMockCacheStore.open(
  path: appDocumentsDirectory.path,
);

final dio = Dio();
dio.interceptors.add(
  MockInterceptor(
    const [],
    cacheStore: cacheStore,
  ),
);
```

When `cacheStore` is provided, successful responses are recorded to Hive by default. Cache entries include:

- request method
- request uri
- request path
- request query
- request headers
- request data
- response data
- response statusCode
- response statusMessage
- response headers
- createdAt as an ISO string
- updatedAt as an ISO string

To record and replay only specific APIs, pass `cacheableRequests`. It uses the
same method, path, and query matching rules as static mocks.

```dart
dio.interceptors.add(
  MockInterceptor(
    const [],
    cacheStore: cacheStore,
    cacheableRequests: const [
      DioMock.get('/goal'),
    ],
  ),
);
```

## Replay Cached Responses Offline

After your app has completed a flow once while online, enable `replayCachedResponses` to serve the last cached response from Hive before the request reaches the network.

```dart
dio.interceptors.add(
  MockInterceptor(
    const [],
    cacheStore: cacheStore,
    replayCachedResponses: true,
  ),
);
```

When a cached response is found, the request does not reach the real network layer. This is useful for offline debugging, reproducing flows when APIs are unstable, or using the last real data as local mock data.

## Read A Specific Cached Response

```dart
final response = cacheStore.readResponse(
  method: 'GET',
  path: '/users',
);
```

For requests with query parameters:

```dart
final response = cacheStore.readResponse(
  method: 'GET',
  path: '/users',
  queryParameters: {
    'id': 1,
  },
);
```

For requests with a body, pass the same body to match by its hash:

```dart
final response = cacheStore.readResponse(
  method: 'POST',
  path: '/login',
  data: {'user': 'alice'},
);
```

To read the full cached mock definition, use `readMock`:

```dart
final mock = cacheStore.readMock(
  method: 'GET',
  path: '/users',
);
```

## Update A Specific Cached Response

You can manually override the cached response for a specific API. After that, if `replayCachedResponses` is enabled, future requests return the edited response.

When updating an existing cache entry, omitted response fields keep their cached values.
Use `clearData`, `clearStatusMessage`, or `clearHeaders` to clear nullable response fields.

```dart
await cacheStore.updateResponse(
  method: 'GET',
  path: '/users',
  data: {'name': 'edited'},
  statusCode: 202,
  statusMessage: 'Accepted',
  headers: {
    'x-cache': ['edited'],
  },
);
```

For requests with a body, use `requestData` to identify the request being edited:

```dart
await cacheStore.updateResponse(
  method: 'POST',
  path: '/login',
  requestData: {'user': 'alice'},
  data: {'token': 'edited'},
);
```

## Export All Cached Mocks

```dart
final entries = cacheStore.exportMocks();
```

For serializable maps:

```dart
final maps = cacheStore.exportMockMaps();
```

Each exported entry contains request, response, creation time, and update time. You can use the exported data for debugging, display, persistence, or further editing.

## Delete And Clear Cache

Delete a specific cached response:

```dart
await cacheStore.delete(
  method: 'GET',
  path: '/users',
);
```

Clear all cached responses:

```dart
await cacheStore.clear();
```

## Use Cache After App Restart

Hive data is persisted to the provided `path`. After the app is killed and restarted, open the store again with the same path and box name to keep using the saved mock data.

```dart
final cacheStore = await DioMockCacheStore.open(
  boxName: DioMockCacheStore.defaultBoxName,
  path: appDocumentsDirectory.path,
);
```

## Common Configurations

Record real online responses:

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
);
```

Prefer cached responses offline:

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
  replayCachedResponses: true,
);
```

Use static mocks first, then fall back to cached responses:

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
  cacheStore: cacheStore,
  replayCachedResponses: true,
);
```

Do not record responses, only replay existing cached data:

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
  recordResponses: false,
  replayCachedResponses: true,
);
```

## Notes

- `DioMockCacheStore.open(...)` is asynchronous. Initialize it before configuring Dio.
- If `cacheStore` is not provided, the interceptor does not write or read cached responses.
- `replayCachedResponses` defaults to `false`. By default, successful responses are recorded, but requests still use the real network.
- Cache keys are generated from method, path, query string, and a request body hash when a body is present.
- Hive can reliably store primitive values, List, Map, Uint8List, and similar values. DateTime values are stored as ISO strings, and unsupported objects are converted to strings.
