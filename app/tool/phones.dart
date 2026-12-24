// Finds what this computer misses to build the app for a phone, and says it. It installs nothing.
//
// The app:ios and app:android tasks run it first: `dart run tool/phones.dart ios` or `android`, in app/.
import 'dart:io';

/// What the check reads of the computer. The tests give their own.
typedef Computer = ({
  /// `macos`, `linux` or `windows`.
  String system,
  Map<String, String> environment,

  /// Whether a file or a folder is there.
  bool Function(String path) exists,

  /// The output of a command, or null when it is missing or fails.
  String? Function(String command, List<String> arguments) run,
});

void main(List<String> arguments) {
  final Computer here = (
    system: Platform.operatingSystem,
    environment: Platform.environment,
    exists: (path) => FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound,
    run: (command, arguments) {
      try {
        final result = Process.runSync(command, arguments);
        return result.exitCode == 0 ? '${result.stdout}' : null;
      } on ProcessException {
        return null;
      }
    },
  );
  final missing = switch (arguments) {
    ['ios'] => missingForIos(here),
    ['android'] => missingForAndroid(here),
    _ => ['Say which phone: dart run tool/phones.dart ios, or android.'],
  };
  if (missing.isEmpty) return;
  stderr.writeln('This computer cannot build the app yet:');
  missing.map((line) => '- $line').forEach(stderr.writeln);
  exitCode = 1;
}

/// One sentence for each thing that a build for iPhone and iPad misses.
List<String> missingForIos(Computer computer) {
  if (computer.system != 'macos') return ['Apple lets only a Mac build an app for iPhone and iPad.'];

  final tools = computer.run('xcode-select', ['-p'])?.trim() ?? '';
  if (!tools.contains('.app/')) {
    return [
      computer.exists('/Applications/Xcode.app')
          ? 'Xcode is here, but the command line tools are in use: '
                'run "sudo xcode-select -s /Applications/Xcode.app/Contents/Developer".'
          : 'Xcode is missing${tools.isEmpty ? '' : ' (only its command line tools are here)'}: '
                'get it from the App Store.',
    ];
  }
  if (computer.run('xcodebuild', ['-license', 'check']) == null) {
    return ['The license of Xcode is not accepted: run "sudo xcodebuild -license".'];
  }
  return const [];
}

/// One sentence for each thing that a build for Android misses.
List<String> missingForAndroid(Computer computer) {
  final sdk = _androidSdk(computer);
  final license = '$sdk/licenses/android-sdk-license';
  return [
    if (sdk == null)
      'The Android SDK is missing: get it with Android Studio, or set ANDROID_HOME to its folder.'
    else if (!computer.exists('$sdk/platform-tools') && !computer.exists('$sdk/licenses'))
      'There is no Android SDK in $sdk: correct ANDROID_HOME, or get the SDK with Android Studio.'
    else if (!computer.exists(license))
      'The license of the Android SDK is not accepted: install the SDK in Android Studio, '
          'or run "flutter doctor --android-licenses".',
    if (!_hasJava(computer)) 'Java is missing: Android Studio brings one, or set JAVA_HOME to the folder of a JDK.',
  ];
}

/// The folder that Flutter takes: the two variables first, then the folder where Android Studio puts the SDK.
String? _androidSdk(Computer computer) {
  final environment = computer.environment;
  final named = [
    environment['ANDROID_HOME'],
    environment['ANDROID_SDK_ROOT'],
  ].nonNulls.where((folder) => folder.isNotEmpty).firstOrNull;
  if (named != null) return named;
  final usual = switch (computer.system) {
    'macos' => '${environment['HOME']}/Library/Android/sdk',
    'windows' => '${environment['LOCALAPPDATA']}/Android/sdk',
    _ => '${environment['HOME']}/Android/Sdk',
  };
  return computer.exists(usual) ? usual : null;
}

bool _hasJava(Computer computer) {
  final environment = computer.environment;
  final home = environment['JAVA_HOME'] ?? '';
  final end = computer.system == 'windows' ? '.exe' : '';
  return [
        if (home.isNotEmpty) '$home/bin/java$end',
        if (computer.system == 'macos')
          for (final folder in ['', environment['HOME'] ?? ''])
            '$folder/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java',
        if (computer.system == 'windows') '${environment['PROGRAMFILES']}/Android/Android Studio/jbr/bin/java.exe',
        if (computer.system == 'linux')
          for (final folder in [
            '/opt/android-studio',
            '/usr/local/android-studio',
            '${environment['HOME']}/android-studio',
          ])
            '$folder/jbr/bin/java',
      ].any(computer.exists) ||
      // Not only whether it is there: macOS has a `java` that says that Java is missing.
      computer.run('java', ['-version']) != null;
}
