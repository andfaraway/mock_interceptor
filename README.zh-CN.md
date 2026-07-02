# mock_interceptor

`mock_interceptor` 是一个基于 Dio 的请求拦截器，用于在请求真正到达网络层之前返回本地 mock 数据。

它也支持把真实请求的 request 和 response 持久化到 Hive。完整流程在线跑过一次后，后续可以开启缓存回放，在断网或服务不可用时直接使用上一次请求的返回。

[English](README.md)

## 安装

在 `pubspec.yaml` 中添加依赖：

```yaml
dependencies:
  mock_interceptor:
    path: ../mock_interceptor
```

然后导入：

```dart
import 'package:mock_interceptor/mock_interceptor.dart';
```

## 基础用法

默认情况下，拦截器不会返回本地 mock。需要传入 `enabled: true` 才会启用静态 mock 规则。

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

## Mock 规则

每个 `DioMock` 描述一个请求方法、路径和响应数据：

```dart
const DioMock(
  method: 'PUT',
  path: '/users/1',
  data: {'name': 'Alice'},
)
```

也可以使用便捷构造：

```dart
const DioMock.get('/users', data: []);
const DioMock.post('/users', data: {'message': 'created'});
```

## 匹配规则

mock 会按请求 method 和 path 匹配。`path` 可以包含 query string。

当请求带 query string 时，会优先匹配包含 query 的规则，再匹配只有 path 的兜底规则，避免宽泛规则覆盖精确规则。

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

`GET /users?id=1` 会返回 `{'id': 1}`，即使更宽泛的 `/users` 规则写在前面。

query 参数顺序不影响匹配，`/users?a=1&b=2` 和 `/users?b=2&a=1` 会被视为同一个请求。

## 响应元数据

如果 mock 需要指定状态码、响应头、状态文案或延迟，可以使用下面这些字段：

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

静态 mock 响应默认会延迟 500ms 返回。可以通过拦截器构造器覆盖这个默认值：

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
  defaultMockDelay: const Duration(milliseconds: 100),
);
```

单个 `DioMock.delay` 的优先级高于 `defaultMockDelay`。如果希望 mock 立即返回，可以设置 `defaultMockDelay: Duration.zero`。

## 模拟异常

设置 `exceptionType` 后，拦截器会抛出对应类型的 `DioException`，而不是返回正常响应。

```dart
const DioMock.get(
  '/users',
  delay: Duration(seconds: 25),
  exceptionType: DioExceptionType.receiveTimeout,
)
```

超时类异常会优先使用当前请求 `RequestOptions` 上配置的 timeout。例如 `receiveTimeout` 会使用 `options.receiveTimeout`。

## 开启或关闭静态 Mock

```dart
MockInterceptor(
  [
    const DioMock.get('/users', data: []),
  ],
  enabled: true,
);
```

设置 `enabled: false` 时，静态 mock 不会生效，未命中的请求会继续走真实网络。

## Hive 持久化缓存

先创建一个 Hive-backed cache store，再传给拦截器。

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

只要传入 `cacheStore`，成功响应会默认写入 Hive。缓存内容包含：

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
- createdAt ISO 字符串
- updatedAt ISO 字符串

如果只想记录和回放指定接口，可以传入 `cacheableRequests`。匹配规则和静态 mock 一致，会按 method、path 和 query 判断。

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

## 离线回放缓存

完整流程在线跑过一次后，可以开启 `replayCachedResponses`，让请求优先从 Hive 返回上一次缓存的 response。

```dart
dio.interceptors.add(
  MockInterceptor(
    const [],
    cacheStore: cacheStore,
    replayCachedResponses: true,
  ),
);
```

开启后，如果缓存命中，请求不会到达真实网络层。适合断网调试、接口不稳定时复现流程、或用上一次真实数据做本地 mock。

## 读取指定接口缓存

```dart
final response = cacheStore.readResponse(
  method: 'GET',
  path: '/users',
);
```

带 query 参数的请求可以这样读取：

```dart
final response = cacheStore.readResponse(
  method: 'GET',
  path: '/users',
  queryParameters: {
    'id': 1,
  },
);
```

带 body 的请求可以传入同样的 body，通过 body hash 匹配：

```dart
final response = cacheStore.readResponse(
  method: 'POST',
  path: '/login',
  data: {'user': 'alice'},
);
```

如果需要读取完整的缓存 mock 定义，可以使用 `readMock`：

```dart
final mock = cacheStore.readMock(
  method: 'GET',
  path: '/users',
);
```

## 修改指定接口返回

可以手动覆盖某个接口的缓存 response。覆盖后，如果开启 `replayCachedResponses`，后续请求会直接返回修改后的内容。

更新已有缓存时，未传入的 response 字段会沿用缓存中的值。
如果需要清空可空的 response 字段，可以使用 `clearData`、`clearStatusMessage` 或 `clearHeaders`。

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

带 body 的请求可以用 `requestData` 指定要修改的是哪一次请求：

```dart
await cacheStore.updateResponse(
  method: 'POST',
  path: '/login',
  requestData: {'user': 'alice'},
  data: {'token': 'edited'},
);
```

## 导出所有 Mock 缓存

```dart
final entries = cacheStore.exportMocks();
```

如果需要可序列化的 Map：

```dart
final maps = cacheStore.exportMockMaps();
```

导出的每一项都包含 request、response、创建时间和更新时间，可以用于调试、展示、保存或二次编辑。

## 删除和清空缓存

删除指定接口缓存：

```dart
await cacheStore.delete(
  method: 'GET',
  path: '/users',
);
```

清空所有缓存：

```dart
await cacheStore.clear();
```

## App 重启后继续使用缓存

Hive 数据会持久化到传入的 `path`。App 被杀掉后，只要再次使用相同的 path 和 boxName 打开 store，就可以继续读取上次保存的 mock 数据。

```dart
final cacheStore = await DioMockCacheStore.open(
  boxName: DioMockCacheStore.defaultBoxName,
  path: appDocumentsDirectory.path,
);
```

## 常见配置组合

在线记录真实响应：

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
);
```

离线优先使用缓存：

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
  replayCachedResponses: true,
);
```

静态 mock 优先，未命中时再读取缓存：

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

不记录响应，只使用已有缓存：

```dart
MockInterceptor(
  const [],
  cacheStore: cacheStore,
  recordResponses: false,
  replayCachedResponses: true,
);
```

## 注意事项

- `DioMockCacheStore.open(...)` 是异步方法，建议在配置 Dio 前完成初始化。
- 如果没有传入 `cacheStore`，拦截器不会写入缓存，也不会读取缓存。
- `replayCachedResponses` 默认为 `false`。默认行为是记录成功响应，但请求仍然走真实网络。
- 缓存 key 由 method、path、query string 生成；请求带 body 时会额外包含 body hash。
- Hive 只能稳定保存基础类型、List、Map、Uint8List 等数据；DateTime 会以 ISO 字符串保存，无法直接保存的对象会被转成字符串。
