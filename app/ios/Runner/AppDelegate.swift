import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Registers the native Liquid Glass tab bar. Doing it here keeps the plugin
    // in the runner target, so no separate pod or package is needed.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GlassTabBarPlugin") {
      GlassTabBarPlugin.register(with: registrar)
    }
  }
}
