import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/device/start_other.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  test(
    'the first start forgets what the Keychain kept from an earlier installation, and the next one keeps it',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      FlutterSecureStorage.setMockInitialValues({
        'homeganizr.server': '{"origin":"https://old.example","session":"a1"}',
      });

      // The time zone has no plugin here: a part that fails does not stop the start.
      final first = ProviderContainer.test(overrides: await readDevice());
      expect(first.read(serverOriginProvider), isNull);
      expect(await const PhoneVault().read(), isNull);
      expect(await SharedPreferencesAsync().getString('homeganizr.installed'), isNotNull);

      final record = first.read(serverRecordProvider)..moveTo('https://home.example.org');
      expect(first.read(serverOriginProvider), 'https://home.example.org');
      await record.written;
      final second = ProviderContainer.test(overrides: await readDevice());
      expect(second.read(serverOriginProvider), 'https://home.example.org');
    },
  );

  test('the version comes from the installed app, and one that is no plain version is not told', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
    for (final (installed, told) in [('1.2.3', '1.2.3'), ('1.2.3-beta', null), ('', null)]) {
      PackageInfo.setMockInitialValues(
        appName: 'Homeganizr',
        packageName: 'app',
        version: installed,
        buildNumber: '2612251200',
        buildSignature: '',
      );
      final container = ProviderContainer.test(overrides: await readDevice());
      expect(container.read(appVersionProvider), told, reason: installed);
    }
  });
}
