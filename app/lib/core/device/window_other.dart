import 'package:flutter/widgets.dart';

void Function() watchWindow(void Function() gone) => AppLifecycleListener(onHide: gone, onDetach: gone).dispose;

/// An app on a phone is no page: its shop brings the new version.
const canReload = false;

bool reload() => false;

bool open(String path) => false;
