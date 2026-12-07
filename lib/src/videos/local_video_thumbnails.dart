import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class LocalVideoThumbnails {
  static const _maxDimension = 320;
  static const _decodeTimeout = Duration(seconds: 10);

  Future<void> _tail = Future<void>.value();
  final _inFlight = <String, Future<Uint8List?>>{};
  Player? _player;
  bool _disposed = false;

  Future<Uint8List?> load(
    String path, {
    required int modified,
    required int size,
  }) {
    final androidDocument = Platform.isAndroid && path.startsWith('content://');
    if (_disposed || (!androidDocument && !p.isAbsolute(path))) {
      return Future.value();
    }
    final key = '$path\u0000$modified\u0000$size';
    return _inFlight.putIfAbsent(key, () {
      final result = _tail.then((_) => _load(path, key));
      _tail = result.then((_) => _inFlight.remove(key));
      return result;
    });
  }

  Future<Uint8List?> _load(String path, String key) async {
    if (_disposed) return null;
    try {
      final temp = await getTemporaryDirectory();
      final cache = await Directory(
        p.join(temp.path, 'iroru-video-thumbnails'),
      ).create(recursive: true);
      final digest = sha256.convert(utf8.encode(key));
      final cached = File(p.join(cache.path, '$digest.jpg'));
      if (await cached.exists()) return await cached.readAsBytes();
      if (_disposed) return null;

      final player = _player ??= Player(
        configuration: const PlayerConfiguration(
          muted: true,
          libass: false,
          protocolWhitelist: ['file', 'fd'],
        ),
      );
      final native = player.platform;
      if (native is! NativePlayer) return null;
      final output = await temp.createTemp('iroru-video-frame-');
      try {
        final frame = await _readFrame(player, native, path, output);
        if (_disposed || frame == null) return null;
        final thumbnail = await compute(_resize, frame);
        if (thumbnail != null && !_disposed) {
          final staged = await File(
            p.join(output.path, 'thumbnail.jpg'),
          ).writeAsBytes(thumbnail);
          await staged.rename(cached.path);
        }
        return thumbnail;
      } finally {
        try {
          await player.stop().timeout(_decodeTimeout);
        } finally {
          await output.delete(recursive: true);
        }
      }
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readFrame(
    Player player,
    NativePlayer native,
    String path,
    Directory output,
  ) async {
    for (final option in {
      'vo': 'image',
      'ao': 'null',
      'aid': 'no',
      'vid': 'auto',
      'sid': 'no',
      'hwdec': 'no',
      'autoload-files': 'no',
      'cover-art-auto': 'no',
      'load-unsafe-playlists': 'no',
      'vo-image-format': 'jpg',
      'vo-image-outdir': output.path,
      'frames': '1',
      'start': '30%',
    }.entries) {
      await native.setProperty(option.key, option.value);
    }

    var failed = false;
    final errors = native.stream.error.listen((_) => failed = true);
    try {
      await player.open(Media(path)).timeout(_decodeTimeout);
      final file = File(p.join(output.path, '00000001.jpg'));
      final timer = Stopwatch()..start();
      while (!_disposed && !failed && timer.elapsed < _decodeTimeout) {
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.length > 2 &&
              bytes[bytes.length - 2] == 255 &&
              bytes.last == 217) {
            return bytes;
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      return null;
    } finally {
      await errors.cancel();
    }
  }

  static Uint8List? _resize(Uint8List bytes) {
    final frame = image.decodeJpg(bytes);
    if (frame == null) return null;
    if (frame.width <= _maxDimension && frame.height <= _maxDimension) {
      return bytes;
    }
    final scaled = image.copyResize(
      frame,
      width: frame.width >= frame.height ? _maxDimension : null,
      height: frame.height > frame.width ? _maxDimension : null,
      interpolation: image.Interpolation.average,
    );
    return image.encodeJpg(scaled, quality: 82);
  }

  void dispose() {
    _disposed = true;
    unawaited(
      _tail.then((_) async {
        try {
          await _player?.dispose();
        } catch (_) {}
      }),
    );
  }
}
