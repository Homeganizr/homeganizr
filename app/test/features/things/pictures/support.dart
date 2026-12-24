import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:homeganizr/shell/shell.dart';
import 'package:mocktail/mocktail.dart';

/// One white dot.
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

/// A device that offers the files that the test gives it.
class FakePictureDevice implements PictureDevice {
  FakePictureDevice({this.hasCamera = false});

  @override
  final bool hasCamera;
  OfferedFile? next;
  final opened = <String>[];
  bool asks = false;

  @override
  Future<OfferedFile?> choose({required bool camera}) async {
    opened.add(camera ? 'camera' : 'file');
    return next;
  }

  @override
  void askBeforeLeaving(bool ask) => asks = ask;
}

/// A file that notes whether it was read.
OfferedFile offered({String name = 'shed.png', String type = 'image/png', int? size, List<String>? reads}) =>
    OfferedFile(
      name: name,
      type: type,
      size: size ?? png.length,
      read: () async {
        reads?.add(name);
        return png;
      },
    );

/// The app with one screen in the frame, at "/part".
Override onlyScreen(WidgetBuilder part) => routerProvider.overrideWith(
  (ref) => GoRouter(
    initialLocation: '/part',
    routes: [screenRoute('/part', (context, _) => ShellPage(child: Builder(builder: part)))],
  ),
);

class _Client extends Mock implements HttpClient {}

class _Request extends Mock implements HttpClientRequest {}

class _Answer extends Mock implements HttpClientResponse {}

/// Answers every picture with [png], and notes its address in [asked].
HttpClient pictureServer(List<Uri> asked) {
  registerFallbackValue(Uri());
  final client = _Client();
  when(() => client.getUrl(any())).thenAnswer((call) async {
    asked.add(call.positionalArguments.first as Uri);
    final request = _Request();
    final answer = _Answer();
    when(() => answer.statusCode).thenReturn(200);
    when(() => answer.contentLength).thenReturn(png.length);
    when(() => answer.compressionState).thenReturn(HttpClientResponseCompressionState.notCompressed);
    when(
      () => answer.listen(
        any(),
        onDone: any(named: 'onDone'),
        onError: any(named: 'onError'),
        cancelOnError: any(named: 'cancelOnError'),
      ),
    ).thenAnswer(
      (listen) => Stream<List<int>>.value(Uint8List.fromList(png)).listen(
        listen.positionalArguments.first as void Function(List<int>)?,
        onDone: listen.namedArguments[#onDone] as void Function()?,
      ),
    );
    when(request.close).thenAnswer((_) async => answer);
    return request;
  });
  return client;
}
