import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../shared/hosted/hosted_relay_auth.dart';
import '../../shared/identity_archives/identity_archives.dart'
    show relayInformationClientProvider;
import '../../shared/relay/nip11_document.dart';
import '../../shared/relay/relay.dart';
import 'channel_file_models.dart';

/// The relay's channel-files HTTP routes (`docs/architecture/channel-knowledge-adr.md`,
/// "Contract v1"). Every method throws [ChannelFilesException] when the relay
/// refuses, and another exception for a transport failure.
abstract class ChannelFilesApi {
  /// Every entry under [prefix], following the cursor to the end.
  Future<List<ChannelFileEntry>> list(String channelId, {String prefix = '/'});

  Future<ChannelFileEntry> putFile(
    String channelId, {
    required String path,
    required String sha256,
    required int size,
    required String mime,
    required String name,
  });

  Future<ChannelFileEntry> createFolder(String channelId, String path);

  /// Moves a file or folder, with its children; returns how many moved.
  Future<int> move(
    String channelId, {
    required String from,
    required String to,
  });

  /// Deletes a file, or a folder with its children; returns how many.
  Future<int> delete(String channelId, String path);

  /// The media URL the relay redirects a download of [path] to.
  Future<Uri> downloadLocation(String channelId, String path);

  Future<ChannelFileSettings> settings(String channelId);

  Future<ChannelFileSettings> updateSettings(
    String channelId, {
    String? filesWrite,
    bool? knowledge,
  });
}

const _requestTimeout = Duration(seconds: 20);
const _listPageSize = 500;
const _maxListPages = 40;

/// [ChannelFilesApi] over HTTP with a NIP-98 proof on every request.
class HttpChannelFilesApi implements ChannelFilesApi {
  HttpChannelFilesApi({
    required http.Client client,
    required String baseUrl,
    required String? nsec,
    String? pubkey,
  }) : _client = client,
       _baseUrl = Uri.parse(baseUrl),
       _nsec = nsec,
       _pubkey = pubkey;

  final http.Client _client;
  final Uri _baseUrl;
  final String? _nsec;
  final String? _pubkey;

