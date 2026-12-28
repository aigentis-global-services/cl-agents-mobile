import 'dart:convert';
import 'dart:io';

import 'package:colmenis/features/agents/agent_avatar_picker.dart';
import 'package:colmenis/shared/agents/agent_avatar_catalog.dart';
import 'package:colmenis/shared/relay/media_auth.dart';
import 'package:colmenis/shared/relay/media_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

const _previousHost = 'dwwgwmfqqjotj.cloudfront.net';

void main() {
  test('every catalog picture is served by the current host', () {
    for (final character in agentAvatarCatalog) {
      expect(character.url, startsWith('https://assets.colmenis.ai/avatars/'));
    }
  });

  test('shipped source names the previous host only in its aliases', () {
    final mentions = <String>[];
    for (final root in [
      'lib',
      'android/app/src/main',
      'ios/Runner',
      'ios/ColmenisPushKit/Sources',
    ]) {
      final files = Directory(root).listSync(recursive: true).whereType<File>();
      for (final file in files) {
        // latin1 reads binary assets too, without decoding errors.
        final count = _previousHost
            .allMatches(latin1.decode(file.readAsBytesSync()))
            .length;
        mentions.addAll(List.filled(count, file.path));
      }
    }
    expect(mentions, [
      'lib/shared/animated_avatar.dart',
      'ios/ColmenisPushKit/Sources/ColmenisPushKit/ColmenisNotificationAvatarLoader.swift',
    ]);
  });

  test('a saved picture is requested from the current host', () {
    final catalog = agentAvatarCatalog.first.url;
    final saved = catalog.replaceFirst('assets.colmenis.ai', _previousHost);
    final provider = MediaImageProvider(
      url: saved,
      auth: MediaGetAuthService(baseUrl: 'https://relay.example', nsec: null),
      client: http_testing.MockClient((_) async => http.Response('', 404)),
    );

    expect(provider.url, catalog);
  });

  test('a saved picture selects its catalog character', () {
    final catalog = agentAvatarCatalog.first.url;
    final saved = catalog.replaceFirst('assets.colmenis.ai', _previousHost);

    expect(AgentAvatarSelection.url(saved).url, catalog);
  });
}
