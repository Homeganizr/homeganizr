import 'dart:convert';

import 'package:dio/dio.dart' show ResponseBody;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';
import 'package:homeganizr/core/routing/router.dart';
import 'package:homeganizr/core/routing/screen_route.dart';
import 'package:homeganizr/features/things/pictures/picture_device.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:homeganizr/shell/shell.dart';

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

  /// What [choose] throws.
  Object? problem;

  @override
  Future<OfferedFile?> choose({required bool camera}) async {
    opened.add(camera ? 'camera' : 'file');
    if (problem case final problem?) throw problem;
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

/// The server's answer with [png].
ResponseBody pictureAnswer([Object? _]) => ResponseBody.fromBytes(
  png,
  200,
  headers: {
    'content-type': ['image/png'],
  },
);