  Uri _uri(String channelId, String tail, [Map<String, String>? query]) {
    final path = '/api/channels/${Uri.encodeComponent(channelId)}/$tail';
    return _baseUrl.replace(
      path: path,
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Map<String, String> _headers(String method, Uri url, List<int> body) => {
    'Authorization': buildNip98AuthHeader(
      method: method,
      url: url.toString(),
      bodyBytes: body,
      nsec: _nsec,
      pubkey: _pubkey,
    ),
    'Accept': 'application/json',
    if (body.isNotEmpty) 'Content-Type': 'application/json',
  };

  Future<Map<String, dynamic>> _send(
    String method,
    Uri url, {
    Map<String, Object?>? body,
  }) async {
    final bytes = body == null ? const <int>[] : utf8.encode(jsonEncode(body));
    final request = http.Request(method, url)
      ..headers.addAll(_headers(method, url, bytes))
      ..bodyBytes = bytes;
    final response = await http.Response.fromStream(
      await _client.send(request).timeout(_requestTimeout),
    );
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    final Object? decoded;
    try {
      decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    } on FormatException {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        throw const FormatException('The relay sent an unreadable answer.');
      }
      throw ChannelFilesException.fromResponse(response.statusCode, null);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ChannelFilesException.fromResponse(
        response.statusCode,
        _errorCode(decoded),
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The relay sent an unexpected answer.');
    }
    return decoded;
  }

  /// Reads the error code from `{ "error": "code" }`, `{ "code": "..." }` or
  /// `{ "error": { "code": "..." } }`.
  static String? _errorCode(Object? decoded) {
    if (decoded is! Map) return null;
    final error = decoded['error'];
    if (error is String) return error;
    if (error is Map && error['code'] is String) return error['code'] as String;
    final code = decoded['code'];
    return code is String ? code : null;
  }

  @override
  Future<List<ChannelFileEntry>> list(
    String channelId, {
    String prefix = '/',
  }) async {
    final entries = <ChannelFileEntry>[];
    String? cursor;
    for (var page = 0; page < _maxListPages; page++) {
      final url = _uri(channelId, 'files', {
        'prefix': prefix,
        'limit': '$_listPageSize',
        'cursor': ?cursor,
      });
      final body = await _send('GET', url);
      final files = body['files'];
      if (files is List) {
        entries.addAll(
          files.whereType<Map<String, dynamic>>().map(
            ChannelFileEntry.fromJson,
          ),
        );
      }
      final next = body['next_cursor'];
      if (next is! String || next.isEmpty) return entries;
      cursor = next;
    }
    return entries;
  }

  @override
  Future<ChannelFileEntry> putFile(
    String channelId, {
    required String path,
    required String sha256,
    required int size,
    required String mime,
    required String name,
  }) async => ChannelFileEntry.fromJson(
    await _send(
      'PUT',
      _uri(channelId, 'files'),
      body: {
        'path': path,
        'sha256': sha256,
        'size': size,
        'mime': mime,
        'name': name,
      },
    ),
  );

  @override
  Future<ChannelFileEntry> createFolder(String channelId, String path) async =>
      ChannelFileEntry.fromJson(
        await _send('POST', _uri(channelId, 'folders'), body: {'path': path}),
      );

  @override
  Future<int> move(
    String channelId, {
    required String from,
    required String to,
  }) async {
    final body = await _send(
      'POST',
      _uri(channelId, 'files/move'),
      body: {'from': from, 'to': to},
    );
    return (body['moved'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<int> delete(String channelId, String path) async {
    final body = await _send(
      'DELETE',
      _uri(channelId, 'files', {'path': path}),
    );
    return (body['deleted'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<Uri> downloadLocation(String channelId, String path) async {
    final url = _uri(channelId, 'files/download', {'path': path});
    final request = http.Request('GET', url)
      ..followRedirects = false
      ..headers.addAll(_headers('GET', url, const []));
    final response = await http.Response.fromStream(
      await _client.send(request).timeout(_requestTimeout),
    );
    final location = response.headers['location'];
    if (response.statusCode >= 300 &&
        response.statusCode < 400 &&
        location != null) {
      return url.resolve(location);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      // A relay that serves the bytes itself: fetch the same URL again.
      return url;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      decoded = null;
    }
    throw ChannelFilesException.fromResponse(
      response.statusCode,
      _errorCode(decoded),
    );
  }

  @override
  Future<ChannelFileSettings> settings(String channelId) async =>
      ChannelFileSettings.fromJson(
        await _send('GET', _uri(channelId, 'file-settings')),
      );

  @override
  Future<ChannelFileSettings> updateSettings(
    String channelId, {
    String? filesWrite,
    bool? knowledge,
  }) async => ChannelFileSettings.fromJson(
    await _send(
      'PATCH',
      _uri(channelId, 'file-settings'),
      body: {'files_write': ?filesWrite, 'knowledge': ?knowledge},
    ),
  );
}

/// The HTTP client for channel-files calls, with the hosted relay's headers.
final channelFilesHttpClientProvider = Provider<http.Client>((ref) {
  final client = ref.watch(hostedHttpClientFactoryProvider)();
  ref.onDispose(client.close);
  return client;
});

final channelFilesApiProvider = Provider<ChannelFilesApi>((ref) {
  final config = ref.watch(relayConfigProvider);
  return HttpChannelFilesApi(
    client: ref.watch(channelFilesHttpClientProvider),
    baseUrl: config.baseUrl,
    nsec: config.nsec,
    pubkey: ref.watch(myPubkeyProvider),
  );
});

/// NIP-11 extension a relay advertises when it serves channel files.
const channelFilesExtension = 'colmenis-channel-files';

/// Whether a NIP-11 document advertises [channelFilesExtension].
bool channelFilesAdvertised(Object? information) {
  if (information is! Map) return false;
  final extensions = information['supported_extensions'];
  return extensions is List && extensions.contains(channelFilesExtension);
}

/// Whether the community's relay serves channel files, from its NIP-11
/// document. A document that does not advertise them reads as false; a
/// document that cannot be read reads as true, so a slow or flaky link never
/// hides the feature and the routes answer for themselves.
final channelFilesSupportedProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final baseUrl = ref.watch(relayConfigProvider.select((c) => c.baseUrl));
  final client = ref.watch(relayInformationClientProvider);
  final Object? information;
  try {
    information = await fetchNip11Document(client, Uri.parse(baseUrl));
  } catch (_) {
    return true;
  }
  return channelFilesAdvertised(information);
});
