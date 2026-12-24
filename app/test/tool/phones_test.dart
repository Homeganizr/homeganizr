import 'package:flutter_test/flutter_test.dart';

import '../../tool/phones.dart';

const _usualSdk = '/Users/sam/Library/Android/sdk';
const _license = 'licenses/android-sdk-license';
const _studioJava = '/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java';

Computer _computer({
  String system = 'macos',
  Map<String, String> environment = const {},
  Set<String> files = const {},
  Map<String, String> commands = const {},
}) => (
  system: system,
  environment: {'HOME': '/Users/sam', ...environment},
  exists: files.contains,
  run: (command, arguments) => commands[[command, ...arguments].join(' ')],
);

void main() {
  group('a build for iPhone and iPad', () {
    test('needs a Mac', () {
      expect(missingForIos(_computer(system: 'linux')).single, contains('only a Mac'));
    });

    test('needs Xcode', () {
      expect(missingForIos(_computer()).single, startsWith('Xcode is missing: get it'));
    });

    test('needs more than the command line tools', () {
      const commands = {'xcode-select -p': '/Library/Developer/CommandLineTools\n'};
      expect(missingForIos(_computer(commands: commands)).single, contains('only its command line tools'));
      expect(
        missingForIos(_computer(commands: commands, files: {'/Applications/Xcode.app'})).single,
        contains('sudo xcode-select -s'),
      );
    });

    test('needs the license of Xcode', () {
      const commands = {'xcode-select -p': '/Applications/Xcode.app/Contents/Developer\n'};
      expect(missingForIos(_computer(commands: commands)).single, contains('license of Xcode is not accepted'));
      expect(missingForIos(_computer(commands: {...commands, 'xcodebuild -license check': ''})), isEmpty);
    });
  });

  group('a build for Android', () {
    test('finds the SDK and the Java of Android Studio in their usual folders', () {
      expect(
        missingForAndroid(_computer(files: {_usualSdk, '$_usualSdk/licenses', '$_usualSdk/$_license', _studioJava})),
        isEmpty,
      );
    });

    test('says that the SDK and Java are missing', () {
      expect(missingForAndroid(_computer()), [startsWith('The Android SDK is missing'), startsWith('Java is missing')]);
    });

    test('says that the license is not accepted', () {
      final computer = _computer(files: {_usualSdk, '$_usualSdk/platform-tools', _studioJava});
      expect(missingForAndroid(computer).single, startsWith('The license of the Android SDK is not accepted'));
    });

    for (final variable in ['ANDROID_HOME', 'ANDROID_SDK_ROOT']) {
      test('takes the folder of $variable, and says when no SDK is there', () {
        final environment = {variable: '/sdk', 'JAVA_HOME': '/jdk'};
        expect(
          missingForAndroid(
            _computer(
              system: 'linux',
              environment: environment,
              files: {'/sdk/licenses', '/sdk/$_license', '/jdk/bin/java'},
            ),
          ),
          isEmpty,
        );
        // As Flutter does: a wrong variable wins over the usual folder.
        expect(
          missingForAndroid(
            _computer(environment: environment, files: {_usualSdk, '$_usualSdk/$_license', '/jdk/bin/java'}),
          ).single,
          startsWith('There is no Android SDK in /sdk'),
        );
      });
    }

    test('takes a Java that runs', () {
      final computer = _computer(
        system: 'linux',
        files: {'/Users/sam/Android/Sdk', '/Users/sam/Android/Sdk/licenses', '/Users/sam/Android/Sdk/$_license'},
        commands: {'java -version': ''},
      );
      expect(missingForAndroid(computer), isEmpty);
    });
  });
}
