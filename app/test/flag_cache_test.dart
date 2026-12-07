import 'dart:io';
import 'dart:typed_data';

import 'package:ai_translator/core/theme/flag_cache.dart';
import 'package:flutter_test/flutter_test.dart';

/// A real 1x1 PNG: enough to prove bytes survive the round trip.
final _png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

void main() {
  late Directory tempDir;
  late HttpServer server;
  var requests = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('flag_cache_test');
    FlagCache.cacheDirectoryOverride = tempDir.path;

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests = 0;
    server.listen((request) async {
      requests++;
      request.response.headers.contentType = ContentType('image', 'png');
      request.response.add(_png);
      await request.response.close();
    });
    FlagCache.baseUri = Uri.parse('http://127.0.0.1:${server.port}/');
  });

  tearDown(() async {
    FlagCache.cacheDirectoryOverride = null;
    FlagCache.baseUri = Uri.https('emojicdn.elk.sh', '/');
    await server.close(force: true);
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('ignores an empty emoji without a request', () async {
    expect(await FlagCache.instance.resolve(''), isNull);
    expect(requests, 0);
  });

  test('downloads once, then serves the second call from memory', () async {
    final first = await FlagCache.instance.resolve('🇷🇺');
    expect(first, equals(_png));
    expect(requests, 1);

    final second = await FlagCache.instance.resolve('🇷🇺');
    expect(second, equals(_png));
    expect(requests, 1, reason: 'the second call must not hit the network');
    expect(FlagCache.instance.peek('🇷🇺'), equals(_png));
  });

  test('a cold start reads the flag from disk without the network', () async {
    // Simulate a previous run: only the file on disk exists.
    final file = File(
      '${tempDir.path}/flags/${FlagCache.fileNameFor('🇺🇸')}',
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_png);

    final bytes = await FlagCache.instance.resolve('🇺🇸');
    expect(bytes, equals(_png));
    expect(requests, 0, reason: 'the disk cache must be used offline');
  });

  test('a broken cache entry falls through to the network', () async {
    final file = File(
      '${tempDir.path}/flags/${FlagCache.fileNameFor('🇩🇪')}',
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(const <int>[]);

    final bytes = await FlagCache.instance.resolve('🇩🇪');
    expect(bytes, equals(_png));
    expect(requests, 1);
  });

  test('different emoji get different cache files', () {
    expect(
      FlagCache.fileNameFor('🇷🇺'),
      isNot(equals(FlagCache.fileNameFor('🇺🇸'))),
    );
    expect(FlagCache.fileNameFor('🇷🇺'), matches(RegExp(r'^flag_[0-9a-f]{8}\.png$')));
  });
}
