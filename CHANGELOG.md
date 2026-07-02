## Unreleased

* Add Hive-backed persistent request/response cache support.
* Add cached response replay, export, read, update, delete, and clear APIs.
* Add configurable default delay for static mock responses.
* Add request body hash matching for cached responses with request bodies.
* Add `cacheableRequests` to restrict cache recording and replay to specific APIs.
* Add caching for error responses that include a Dio response.
* Store cache timestamps as ISO strings.

## 0.0.1

* Initial release.
* Add `DioMockInterceptor` for returning local Dio mock responses before requests reach the network.
* Add `DioMock` rules with method, path, response metadata, delay, and exception simulation support.
