import 'package:flutter/widgets.dart';

/// Not on `inactive`: that is a glance at the control center, or a call that comes in.
void Function() watchWindow(void Function() gone) => AppLifecycleListener(onHide: gone, onDetach: gone).dispose;

const stopsInBackground = true;

/// An app on a phone is no page: its shop brings the new version.
const canReload = false;

bool reload() => false;

bool open(String path) => false;

/// The app has nothing that opens an address outside itself.
const canOpenTab = false;

bool openTab(String url) => false;
