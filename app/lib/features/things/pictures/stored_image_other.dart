import 'dart:async';
import 'dart:ui' show Codec, ImmutableBuffer;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_epoch.dart';

ImageProvider storedImage(WidgetRef ref, String path, {required String size}) {
  // Another session needs another key. The epoch has the number a moment earlier.
  ref.watch(sessionNumberProvider);
  final epoch = ref.read(sessionEpochProvider);
  return SessionImage(path, size: size, session: epoch.number, epoch: epoch, dio: ref.read(dioProvider));
}

/// A picture that the app's own client fetches: it knows the session and the server, and follows no redirect. The bytes
/// are in memory only.
///
/// The session is a part of the key. So a picture whose bytes come after the end of its session is never shown in the
/// next one, even when it is the same picture.
@immutable
class SessionImage extends ImageProvider<SessionImage> {
  const SessionImage(this.path, {required this.size, required this.session, required this.epoch, required this.dio});

  final String path;
  final String size;
  final int session;
  final SessionEpoch epoch;
  final Dio dio;

  @override
  Future<SessionImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(SessionImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<Codec> _load(ImageDecoderCallback decode) async {
    try {
      _checkSession();
      final bytes = await fetchBytes(dio, '$path?size=$size');
      _checkSession();
      return await decode(await ImmutableBuffer.fromUint8List(bytes));
    } on Object {
      // The next one who asks tries again. The cache gets to know the picture only after this call.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  void _checkSession() {
    if (epoch.number != session) throw StateError('The session of this picture is over.');
  }

  @override
  bool operator ==(Object other) =>
      other is SessionImage && other.path == path && other.size == size && other.session == session;

  @override
  int get hashCode => Object.hash(path, size, session);
}
