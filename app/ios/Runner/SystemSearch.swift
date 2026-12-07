import Flutter
import UIKit

/// The system search field, as a platform view.
///
/// `UISearchBar` in iOS 26 is a Liquid Glass capsule: the material, the
/// magnifier, the clear button and the focus ring all come from the platform.
/// No Flutter widget can reproduce it, which is why this is a platform view
/// rather than a styled text field.
final class SystemSearchView: NSObject, FlutterPlatformView {
  private let host: SystemSearchHost
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    binaryMessenger: FlutterBinaryMessenger
  ) {
    let params = args as? [String: Any] ?? [:]
    channel = FlutterMethodChannel(
      name: "slowglot/search_\(viewId)",
      binaryMessenger: binaryMessenger
    )
    host = SystemSearchHost(params: params)
    super.init()

    host.onChanged = { [weak self] text in
      self?.channel.invokeMethod("changed", arguments: text)
    }
    host.onSubmitted = { [weak self] in
      self?.channel.invokeMethod("submitted", arguments: nil)
    }
    host.onSize = { [weak self] height in
      self?.channel.invokeMethod("height", arguments: height)
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "setText":
        self.host.setText(call.arguments as? String ?? "")
      case "focus":
        self.host.focus()
      default:
        break
      }
      result(nil)
    }
  }

  func view() -> UIView { host.view }

  func dispose() {}
}

final class SystemSearchHost: NSObject, UISearchBarDelegate {
  var onChanged: ((String) -> Void)?
  var onSubmitted: (() -> Void)?
  var onSize: ((Double) -> Void)?

  let view = SearchContainer()
  private let bar = UISearchBar()
  private var reportedHeight: CGFloat = 0

  init(params: [String: Any]) {
    super.init()

    view.backgroundColor = .clear
    view.onLayout = { [weak self] in self?.reportHeight() }

    bar.delegate = self
    bar.searchBarStyle = .minimal
    bar.placeholder = params["placeholder"] as? String ?? "Search"
    bar.autocapitalizationType = .none
    bar.returnKeyType = .search
    // A search bar draws its own background image; clearing it lets the glass
    // capsule show through instead of a grey strip.
    bar.backgroundImage = UIImage()

    bar.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(bar)
    NSLayoutConstraint.activate([
      bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      bar.topAnchor.constraint(equalTo: view.topAnchor),
      bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    if let text = params["text"] as? String, !text.isEmpty {
      bar.text = text
    }
  }

  func setText(_ text: String) {
    bar.text = text
  }

  func focus() {
    bar.becomeFirstResponder()
  }

  /// Only the height is intrinsic. The width always comes from Flutter, which
  /// is the only side that knows the page's margins.
  private func reportHeight() {
    let fitted = bar.systemLayoutSizeFitting(
      CGSize(width: view.bounds.width, height: 0),
      withHorizontalFittingPriority: .required,
      verticalFittingPriority: .fittingSizeLevel
    )
    guard fitted.height.isFinite, fitted.height > 0 else { return }
    let height = Double(ceil(fitted.height))
    guard abs(CGFloat(height) - reportedHeight) > 0.5 else { return }
    reportedHeight = CGFloat(height)
    onSize?(height)
  }

  func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
    onChanged?(searchText)
  }

  func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
    searchBar.resignFirstResponder()
    onSubmitted?()
  }
}

/// Reports its intrinsic height after each layout pass.
final class SearchContainer: UIView {
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}
