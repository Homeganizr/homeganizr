// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'devices_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The member's own devices, in the server's order: this one first. "Last used" moves without a live event, so the list
/// is also read each time the window comes back to the front.

@ProviderFor(MyDevices)
final myDevicesProvider = MyDevicesProvider._();

/// The member's own devices, in the server's order: this one first. "Last used" moves without a live event, so the list
/// is also read each time the window comes back to the front.
final class MyDevicesProvider
    extends $NotifierProvider<MyDevices, Answer<List<Device>>> {
  /// The member's own devices, in the server's order: this one first. "Last used" moves without a live event, so the list
  /// is also read each time the window comes back to the front.
  MyDevicesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'myDevicesProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$myDevicesHash();

  @$internal
  @override
  MyDevices create() => MyDevices();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<List<Device>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<List<Device>>>(value),
    );
  }
}

String _$myDevicesHash() => r'274b4013cf54ee5117a777b6aee958deb515010c';

/// The member's own devices, in the server's order: this one first. "Last used" moves without a live event, so the list
/// is also read each time the window comes back to the front.

abstract class _$MyDevices extends $Notifier<Answer<List<Device>>> {
  Answer<List<Device>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<List<Device>>, Answer<List<Device>>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<List<Device>>, Answer<List<Device>>>,
              Answer<List<Device>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
