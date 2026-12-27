import 'package:http/http.dart' as http;

import 'locale_resolution.dart';

/// Adds `Accept-Language` (D107.4) so BuilderLab and runtime answer in the
/// language the app shows. Always sends the UI language, `en` while
/// Spanish is off (D116), and never overrides a header the caller set.
class AcceptLanguageClient extends http.BaseClient {
  AcceptLanguageClient(this._inner, {String? Function()? language})
    : _language = language ?? (() => ActiveLocale.acceptLanguage);

  final http.Client _inner;
  final String? Function() _language;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final tag = _language();
    if (tag != null && !request.headers.containsKey('Accept-Language')) {
      request.headers['Accept-Language'] = tag;
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
