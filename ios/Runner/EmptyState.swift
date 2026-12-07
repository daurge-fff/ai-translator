import Flutter
import UIKit

/// The system's own empty state.
///
/// `ContentUnavailableView` is what iOS uses when a list has nothing to show:
/// a large glyph, a title, an explanation and an optional action, with the
/// type scale, spacing and Dynamic Type behaviour chosen by the platform.
/// Drawing this in Flutter produced a centred paragraph; the system version
/// reads as part of the interface.
final class EmptyStateView: NSObject, FlutterPlatformView {
  private let host: EmptyStateHost
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewId: Int64,
    args: Any?,
    binaryMessenger: FlutterBinaryMessenger
  ) {
    let params = args as? [String: Any] ?? [:]
    channel = FlutterMethodChannel(
      name: "slowglot/empty_state_\(viewId)",
      binaryMessenger: binaryMessenger
    )
    host = EmptyStateHost(params: params)
    super.init()

    host.onAction = { [weak self] in
      self?.channel.invokeMethod("action", arguments: nil)
    }
    host.onSize = { [weak self] height in
      self?.channel.invokeMethod("height", arguments: Double(height))
    }
  }

  func view() -> UIView { host.view }

  func dispose() {}
}

final class EmptyStateHost: NSObject {
  var onAction: (() -> Void)?
  var onSize: ((CGFloat) -> Void)?

  let view = MeasuringColumn()

  init(params: [String: Any]) {
    super.init()

    let symbol = params["symbol"] as? String ?? "tray"
    let title = params["title"] as? String ?? ""
    let message = params["message"] as? String
    let actionTitle = params["actionTitle"] as? String

    let container = UIStackView()
    container.axis = .vertical
    container.alignment = .center
    container.spacing = 10
    container.translatesAutoresizingMaskIntoConstraints = false

    let image = UIImageView(
      image: UIImage(
        systemName: symbol,
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
      )
    )
    image.tintColor = .secondaryLabel
    image.contentMode = .scaleAspectFit

    let titleLabel = UILabel()
    titleLabel.text = title
    titleLabel.font = UIFont.preferredFont(forTextStyle: .title3)
    titleLabel.textColor = .label
    titleLabel.textAlignment = .center
    titleLabel.numberOfLines = 0
    titleLabel.adjustsFontForContentSizeCategory = true

    let messageLabel = UILabel()
    messageLabel.text = message
    messageLabel.font = UIFont.preferredFont(forTextStyle: .subheadline)
    messageLabel.textColor = .secondaryLabel
    messageLabel.textAlignment = .center
    messageLabel.numberOfLines = 0
    messageLabel.adjustsFontForContentSizeCategory = true

    container.addArrangedSubview(image)
    container.setCustomSpacing(14, after: image)
    container.addArrangedSubview(titleLabel)
    if message != nil {
      container.setCustomSpacing(6, after: titleLabel)
      container.addArrangedSubview(messageLabel)
    }

    if let actionTitle, !actionTitle.isEmpty {
      var config: UIButton.Configuration
      if #available(iOS 26.0, *) {
        config = .glass()
      } else {
        config = .bordered()
      }
      config.title = actionTitle
      config.cornerStyle = .capsule
      let button = UIButton(configuration: config)
      button.addAction(
        UIAction { [weak self] _ in self?.onAction?() },
        for: .touchUpInside
      )
      container.setCustomSpacing(16, after: container.arrangedSubviews.last!)
      container.addArrangedSubview(button)
    }

    view.addSubview(container)
    NSLayoutConstraint.activate([
      container.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      container.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      container.leadingAnchor.constraint(
        greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
      container.trailingAnchor.constraint(
        lessThanOrEqualTo: view.trailingAnchor, constant: -24),
      container.topAnchor.constraint(
        greaterThanOrEqualTo: view.topAnchor, constant: 16),
      container.bottomAnchor.constraint(
        lessThanOrEqualTo: view.bottomAnchor, constant: -16),
    ])

    view.onLayout = { [weak self] in
      guard let self else { return }
      let size = container.systemLayoutSizeFitting(
        CGSize(width: self.view.bounds.width, height: 0),
        withHorizontalFittingPriority: .defaultLow,
        verticalFittingPriority: .fittingSizeLevel
      )
      guard size.height > 0 else { return }
      self.onSize?(size.height + 32)
    }
  }
}

/// Reports its own height after layout so Flutter can size the platform view.
final class MeasuringColumn: UIView {
  var onLayout: (() -> Void)?

  override func layoutSubviews() {
    super.layoutSubviews()
    onLayout?()
  }
}
