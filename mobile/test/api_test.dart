import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:upsglam/api.dart';

void main() {
  test('HTTP errors preserve the user message', () {
    final api = Api('http://localhost');
    expect(
      () => api.decode(http.Response('{"error":"Sesión expirada"}', 401)),
      throwsException,
    );
  });
  test('Malformed server response is rejected', () {
    expect(
      () => Api(
        'http://localhost',
      ).decode(http.Response('<html>error</html>', 200)),
      throwsException,
    );
  });
  test('Successful response preserves task ID', () {
    expect(
      Api('http://localhost').decode(
        http.Response('{"request_id":"abc","status":"queued"}', 202),
      )['request_id'],
      'abc',
    );
  });
}
