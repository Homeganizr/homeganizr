import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/household/day_label.dart';
import '../../core/l10n/l10n.dart';
import '../../core/query/confirm_write.dart';
import '../../core/query/query.dart';
import '../../core/query/write.dart';
import '../../core/server/server_health.dart';
import '../../design/design.dart';
import '../../shell/demo_note.dart';
import '../../shell/list_read.dart';
import '../../shell/shell.dart';
import 'device_writes.dart';
import 'devices_query.dart';

/// What a device is called: "Firefox on Mac". When only one half is known it is that half ("Firefox", "A browser on
/// Mac"), and when neither is, "A browser".
String deviceName(AppLocalizations texts, Device device) {
  final browser = switch (device.browser) {
    BrowserFamily.firefox => texts.devicesBrowserFirefox,
    BrowserFamily.chrome => texts.devicesBrowserChrome,
    BrowserFamily.safari => texts.devicesBrowserSafari,
    BrowserFamily.edge => texts.devicesBrowserEdge,
    BrowserFamily.app => texts.devicesBrowserApp,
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

  /// The "Remove" keys, by device.
  final _nodes = <String, FocusNode>{};

  /// The device that the member last chose to remove. Its key can go while the dialog still has the keyboard.
  String? _removing;

  /// What the server said about the last request, when the dialog has closed.
  String? _note;
  bool _othersSignedOut = false;

  @override
  void dispose() {
    _place.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'remove $id'));

  /// The devices with a "Remove" key, in their order.
  static List<String> _others(List<Device>? devices) => [
    for (final device in devices ?? const <Device>[])
      if (!device.current) device.id,
  ];

  /// The key after that of [id], or else before it. The panel when there is none.
  FocusNode _nextTo(String id, List<String> was, List<String> now) {
    final next = neighboursOf(was, id).where(now.contains).firstOrNull;
    return next == null ? _place : _node(next);
  }

  void _onDevices(Answer<List<Device>>? before, Answer<List<Device>> after) {
    if (after.data == null || identical(after.data, before?.data)) return;
    final was = _others(before?.data);
    final now = _others(after.data);
    // "Signed out everywhere else" says that there is no other device.
    if (now.length > was.length) setState(() => _othersSignedOut = false);
    for (final id in was) {
      if (now.contains(id)) continue;
      final node = _node(id);
      if (node.hasPrimaryFocus || id == _removing) moveKeyboard(_nextTo(id, was, now), scope: node);
    }
  }

  /// [row] is the context of the device's row: the dialog closes when the device goes meanwhile.
  Future<void> _remove(BuildContext row, Device device, String name, String lastUsed) async {
    final texts = context.l10n;
    setState(() => _note = null);
    final was = _others(ref.read(myDevicesProvider).data);
    final removed = await confirmWrite(
      row,
      id: 'remove-device',
      barLabel: texts.devicesRemoveBar,
      title: texts.devicesRemoveTitle(name: name),
      text: '${texts.devicesRemoveWhen(date: DayLabel.together(lastUsed))}\n${texts.devicesRemoveText}',
      keepLabel: texts.devicesKeepKey,
      confirmLabel: texts.devicesRemoveConfirmKey,
      failedText: texts.devicesNoteFailed,
      send: () async {
        _removing = device.id;
        setState(() => _othersSignedOut = false);
        final outcome = await ref.read(deviceWritesProvider).remove(device.id);
        if (!mounted) return outcome;
        if (outcome case Refused(code: 'current_device', :final words)) {
          // There is nothing more to ask: the list is read again and has no such key.
          setState(() => _note = words ?? texts.devicesNoteFailed);
          return const Dropped<void>();
        }
        return outcome;
      },
    );
    if (!mounted) return;
    if (removed) announce(texts.devicesRemovedSaid(name: name));
    final now = _others(ref.read(myDevicesProvider).data);
    if (!now.contains(device.id)) moveKeyboard(_nextTo(device.id, was, now), scope: _node(device.id));
  }

  Future<void> _signOutOthers() async {
    final texts = context.l10n;
    setState(() {
      _note = null;
      _othersSignedOut = false;
    });
    final done = await confirmWrite(
      context,
      id: 'sign-out-others',
      barLabel: texts.devicesSignOutOthersKey,
      title: texts.devicesSignOutOthersTitle,
      text: texts.devicesSignOutOthersText,
      keepLabel: texts.devicesSignOutOthersKeep,
      confirmLabel: texts.devicesSignOutOthersKey,
      failedText: texts.devicesNoteFailed,
      send: () => ref.read(deviceWritesProvider).signOutOthers(),
    );
    if (!done || !mounted) return;
    setState(() => _othersSignedOut = true);
    announce(texts.devicesSignedOutOthers);
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.l10n;
    final answer = ref.watch(myDevicesProvider);
    final isPublic = ref.watch(isPublicDemoProvider);
    ref.listen(myDevicesProvider, _onDevices);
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
              builder: (context, devices) =>
                  _DeviceList(devices, removeNode: _node, onRemove: isPublic ? null : _remove),
            ),
            // It needs no list, so it is there while the list loads and when it could not be read.
            Padding(
              padding: const EdgeInsets.only(top: ArcadeSpace.s3, right: ArcadeDepth.sm, bottom: ArcadeDepth.sm),
              child: isPublic
                  ? DemoNote('devices', text: texts.demoDevices)
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: ArcadeButton(
                        id: 'devices.sign-out-others',
                        label: texts.devicesSignOutOthersKey,
                        size: ButtonSize.sm,
                        onPressed: () => unawaited(_signOutOthers()),
                      ),
                    ),
            ),
            NoteRegion(
              id: 'devices.answer',
              gap: ArcadeSpace.s2,
              child: _note == null ? null : Note(_note!, look: NoteLook.field),
            ),
            if (_othersSignedOut)
              Padding(
                padding: const EdgeInsets.only(top: ArcadeSpace.s2),
                child: ArcadeText(texts.devicesSignedOutOthers, style: context.type.bodyDim),
              ),
          ],
        ),
      ),
    );
  }
}

typedef _OnRemove = void Function(BuildContext row, Device device, String name, String lastUsed);

class _DeviceList extends ConsumerWidget {
  const _DeviceList(this.devices, {required this.removeNode, required this.onRemove});

  final List<Device> devices;
  final FocusNode Function(String id) removeNode;

  /// Null: the devices have no "Remove" key.
  final _OnRemove? onRemove;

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
                  removeNode: device.current ? null : removeNode(device.id),
                  onRemove: onRemove,
                ),
            ],
          ),
        ArcadeText(texts.devicesNinety, style: context.type.bodyDim),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    super.key,
    required this.device,
    required this.name,
    required this.lastUsed,
    required this.removeNode,
    required this.onRemove,
  });

  final Device device;
  final String name;

  /// "12 December"
  final String lastUsed;
  final FocusNode? removeNode;
  final _OnRemove? onRemove;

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
        if (onRemove case final onRemove? when !device.current)
          ArcadeButton(
            id: 'device.${device.id}.remove',
            label: texts.devicesRemoveKey,
            // Two devices can have the same name. The day tells them apart.
            semanticLabel: texts.devicesRemoveName(name: name, date: lastUsed),
            variant: ButtonVariant.discard,
            size: ButtonSize.sm,
            focusNode: removeNode,
            onPressed: () => onRemove(context, device, name, lastUsed),
          ),
      ],
    );
  }
}
