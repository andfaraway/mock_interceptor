# mock_interceptor

A small Dio interceptor for returning local mock responses before a request reaches the network.

By default, the interceptor is disabled. Pass `enabled: true` when you want to
serve mock responses.

## Usage

```dart
final dio = Dio();

dio.interceptors.add(
  DioMockInterceptor(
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

Each mock describes the request method, path, and response:

```dart
const DioMock(
  method: 'PUT',
  path: '/users/1',
  data: {'name': 'Alice'},
)
```

`DioMock.get(...)` and `DioMock.post(...)` are convenience constructors.

## Matching Rules

Mocks match by method and path. A mock path may include a query string.

When the request has a query string, query-specific mocks are checked before path-only mocks. This keeps specific mocks from being shadowed by a broader rule.

Examples:

```dart
DioMockInterceptor(
  [
    const DioMock.get('/users', data: {'id': 0}),
    const DioMock.get('/users?id=1', data: {'id': 1}),
    const DioMock.post('/users', data: {'message': 'created'}),
  ],
  enabled: true,
);
```

`GET /users?id=1` returns `{'id': 1}` even though the broader `/users` mock appears first.

## Response Metadata

Use these fields when the mock needs status, headers, status message, or delay:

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

## Mock Exceptions

Set `exceptionType` to reject the request with a `DioException` instead of
returning a response:

```dart
const DioMock.get(
  '/users',
  delay: Duration(seconds: 25),
  exceptionType: DioExceptionType.receiveTimeout,
)
```

This mock waits for `delay`, then throws a `DioException` whose `type` is
`DioExceptionType.receiveTimeout`.

For timeout exception messages, the interceptor uses the request timeout from
`RequestOptions` when it is available. For example, `receiveTimeout` uses
`options.receiveTimeout`.

## Enable Or Disable

```dart
DioMockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
);
```

Set `enabled: false` to let all requests continue normally.
