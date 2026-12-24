import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'picture_device.dart';
import 'pictures.dart';

PictureDevice createPictureDevice() => _Browser();

class _Browser implements PictureDevice {
  web.HTMLInputElement? _open;

  @override
  bool get hasCamera => web.window.matchMedia('(pointer: coarse)').matches;

  @override
  Future<OfferedFile?> choose({required bool camera}) {
    // One that was closed without a word, by a browser that does not tell.
    _open?.remove();
    final input = _open = web.HTMLInputElement()
      ..type = 'file'
      // The three types by name: a phone then changes its own format into one of them.
      ..accept = pictureTypes.join(',')
      ..hidden = true.toJS;
    input.setAttribute('data-picture', camera ? 'camera' : 'file');
    if (camera) input.setAttribute('capture', 'environment');
    final chosen = Completer<OfferedFile?>();
    void end(OfferedFile? file) {
      input.remove();
      if (!chosen.isCompleted) chosen.complete(file);
    }

    input
      ..addEventListener(
        'change',
        ((web.Event _) {
          final file = input.files?.item(0);
          end(
            file == null
                ? null
                : OfferedFile(
                    name: file.name,
                    type: file.type,
                    size: file.size,
                    read: () async => (await file.arrayBuffer().toDart).toDart.asUint8List(),
                  ),
          );
        }).toJS,
      )
      ..addEventListener('cancel', ((web.Event _) => end(null)).toJS);
    // Safari forgets an input that is not in the page.
    web.document.body!.append(input);
    input.click();
    return chosen.future;
  }

  late final JSFunction _ask = ((web.BeforeUnloadEvent event) {
    event
      ..preventDefault()
      // What older browsers look at.
      ..returnValue = 'true';
  }).toJS;

  @override
  void askBeforeLeaving(bool ask) =>
      ask ? web.window.addEventListener('beforeunload', _ask) : web.window.removeEventListener('beforeunload', _ask);
}
