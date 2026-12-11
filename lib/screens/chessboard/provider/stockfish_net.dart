import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

/// Stockfish 19's network, which multistockfish does not compile into the
/// engine: the engine is told where the file is (`EvalFile`).
///
/// Stockfish ends the whole process when it searches without having loaded
/// the net it was told to use (`Network::verify`, a `std::exit`). So the
/// engine is only ever handed a file this class has checked: its exact
/// length, and for a copy also its SHA-256. With no such file the engine is
/// not started, and the board shows server evals only.
///
/// - iOS keeps Flutter assets as plain files in the signed app, so the
///   bundled asset is read where it lies.
/// - Android keeps assets inside the APK, so it is copied once to
///   application support (`stockfish/`), checked, and reused from then on.
abstract final class StockfishNet {
  /// Must stay the default net of the bundled engine (`EvalFileDefaultName`,
  /// multistockfish's `Stockfish.latestNNUE`).
  static const String fileName = 'nn-1a298aa575a0.nnue';
  static const String assetKey = 'assets/engine/$fileName';
  static const int byteLength = 98511183;
  static const String sha256Hex =
      '1a298aa575a085434d29027978dc36867fe9c5bcea9376654b7a8eba1e52dfc2';

  static Future<String?>? _resolving;
  static String? _known;

  /// Path of a checked copy of the net, or null when there is none.
  ///
  /// Safe to call before every engine start: once found, a path costs one
  /// `stat`. A failure is not remembered, so the next call tries again.
  static Future<String?> path() async {
    final known = _known;
    if (known != null && await _hasExpectedLength(known)) return known;
    _known = null;
    final resolving = _resolving ??= _resolve().whenComplete(
      () => _resolving = null,
    );
    final resolved = await resolving;
    _known = resolved;
    return resolved;
  }

  /// Starts [path] without waiting for it, so that Android's one-time copy is
  /// done before the reader first opens a board.
  static void prepare() => unawaited(path());

  static Future<String?> _resolve() async {
    try {
      final bundled = _bundledPath();
      if (bundled != null &&
          engineAcceptsPath(bundled) &&
          await _hasExpectedLength(bundled)) {
        return bundled;
      }
      return await _copiedPath();
    } catch (error) {
      debugPrint('⚠️ STOCKFISH NET: no usable net: $error');
      return null;
    }
  }

  static String? _bundledPath() {
    if (!Platform.isIOS) return null;
    final app = File(Platform.resolvedExecutable).parent.path;
    return '$app/Frameworks/App.framework/flutter_assets/$assetKey';
  }

  static Future<String?> _copiedPath() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/stockfish');
    final file = File('${dir.path}/$fileName');
    if (!engineAcceptsPath(file.path)) {
      throw StateError('the engine cannot be given ${file.path}');
    }
    final verified = File('${file.path}.verified');
    if (await verified.exists() && await _hasExpectedLength(file.path)) {
      return file.path;
    }

    final startedAt = DateTime.now();
    await dir.create(recursive: true);
    if (await verified.exists()) await verified.delete();
    final part = File('${file.path}.part');
    await _writeAsset(part);
    final partPath = part.path;
    final digest = await Isolate.run(() => _sha256OfFile(partPath));
    if (digest != sha256Hex) {
      await part.delete();
      throw StateError('the copied net does not match ($digest)');
    }
    await part.rename(file.path);
    await verified.writeAsString(sha256Hex, flush: true);
    await _removeOtherNets(dir);
    debugPrint(
      '✅ STOCKFISH NET: copied and checked in '
      '${DateTime.now().difference(startedAt).inMilliseconds}ms',
    );
    return file.path;
  }

  /// Writes the bundled asset to [target] a few megabytes at a time, so the
  /// write never holds a second full copy of the net in memory.
  static Future<void> _writeAsset(File target) async {
    final data = await rootBundle.load(assetKey);
    if (data.lengthInBytes != byteLength) {
      throw StateError('the bundled net is ${data.lengthInBytes} bytes');
    }
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final sink = await target.open(mode: FileMode.write);
    try {
      const chunk = 4 << 20;
      for (var start = 0; start < bytes.length; start += chunk) {
        final end = start + chunk < bytes.length ? start + chunk : bytes.length;
        await sink.writeFrom(bytes, start, end);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// Leftovers of an earlier net or an interrupted copy.
  static Future<void> _removeOtherNets(Directory dir) async {
    try {
      await for (final entry in dir.list()) {
        final name = entry.uri.pathSegments.last;
        if (name == fileName || name == '$fileName.verified') continue;
        if (entry is File) await entry.delete();
      }
    } catch (_) {}
  }

  static Future<bool> _hasExpectedLength(String path) async {
    try {
      final stat = await FileStat.stat(path);
      return stat.type == FileSystemEntityType.file && stat.size == byteLength;
    } catch (_) {
      return false;
    }
  }

  /// Stockfish reads `setoption name EvalFile value <path>` as words joined
  /// by single spaces (`OptionsMap::setoption`), so a path is only passed on
  /// when that reading gives it back unchanged.
  @visibleForTesting
  static bool engineAcceptsPath(String path) =>
      path.isNotEmpty &&
      path.trim() == path &&
      path.split(RegExp(r'\s+')).join(' ') == path;
}

Future<String> _sha256OfFile(String path) async =>
    (await sha256.bind(File(path).openRead()).first).toString();
