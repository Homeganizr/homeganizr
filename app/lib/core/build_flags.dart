import 'package:flutter/foundation.dart';

/// Set with `--dart-define=COMPONENT_SHEET=true`: the app opens on the component sheet, with no server and no sign-in.
const opensOnComponentSheet = bool.fromEnvironment('COMPONENT_SHEET');

/// Whether the build contains the component sheet. Both parts are constants, so a release build without the flag drops
/// the sheet's code.
const hasComponentSheet = kDebugMode || opensOnComponentSheet;

/// The version that this build was made from, such as "v1.2.0": `--dart-define=HOMEGANIZR_VERSION=…`. Without it the
/// build is no release, and nothing says that a new version is ready.
const buildVersion = String.fromEnvironment('HOMEGANIZR_VERSION', defaultValue: 'dev');
