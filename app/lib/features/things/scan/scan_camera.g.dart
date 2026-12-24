// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'scan_camera.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Makes the camera. Null where the app cannot scan.

@ProviderFor(scanCamera)
final scanCameraProvider = ScanCameraProvider._();

/// Makes the camera. Null where the app cannot scan.

final class ScanCameraProvider
    extends
        $FunctionalProvider<
          ScanCamera Function()?,
          ScanCamera Function()?,
          ScanCamera Function()?
        >
    with $Provider<ScanCamera Function()?> {
  /// Makes the camera. Null where the app cannot scan.
  ScanCameraProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'scanCameraProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$scanCameraHash();

  @$internal
  @override
  $ProviderElement<ScanCamera Function()?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ScanCamera Function()? create(Ref ref) {
    return scanCamera(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ScanCamera Function()? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ScanCamera Function()?>(value),
    );
  }
}

String _$scanCameraHash() => r'5459e96349cca1120740fae2e17440e100843b86';

@ProviderFor(codeReader)
final codeReaderProvider = CodeReaderProvider._();

final class CodeReaderProvider
    extends
        $FunctionalProvider<
          Future<String?> Function(CameraFrame frame),
          Future<String?> Function(CameraFrame frame),
          Future<String?> Function(CameraFrame frame)
        >
    with $Provider<Future<String?> Function(CameraFrame frame)> {
  CodeReaderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'codeReaderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$codeReaderHash();

  @$internal
  @override
  $ProviderElement<Future<String?> Function(CameraFrame frame)> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  Future<String?> Function(CameraFrame frame) create(Ref ref) {
    return codeReader(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    Future<String?> Function(CameraFrame frame) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<Future<String?> Function(CameraFrame frame)>(
            value,
          ),
    );
  }
}

String _$codeReaderHash() => r'07d8814f7d5de8bd18fe81d7fc39bf09d63f6334';
