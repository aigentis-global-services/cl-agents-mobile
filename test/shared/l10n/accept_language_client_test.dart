import 'package:colmenis/shared/l10n/accept_language_client.dart';
import 'package:colmenis/shared/l10n/locale_resolution.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<Map<String, String>> sent({
    String? language,
    Map<String, String> headers = const {},
  }) async {
    late Map<String, String> seen;
    final client = AcceptLanguageClient(
      MockClient((request) async {
        seen = request.headers;
        return http.Response('', 200);
      }),
      language: () => language,
    );
    await client.get(
      Uri.https('builderlab.example.org', '/x'),
      headers: headers,
    );
    return seen;
  }

  test('adds the language tag', () async {
    expect((await sent(language: 'es'))['accept-language'], 'es');
  });

  test('defaults to the active UI language, en with Spanish off', () async {
    ActiveLocale.reset();
    late Map<String, String> seen;
    final client = AcceptLanguageClient(
      MockClient((request) async {
        seen = request.headers;
        return http.Response('', 200);
      }),
    );
    await client.get(Uri.https('builderlab.example.org', '/x'));
    expect(seen['accept-language'], 'en');
  });

  test('adds nothing when the tag is null', () async {
    expect((await sent()).containsKey('accept-language'), isFalse);
  });

  test('keeps a header the caller set', () async {
    final headers = await sent(
      language: 'es',
      headers: {'Accept-Language': 'en'},
    );
    expect(headers['accept-language'], 'en');
  });

  test('close closes the inner client', () {
    var closed = false;
    final inner = _Closing(() => closed = true);
    AcceptLanguageClient(inner, language: () => null).close();
    expect(closed, isTrue);
  });
}

class _Closing extends http.BaseClient {
  _Closing(this.onClose);
  final void Function() onClose;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();
  @override
  void close() => onClose();
}
