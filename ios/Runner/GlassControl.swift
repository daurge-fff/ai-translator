import Flutter
import UIKit

/// A floating bar of platform controls.
///
/// iOS 26 gives bar buttons a Liquid Glass background and its own press
/// physics. `UIButton.Configuration.glass()` produces the same material outside
/// a bar, so the shapes here match the system chrome exactly.
///
/// Sizes are never chosen on the Flutter side. The stack measures itself after
/// layout and reports the fitted size back, which is the only way a platform
/// view can be sized without handing it an infinite width.
final class GlassControlView: NSObject, FlutterPlatformView {
  private let host: GlassControlHost
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    binaryMessenger: FlutterBinaryMessenger
  ) {
    let params = args as? [String: Any] ?? [:]
    channel = FlutterMethodChannel(
      name: "slowglot/glass_control_\(viewId)",
      binaryMessenger: binaryMessenger
    )
    host = GlassControlHost(params: params)
    super.init()

    host.onTap = { [weak self] action in
      self?.channel.invokeMethod("tap", arguments: action)
    }
    host.onSize = { [weak self] size in
      self?.channel.invokeMethod(
        "size",
        arguments: [Double(size.width), Double(size.height)]
      )
    }

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      if call.method == "setSelected", let number = call.arguments as? NSNumber {
        self.host.setSegmentSelection(number.intValue)
      }
      result(nil)
    }
  }

  func view() -> UIView { host.view }

  func dispose() {}
}

final class GlassControlHost: NSObject {
  var onTap: ((String) -> Void)?
  var onSize: ((CGSize) -> Void)?

  let view = MeasuringRow()
  private let stack = UIStackView()
  private var items: [[String: Any]] = []
  private var reported = CGSize.zero
  private var segment: UISegmentedControl?

  init(params: [String: Any]) {
    super.init()
    items = params["items"] as? [[String: Any]] ?? []

    view.backgroundColor = .clear
    view.onLayout = { [weak self] in self?.reportSize() }

    stack.axis = .horizontal
    stack.spacing = 8
    stack.alignment = .center
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      stack.topAnchor.constraint(equalTo: view.topAnchor),
      stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    build()
  }

  required init?(coder: NSCoder) { fatalError("not supported") }

  func setSegmentSelection(_ index: Int) {
    segment?.selectedSegmentIndex = index
  }

  private func reportSize() {
    let fitted = stack.systemLayoutSizeFitting(
      UIView.layoutFittingCompressedSize
    )
    guard fitted.width.isFinite, fitted.height.isFinite, fitted.width > 0 else {
      return
    }
    let rounded = CGSize(width: ceil(fitted.width), height: ceil(fitted.height))
    guard rounded != reported else { return }
    reported = rounded
    onSize?(rounded)
  }

  private func build() {
    for item in items {
      let kind = item["kind"] as? String ?? "text"
      let action = item["action"] as? String ?? ""
      let label = item["label"] as? String
      let symbol = item["symbol"] as? String

      if kind == "segment" {
        // The platform's own segmented control: it draws the glass thumb and
        // handles the touch behaviour.
        let group = UISegmentedControl()
        for (index, title) in (item["segments"] as? [String] ?? []).enumerated() {
          group.insertSegment(withTitle: title, at: index, animated: false)
        }
        group.selectedSegmentIndex = item["selectedIndex"] as? Int ?? 0
        group.heightAnchor.constraint(equalToConstant: 38).isActive = true
        group.addAction(
          UIAction { [weak self] sender in
            guard let control = sender.sender as? UISegmentedControl else {
              return
            }
            self?.onTap?("\(action):\(control.selectedSegmentIndex)")
          },
          for: .valueChanged
        )
        segment = group
        stack.addArrangedSubview(group)
        continue
      }

      var config: UIButton.Configuration
      if #available(iOS 26.0, *) {
        config = (item["selected"] as? Bool ?? false)
          ? .prominentGlass()
          : .glass()
      } else {
        config = .borderless()
      }

      // A symbol at the size UIKit gives its own bar buttons. Choosing a point
      // size here is what made earlier buttons look small next to system chrome.
      if let symbol {
        config.image = UIImage(
          systemName: symbol,
          withConfiguration: UIImage.SymbolConfiguration(
            pointSize: 17,
            weight: .medium
          )
        )
      }
      if let label {
        config.title = label
        config.imagePadding = symbol == nil ? 0 : 6
        config.titleTextAttributesTransformer =
          UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.systemFont(ofSize: 16, weight: .medium)
            return attributes
          }
      }
      config.cornerStyle = .capsule
      // Sized like a system bar button: a 17pt symbol with 16pt of padding
      // either side lands on the same 44pt height UIKit uses.
      config.contentInsets = NSDirectionalEdgeInsets(
        top: 9, leading: 15, bottom: 9, trailing: 15
      )

      let button = UIButton(
        configuration: config,
        primaryAction: UIAction { [weak self] _ in self?.onTap?(action) }
      )
      button.accessibilityLabel = label ?? symbol
      stack.addArrangedSubview(button)
    }
  }
}

/// Reports its fitted size after every layout pass.
final class MeasuringRow: UIView {
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}
