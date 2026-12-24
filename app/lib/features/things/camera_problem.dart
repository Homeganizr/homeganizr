/// Why the camera does not open.
enum CameraProblem implements Exception {
  /// The person, or somebody who looks after the device, does not allow it.
  refused,

  /// The device has none.
  none,

  /// Anything else, such as another app that holds it.
  failed,
}
