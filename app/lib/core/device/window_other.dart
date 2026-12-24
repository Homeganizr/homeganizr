import 'package:flutter/widgets.dart';

void Function() watchWindow(void Function() gone) => AppLifecycleListener(onHide: gone, onDetach: gone).dispose;

bool reload() => false;

bool open(String path) => false;
