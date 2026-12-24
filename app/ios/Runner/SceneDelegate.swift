import Flutter
import UIKit

/// iOS keeps a picture of the app for the app switcher, on the disk too. It takes it right after the app has left the
/// front, so the launch screen covers the window then. Not earlier: a question of the system or a password manager would
/// stand on an empty screen.
class SceneDelegate: FlutterSceneDelegate {
  private var cover: UIView?

  override func sceneDidEnterBackground(_ scene: UIScene) {
    super.sceneDidEnterBackground(scene)
    guard let window, cover == nil,
      let cover = UIStoryboard(name: "LaunchScreen", bundle: nil).instantiateInitialViewController()?.view
    else { return }
    cover.frame = window.bounds
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(cover)
    self.cover = cover
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    super.sceneWillEnterForeground(scene)
    cover?.removeFromSuperview()
    cover = nil
  }
}
