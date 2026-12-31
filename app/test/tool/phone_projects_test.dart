import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/reminders/reminder.dart';
import 'package:homeganizr/design/tokens.dart';

String _android(String path) => File('android/app/src/main/$path').readAsStringSync();
String _ios(String path) => File('ios/$path').readAsStringSync();

void main() {
  test('nothing of the app goes into a backup or to another device of Android', () {
    final manifest = _android('AndroidManifest.xml');
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));

    final rules = _android('res/xml/data_extraction_rules.xml');
    final sections = [
      _android('res/xml/backup_rules.xml'),
      for (final name in ['cloud-backup', 'device-transfer']) rules.split('<$name>')[1].split('</$name>')[0],
    ];
    for (final section in sections) {
      expect(section, isNot(contains('<include')));
      for (final place in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(section, contains('<exclude domain="$place" path="." />'));
        if (place != 'external') expect(section, contains('<exclude domain="device_$place" path="." />'));
      }
    }
  });

  test('Android gets the internet, the camera and what notifications need, and gives back what a package adds', () {
    final manifest = _android('AndroidManifest.xml');
    final asked = RegExp(r'<uses-permission android:name="android\.permission\.(\w+)"( tools:node="remove")?');
    expect(
      {for (final match in asked.allMatches(manifest)) match[1]!: match[2] == null},
      {
        'INTERNET': true,
        'CAMERA': true,
        'POST_NOTIFICATIONS': true,
        'RECEIVE_BOOT_COMPLETED': true,
        'VIBRATE': true,
        'WAKE_LOCK': true,
        'ACCESS_NETWORK_STATE': true,
        'FOREGROUND_SERVICE': false,
        'FOREGROUND_SERVICE_SHORT_SERVICE': false,
        'RECORD_AUDIO': false,
        'WRITE_EXTERNAL_STORAGE': false,
        'READ_EXTERNAL_STORAGE': false,
      },
    );
    expect(manifest, isNot(contains('android:required="true"')));
    expect(manifest, contains('android:usesCleartextTraffic="false"'));
  });

  test('only an address for codes is opened in another app', () {
    final android = _android('kotlin/com/usehomeganizr/app/MainActivity.kt');
    expect(android, contains('if (uri.scheme != "otpauth") return false'));
    expect(_ios('Runner/AppDelegate.swift'), contains('address.scheme == "otpauth"'));
  });

  test('after a restart of an Android phone, a notification whose time has passed is dropped, not shown', () {
    final manifest = _android('AndroidManifest.xml');
    expect(manifest, contains('android:name=".RemindersBootReceiver"'));
    expect(manifest, isNot(contains('ScheduledNotificationBootReceiver')));
    // It reads the moment and the address from the first two lines of what `markOf` writes.
    final at = DateTime.utc(2026, 12, 2);
    final mark = markOf(Reminder(id: 1, at: at, channel: '', title: 't', body: 'b', opens: '/now'));
    expect(mark.split('\n').take(2), ['${at.millisecondsSinceEpoch}', '/now']);
  });

  test('a release for Android keeps the icon of the notifications, which only the Dart code names', () {
    expect(_android('res/raw/keep.xml'), contains('tools:keep="@drawable/ic_notification"'));
    expect(File('android/app/src/main/res/drawable/ic_notification.xml').existsSync(), isTrue);
    expect(File('lib/core/reminders/reminders_other.dart').readAsStringSync(), contains("'ic_notification'"));
  });

  test('iOS explains the camera, the photos and the local network, and nothing else, in the three languages', () {
    const keys = {'NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription', 'NSLocalNetworkUsageDescription'};
    final info = _ios('Runner/Info.plist');
    expect({for (final match in RegExp(r'<key>(NS\w+UsageDescription)</key>').allMatches(info)) match[1]}, keys);

    final seen = <String>{};
    for (final language in ['en', 'fr', 'es']) {
      expect(info, contains('<string>$language</string>'));
      final texts = {
        for (final match in RegExp(
          r'^"(\w+)" = "([^"]+)";$',
          multiLine: true,
        ).allMatches(_ios('Runner/$language.lproj/InfoPlist.strings')))
          match[1]!: match[2]!,
      };
      expect(texts.keys.toSet(), keys);
      seen.addAll(texts.values);
      if (language == 'en') {
        expect(texts.values, everyElement(predicate((text) => info.contains('<string>$text</string>'))));
      }
      expect(_ios('Runner.xcodeproj/project.pbxproj'), contains('path = $language.lproj/InfoPlist.strings'));
    }
    expect(seen, hasLength(9));
  });

  test('iOS wakes the app for its own refresh alone, and nothing asks for pushes', () {
    final info = _ios('Runner/Info.plist');
    List<String> listed(String key) => [
      for (final match in RegExp(
        '<string>(.+)</string>',
      ).allMatches(info.split('<key>$key</key>')[1].split('</array>')[0]))
        match[1]!,
    ];
    const refresh = 'com.usehomeganizr.app.reminders';
    expect(listed('UIBackgroundModes'), ['fetch']);
    expect(listed('BGTaskSchedulerPermittedIdentifiers'), [refresh]);
    expect(_ios('Runner/AppDelegate.swift'), contains('"$refresh"'));
    expect(File('lib/core/reminders/reminders_other.dart').readAsStringSync(), contains("'$refresh'"));

    for (final file in Directory('ios/Runner').listSync().whereType<File>()) {
      if (file.path.endsWith('.entitlements')) expect(file.readAsStringSync(), isNot(contains('aps-environment')));
    }
    expect(File('pubspec.lock').readAsStringSync(), isNot(contains('firebase')));
  });

  test('the iOS project names no team', () {
    expect(_ios('Runner.xcodeproj/project.pbxproj'), isNot(contains('DEVELOPMENT_TEAM')));
  });

  test('a person can sign the iOS app under an identifier of their own, without a change to the project', () {
    final identifiers = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = (.+);')
        .allMatches(_ios('Runner.xcodeproj/project.pbxproj'))
        .map((match) => match[1]!)
        .where((identifier) => !identifier.endsWith('RunnerTests'));
    expect(identifiers, hasLength(3));
    expect(identifiers, everyElement(r'"$(HOMEGANIZR_IOS_BUNDLE_ID:default=com.usehomeganizr.app)"'));
  });

  test('both systems have the one identifier of the app', () {
    const identifier = 'com.usehomeganizr.app';
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('namespace = "$identifier"'));
    expect(gradle, contains('applicationId = "$identifier"'));
    expect(_android('kotlin/com/usehomeganizr/app/MainActivity.kt'), startsWith('package $identifier\n'));
    expect(
      RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = .*RunnerTests;')
          .allMatches(_ios('Runner.xcodeproj/project.pbxproj'))
          .map((match) => match[0]),
      everyElement('PRODUCT_BUNDLE_IDENTIFIER = $identifier.RunnerTests;'),
    );
  });

  test('git ignores the keys that sign a release', () {
    final ignored = File('android/.gitignore').readAsLinesSync();
    expect(ignored, containsAll(['key.properties', '**/*.keystore', '**/*.jks']));
  });

  test('the launch screens have the colour of the page, so nothing flashes', () {
    final page = const ArcadeColors().surfacePage;
    final hex = '#${(page.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    expect(_android('res/values/colors.xml'), contains('<color name="surface_page">$hex</color>'));
    expect(_android('res/drawable/launch_background.xml'), contains('@color/surface_page'));
    expect(_android('res/values/styles.xml'), contains('"android:windowBackground">@color/surface_page'));
    expect(
      _android('res/values-v31/styles.xml'),
      contains('"android:windowSplashScreenBackground">@color/surface_page'),
    );

    for (final screen in ['LaunchScreen', 'Main']) {
      final colour = RegExp(r'key="backgroundColor" red="([\d.]+)" green="([\d.]+)" blue="([\d.]+)"')
          .firstMatch(_ios('Runner/Base.lproj/$screen.storyboard'))!;
      expect(double.parse(colour[1]!), closeTo(page.r, 0.001), reason: screen);
      expect(double.parse(colour[2]!), closeTo(page.g, 0.001), reason: screen);
      expect(double.parse(colour[3]!), closeTo(page.b, 0.001), reason: screen);
    }
  });
}
