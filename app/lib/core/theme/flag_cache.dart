import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// Flag images resolved from emojicdn.elk.sh, one request per language.
///
/// The whole list is never fetched at once. A language's flag is requested the
/// first time its row is built, and the bytes are cached on disk, so the second
/// launch is offline and instant. Requests are capped so scrolling fast through
/// the list cannot open dozens of connections at once.
class FlagCache {
  FlagCache._();

  static final FlagCache instance = FlagCache._();

  /// How many downloads may be in flight at the same time.
  static const int _maxConcurrent = 4;

  /// How many images stay in memory. Small on purpose: the list scrolls, the
  /// disk cache is the real one.
  static const int _memoryEntries = 160;

  final Map<String, Uint8List> _memory = {};
  final Map<String, Future<Uint8List?>> _inFlight = {};
  final List<String> _memoryOrder = [];
  int _active = 0;
  Directory? _cacheDir;
  String? _cacheDirOverrideKey;

  @visibleForTesting
  static String? cacheDirectoryOverride;

  /// Host that serves flag images. Tests point this at a local server so the
  /// suite never touches the network.
  @visibleForTesting
  static Uri baseUri = Uri.https('emojicdn.elk.sh', '/');

  /// Cache file name for [emoji]. Exposed so a test can seed a file.
  @visibleForTesting
  static String fileNameFor(String emoji) => _fileNameFor(emoji);

  static String _fileNameFor(String emoji) {
    // The emoji itself is not a safe file name, so hash it. Stable across runs.
    final bytes = utf8.encode('flag:$emoji');
    var hash = 0x811c9dc5;
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'flag_${hash.toRadixString(16).padLeft(8, '0')}.png';
  }

  Future<Directory> _directory() async {
    // A test (or a "clear cache" action) may swap the base directory while the
    // singleton is alive; the resolved path must follow it.
    final overrideKey = cacheDirectoryOverride;
    final cached = _cacheDir;
    if (cached != null && _cacheDirOverrideKey == overrideKey) return cached;

    final base = overrideKey != null
        ? Directory(overrideKey)
        : await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/flags');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    _cacheDirOverrideKey = overrideKey;
    return dir;
  }

  void _remember(String emoji, Uint8List bytes) {
    if (_memory.length >= _memoryEntries) {
      final oldest = _memoryOrder.removeAt(0);
      _memory.remove(oldest);
    }
    _memory[emoji] = bytes;
    _memoryOrder.remove(emoji);
    _memoryOrder.add(emoji);
  }

  /// Synchronously returns an already available image, or null.
  Uint8List? peek(String emoji) {
    final bytes = _memory[emoji];
    if (bytes != null) {
      _memoryOrder.remove(emoji);
      _memoryOrder.add(emoji);
    }
    return bytes;
  }

  /// Resolves a flag image, preferring memory, then disk, then the network.
  /// Returns null when the emoji has no image or the network is unavailable;
  /// callers render a text fallback in that case.
  Future<Uint8List?> resolve(String emoji) async {
    if (emoji.isEmpty) return null;

    final cached = peek(emoji);
    if (cached != null) return cached;

    final pending = _inFlight[emoji];
    if (pending != null) return pending;

    final future = _load(emoji);
    _inFlight[emoji] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(emoji);
    }
  }

  Future<Uint8List?> _load(String emoji) async {
    final file = File('${(await _directory()).path}/${_fileNameFor(emoji)}');

    try {
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          _remember(emoji, bytes);
          return bytes;
        }
      }
    } on FileSystemException {
      // A broken cache entry is not worth failing over; fall through to network.
    }

    if (_active >= _maxConcurrent) return null;
    _active++;
    try {
      final bytes = await _download(emoji);
      if (bytes == null) return null;
      _remember(emoji, bytes);
      try {
        await file.writeAsBytes(bytes, flush: false);
      } on FileSystemException {
        // Cache write failures are non-fatal: the image is already in memory.
      }
      return bytes;
    } finally {
      _active--;
    }
  }

  Future<Uint8List?> _download(String emoji) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = baseUri.replace(path: '/$emoji');
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'image/png');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = await consolidateHttpClientResponseBytes(response);
      return bytes.isEmpty ? null : bytes;
    } on SocketException {
      return null;
    } on HttpException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Empties the disk cache. Exposed for a "clear cache" action in settings.
  Future<void> clearDiskCache() async {
    _memory.clear();
    _memoryOrder.clear();
    try {
      final dir = await _directory();
      if (await dir.exists()) await dir.delete(recursive: true);
      _cacheDir = null;
      _cacheDirOverrideKey = null;
    } on FileSystemException {
      // Nothing useful to do; the next resolve will recreate the directory.
    }
  }
}

/// Renders a language flag through [FlagCache].
///
/// Keeps its size reserved while loading so scrolling never shifts layout, and
/// falls back to the emoji as text when the image cannot be fetched.
class LanguageFlag extends StatefulWidget {
  final String emoji;
  final double size;
  final BorderRadius? borderRadius;

  const LanguageFlag({
    super.key,
    required this.emoji,
    this.size = 20,
    this.borderRadius,
  });

  @override
  State<LanguageFlag> createState() => _LanguageFlagState();
}

class _LanguageFlagState extends State<LanguageFlag> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _bytes = FlagCache.instance.peek(widget.emoji);
    if (_bytes == null) _resolve();
  }

  @override
  void didUpdateWidget(LanguageFlag oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _failed = false;
      _bytes = FlagCache.instance.peek(widget.emoji);
      if (_bytes == null) _resolve();
    }
  }

  Future<void> _resolve() async {
    final bytes = await FlagCache.instance.resolve(widget.emoji);
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _failed = bytes == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final radius =
        widget.borderRadius ?? BorderRadius.circular(widget.size * 0.18);
    final bytes = _bytes;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: ClipRRect(
        borderRadius: radius,
        child: bytes != null
            ? Image.memory(
                bytes,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              )
            : _failed
                // Network and cache both missed: show the glyph rather than a
                // grey box, so the row still names its language.
                ? Center(
                    child: Text(
                      widget.emoji,
                      style: TextStyle(fontSize: widget.size * 0.8),
                    ),
                  )
                : const SizedBox.expand(),
      ),
    );
  }
}
