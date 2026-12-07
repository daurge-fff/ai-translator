import Flutter
import UIKit

/// The app's bottom navigation, hosted in a real `UITabBarController`.
///
/// Every previous attempt drew the bar by hand: a glass capsule, a pill, a
/// spring animation, a filled glyph. That is precisely what Apple's guidance
/// tells you not to do. On iOS 26 `UITabBarController` already is Liquid Glass:
/// the material, the selection pill, the press physics, the subtle scale on the
/// active item, and the minimise-on-scroll behaviour all come from the system.
///
/// So this view hosts an empty `UITabBarController` whose tab bar is the only
/// visible part. Flutter draws the content; UIKit draws the bar. Selection is
/// forwarded in both directions over a method channel.
final class GlassTabBarView: NSObject, FlutterPlatformView {
  private let host: GlassTabHostController
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    binaryMessenger: FlutterBinaryMessenger
  ) {
    let params = args as? [String: Any] ?? [:]
    channel = FlutterMethodChannel(
      name: "slowglot/glass_tab_bar_\(viewId)",
      binaryMessenger: binaryMessenger
    )
    host = GlassTabHostController(params: params)
    super.init()

    host.onSelect = { [weak self] index in
      self?.channel.invokeMethod("select", arguments: index)
    }
    // Report the height the tab bar actually needs, safe area included.
    host.onHeight = { [weak self] height in
      self?.channel.invokeMethod("height", arguments: Double(height))
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "select":
        if let index = call.arguments as? Int { self.host.select(index) }
      case "accent":
        if let raw = call.arguments as? NSNumber {
          self.host.setAccent(UIColor(argb: raw.uint32Value))
        }
      default:
        break
      }
      result(nil)
    }
  }

  func view() -> UIView { host.view }

  func dispose() {}
}

/// Owns the `UITabBarController`. Only its tab bar is added to the Flutter
/// view; the view controllers are placeholders that are never shown, because
/// the pages themselves are rendered by Flutter above this view.
final class GlassTabHostController: NSObject {
  var onSelect: ((Int) -> Void)?
  var onHeight: ((CGFloat) -> Void)?

  let view = MeasuringFooter()
  private let tabs = UITabBarController()
  private var items: [(icon: String, label: String)] = []
  private var applyingFromFlutter = false

  init(params: [String: Any]) {
    super.init()
    if let rawItems = params["items"] as? [[String: Any]] {
      items = rawItems.map {
        (
          icon: $0["icon"] as? String ?? "circle",
          label: $0["label"] as? String ?? ""
        )
      }
    }

    let controllers = items.enumerated().map { index, item -> UIViewController in
      let controller = UIViewController()
      controller.tabBarItem = UITabBarItem(
        title: item.label,
        image: UIImage(systemName: item.icon),
        selectedImage: UIImage(systemName: item.icon + ".fill")
      )
      controller.tabBarItem.tag = index
      return controller
    }
    tabs.viewControllers = controllers
    tabs.delegate = self
    tabs.selectedIndex = params["selectedIndex"] as? Int ?? 0

    // The system's own minimise-on-scroll. It is a property of the platform tab
    // bar, so the animation and the collapsed circle are Apple's, not ours.
    if #available(iOS 26.0, *) {
      tabs.tabBarMinimizeBehavior = .onScrollDown
    }

    // The tab bar must not tint the glyphs with the default blue; the app's
    // accent is applied through the window's tint instead, so the selection
    // colour matches the rest of the interface.
    tabs.tabBar.tintAdjustmentMode = .normal
    if let rawAccent = params["accent"] as? NSNumber {
      let accent = UIColor(argb: rawAccent.uint32Value)
      tabs.tabBar.tintColor = accent
      tabs.tabBar.unselectedItemTintColor = .secondaryLabel
    }

    view.backgroundColor = .clear
    view.onLayout = { [weak self] in self?.reportHeight() }
    view.addSubview(tabs.view)
    tabs.view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      tabs.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      tabs.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      tabs.view.topAnchor.constraint(equalTo: view.topAnchor),
      tabs.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    // Only the bar is wanted; the empty content area is transparent and sits
    // behind Flutter's own content.
    tabs.view.backgroundColor = .clear
    tabs.viewControllers?.forEach { $0.view.backgroundColor = .clear }
  }

  /// Applies the app's accent to the tab bar. `tintColor` is what the system
  /// uses for the selected item and for the glass tint behind it.
  func setAccent(_ accent: UIColor) {
    tabs.tabBar.tintColor = accent
    if #available(iOS 26.0, *) {
      // The glass needs an explicit refresh to re-render the tinted highlight.
      tabs.tabBar.setNeedsLayout()
    }
  }

  /// Reports the tab bar's own height plus the bottom safe area. Without this
  /// the Flutter side picks a number, and a bar that is shorter than the real
  /// one puts its hit area below where the user taps.
  private func reportHeight() {
    let barHeight = tabs.tabBar.bounds.height
    let inset = tabs.view.safeAreaInsets.bottom
    let total = barHeight + inset
    guard total.isFinite, total > 0 else { return }
    onHeight?(total)
  }

  func select(_ index: Int) {
    guard index != tabs.selectedIndex else { return }
    applyingFromFlutter = true
    tabs.selectedIndex = index
    applyingFromFlutter = false
  }
}

extension GlassTabHostController: UITabBarControllerDelegate {
  func tabBarController(
    _ tabBarController: UITabBarController,
    didSelect viewController: UIViewController
  ) {
    // Ignore echoes of a selection Flutter already knows about.
    guard !applyingFromFlutter else { return }
    onSelect?(tabBarController.selectedIndex)
  }
}

extension UIColor {
  convenience init(argb: UInt32) {
    let a = CGFloat((argb >> 24) & 0xFF) / 255
    let r = CGFloat((argb >> 16) & 0xFF) / 255
    let g = CGFloat((argb >> 8) & 0xFF) / 255
    let b = CGFloat(argb & 0xFF) / 255
    self.init(red: r, green: g, blue: b, alpha: a == 0 ? 1 : a)
  }
}


/// Notifies after each layout pass so the host can report its height.
final class MeasuringFooter: UIView {
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}
