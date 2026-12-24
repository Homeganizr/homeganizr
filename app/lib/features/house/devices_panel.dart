import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/l10n/l10n.dart';
import '../../design/design.dart';
import 'devices_query.dart';
import 'parts/day_label.dart';
import 'parts/keep_focus.dart';
import 'parts/list_read.dart';

/// What a device is called: "Firefox on Mac". When only one half is known it is that half ("Firefox", "A browser on
/// Mac"), and when neither is, "A browser".
String deviceName(AppLocalizations texts, Device device) {
  final browser = switch (device.browser) {
    BrowserFamily.firefox => texts.devicesBrowserFirefox,
    BrowserFamily.chrome => texts.devicesBrowserChrome,
    BrowserFamily.safari => texts.devicesBrowserSafari,
    BrowserFamily.edge => texts.devicesBrowserEdge,
    _ => null,
  };
  final system = switch (device.system) {
    SystemFamily.windows => texts.devicesSystemWindows,
    SystemFamily.mac => texts.devicesSystemMac,
    SystemFamily.linux => texts.devicesSystemLinux,
    SystemFamily.android => texts.devicesSystemAndroid,
    SystemFamily.ios => texts.devicesSystemIos,
    _ => null,
  };
  return switch ((browser, system)) {
    (final browser?, final system?) => texts.devicesNameBoth(browser: browser, system: system),
    (final browser?, null) => texts.devicesNameBrowserOnly(browser: browser),
    (null, final system?) => texts.devicesNameSystemOnly(system: system),
    (null, null) => texts.devicesNameUnknown,
  };
}

/// "Devices": where the member is signed in and which devices are remembered for them, in one list. Only their own.
/// Nothing here counts, compares or hints at tries and waits.
class DevicesPanel extends ConsumerStatefulWidget {
  const DevicesPanel({super.key, required this.number});

  final int number;

  @override
  ConsumerState<DevicesPanel> createState() => _DevicesPanelState();
}

class _DevicesPanelState extends ConsumerState<DevicesPanel> {
  final _place = FocusPlace.placeNode('devices');

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final answer = ref.watch(myDevicesProvider);
    return Panel(
      id: 'devices',
      number: widget.number,
      title: texts.devicesTitle,
      child: FocusPlace(
        node: _place,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListRead(
              id: 'devices',
              answer: answer,
              loading: texts.devicesLoading,
              failed: texts.devicesLoadFailed,
              retry: texts.devicesRetry,
              onRetry: ref.read(myDevicesProvider.notifier).tryAgain,
              place: _place,
              builder: (context, devices) => _DeviceList(devices),
            ),
            // It needs no list, so it is there while the list loads and when it could not be read.
            Padding(
              padding: const EdgeInsets.only(top: ArcadeSpace.s3, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ArcadeButton(
                  id: 'devices.sign-out-others',
                  label: texts.devicesSignOutOthersKey,
                  size: ButtonSize.sm,
                  // Not built yet: the question and the request.
                  onPressed: null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceList extends ConsumerWidget {
  const _DeviceList(this.devices);

  final List<Device> devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = context.l10n;
    final day = ref.watch(dayLabelProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ArcadeSpace.s4,
      children: [
        if (devices.isNotEmpty)
          RowList(
            children: [
              for (final device in devices)
                _DeviceRow(
                  key: ValueKey(device.id),
                  device: device,
                  name: deviceName(texts, device),
                  lastUsed: day.dayMonth(device.lastUsedAt),
                ),
            ],
          ),
        ArcadeText(texts.devicesNinety, style: context.type.bodyDim),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({super.key, required this.device, required this.name, required this.lastUsed});

  final Device device;
  final String name;

  /// "12 December"
  final String lastUsed;

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    return ArcadeRow(
      id: 'device.${device.id}',
      name: name,
      tags: [
        if (device.current) Tag(texts.devicesThisDevice, tint: TagTint.role),
        if (device.signedIn) Tag(texts.devicesSignedIn) else Tag(texts.devicesNotSignedIn, tint: TagTint.dim),
      ],
      lines: [texts.devicesLastUsed(date: DayLabel.together(lastUsed))],
      keys: [
        if (!device.current)
          ArcadeButton(
            id: 'device.${device.id}.remove',
            label: texts.devicesRemoveKey,
            // Two devices can have the same name. The day tells them apart.
            semanticLabel: texts.devicesRemoveName(name: name, date: lastUsed),
            variant: ButtonVariant.discard,
            size: ButtonSize.sm,
            // Not built yet: the question and the request.
            onPressed: null,
          ),
      ],
    );
  }
}
