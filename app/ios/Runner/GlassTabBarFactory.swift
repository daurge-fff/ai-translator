import Flutter
import UIKit

/// Factory that hands Flutter the native tab bar.
final class GlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    GlassTabBarView(
      frame: frame,
      viewId: viewId,
      args: args,
      binaryMessenger: messenger
    )
  }
}

/// Factory for the floating glass control row.
final class GlassControlFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    GlassControlView(
      frame: frame,
      viewId: viewId,
      args: args,
      binaryMessenger: messenger
    )
  }
}

/// Factory for the system search field.
final class SystemSearchFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    SystemSearchView(
      frame: frame,
      viewId: viewId,
      args: args,
      binaryMessenger: messenger
    )
  }
}

/// Factory for the system empty state.
final class EmptyStateFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    EmptyStateView(
      frame: frame,
      viewId: viewId,
      args: args,
      binaryMessenger: messenger
    )
  }
}

/// Registers every native view the app uses.
final class GlassTabBarPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(
      GlassTabBarFactory(messenger: registrar.messenger()),
      withId: "slowglot/glass_tab_bar"
    )
    registrar.register(
      GlassControlFactory(messenger: registrar.messenger()),
      withId: "slowglot/glass_control"
    )
    registrar.register(
      SystemSearchFactory(messenger: registrar.messenger()),
      withId: "slowglot/search"
    )
    registrar.register(
      EmptyStateFactory(messenger: registrar.messenger()),
      withId: "slowglot/empty_state"
    )
  }
}
