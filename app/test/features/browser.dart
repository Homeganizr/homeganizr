import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/support.dart';

/// Stands in for the history of the browser. Make it before `openApp`.
class FakeBrowser {
  FakeBrowser(this._core) {
    final messenger = _core.tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      if (call.method != 'routeInformationUpdated') return null;
      final told = call.arguments as Map<Object?, Object?>;
      final entry = (address: told['uri']! as String, state: told['state']);
      if (told['replace'] == true && _entries.isNotEmpty) {
        _entries[_at] = entry;
      } else {
        if (_entries.isNotEmpty) _entries.removeRange(_at + 1, _entries.length);
        _entries.add(entry);
        _at = _entries.length - 1;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.navigation, null));
  }

  final Core _core;
  final _entries = <({String address, Object? state})>[];
  int _at = 0;

  /// The addresses up to the one that is open: what Back goes through.
  List<String> get addresses => [for (final entry in _entries.take(_at + 1)) entry.address];
  String get address => _entries[_at].address;

  /// The browser's own Back.
  Future<void> back() async {
    _at -= 1;
    final (:address, :state) = _entries[_at];
    await _core.tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      const JSONMethodCodec().encodeMethodCall(
        MethodCall('pushRouteInformation', {'location': address, 'state': state}),
      ),
      (_) {},
    );
    await _core.wait();
  }
}
