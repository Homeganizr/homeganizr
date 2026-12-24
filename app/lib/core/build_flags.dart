import 'package:flutter/foundation.dart';

/// Set with `--dart-define=COMPONENT_SHEET=true`: the app opens on the component sheet, with no server and no sign-in.
const opensOnComponentSheet = bool.fromEnvironment('COMPONENT_SHEET');

/// Whether the build contains the component sheet. Both parts are constants, so a release build without the flag drops
/// the sheet's code.
const hasComponentSheet = kDebugMode || opensOnComponentSheet;
