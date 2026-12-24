import 'package:flutter/widgets.dart';

void Function() watchPageLeaving(void Function() leaving) {
  final listener = AppLifecycleListener(onHide: leaving);
  return listener.dispose;
}
