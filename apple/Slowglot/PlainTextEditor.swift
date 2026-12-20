import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// A growing multi-line text field with no decoration.
///
/// `TextField(axis: .vertical)` grows correctly but on iOS it is a textured
/// control: it draws a rounded focus ring the moment the caret lands, which is
/// the one thing a writing surface must not do. `TextEditor` grows only if it is
/// given a height, and its height is the whole point. So this is a `UITextView` /
/// `NSTextView` with the chrome switched off — still the platform's own text
/// engine, still autocorrect, dictation, the cursor, selection and the accessory
/// bar, and it measures itself.
struct PlainTextEditor: View {
    @Binding var text: String
    var font: Font
    var prompt: String
    var lineHeight: CGFloat = 1.15
    var onFocusChange: ((Bool) -> Void)?

    @State private var height: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(prompt)
                    .font(font)
                    .foregroundStyle(.tertiary)
                    .allowsHitTesting(false)
                    .padding(.top, inset.top)
                    .padding(.leading, inset.leading)
            }

            EditorRepresentable(
                text: $text,
                font: resolvedFont,
                textColor: PlatformPalette.text,
                onHeightChange: { newHeight in
                    if abs(newHeight - height) > 0.5 { height = newHeight }
                },
                onFocusChange: onFocusChange
            )
            // The measured height, floored by one line. Every edit reports a new
            // measurement, so the panel resizes while typing.
            .frame(height: max(height, minHeight))
            .animation(nil, value: height)
        }
        .accessibilityLabel(prompt)
    }

    private var minHeight: CGFloat {
        #if os(iOS)
        resolvedFont.lineHeight * lineHeight
        #else
        // `NSFont` has no `lineHeight`; the layout manager's default is the
        // right measure and does not depend on private metrics.
        ceil(resolvedFont.ascender - resolvedFont.descender + resolvedFont.leading) * lineHeight * 1.15
        #endif
    }
    private var inset: EdgeInsets {
        #if os(iOS)
        EdgeInsets(top: 8, leading: 5, bottom: 8, trailing: 5)
        #else
        EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        #endif
    }

    /// The SwiftUI `Font` is turned into a `UIFont`/`NSFont` by asking the
    /// platform for the body metrics of the current content size. That keeps
    /// Dynamic Type working, which a fixed point size would break.
    private var resolvedFont: PlatformFont {
        #if os(iOS)
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title2)
        return UIFont(descriptor: descriptor, size: 0)
        #else
        return NSFont.preferredFont(forTextStyle: .title2)
        #endif
    }
}

#if os(iOS)
typealias PlatformFont = UIFont
#elseif os(macOS)
typealias PlatformFont = NSFont
#endif

/// The one colour the editor reads, per platform. `UIColor.label` is already
/// dynamic, so it follows light and dark without a second branch.
enum PlatformPalette {
    #if os(iOS)
    static let text: UIColor = .label
    #elseif os(macOS)
    static let text: NSColor = .labelColor
    #endif
}

#if os(iOS)
private struct EditorRepresentable: UIViewRepresentable {
    @Binding var text: String
    let font: UIFont
    let textColor: UIColor
    let onHeightChange: (CGFloat) -> Void
    let onFocusChange: ((Bool) -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 5
        view.font = font
        view.textColor = textColor
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        view.font = font
        view.textColor = textColor
        measure(view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: fitting.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private func measure(_ view: UITextView) {
        let fitting = view.sizeThatFits(CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude))
        DispatchQueue.main.async {
            if abs(fitting.height - view.bounds.height) > 0.5 {
                onHeightChange(fitting.height)
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        /// Refreshed on every update. A coordinator that keeps the struct it was
        /// created with calls stale closures, so a focus change made after the
        /// first render would report to a copy that no longer exists.
        var parent: EditorRepresentable

        init(_ parent: EditorRepresentable) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            let fitting = textView.sizeThatFits(
                CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)
            )
            parent.onHeightChange(fitting.height)
        }

        func textViewDidBeginEditing(_ textView: UITextView) { parent.onFocusChange?(true) }
        func textViewDidEndEditing(_ textView: UITextView) { parent.onFocusChange?(false) }
    }
}
#elseif os(macOS)
private struct EditorRepresentable: NSViewRepresentable {
    @Binding var text: String
    let font: NSFont
    let textColor: NSColor
    let onHeightChange: (CGFloat) -> Void
    let onFocusChange: ((Bool) -> Void)?

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.font = font
        textView.textColor = textColor
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: 0, height: 8)
        textView.allowsUndo = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? NSTextView else { return }
        if textView.string != text { textView.string = text }
        textView.font = font
        textView.textColor = textColor

        // `scrollableTextView()` starts with a zero-width container. Laying the
        // text out before the scroll view has a width wraps every word and
        // reports a height of several hundred points, which is what made the
        // composer a tall empty slab on the Mac. Constrain the container to the
        // width SwiftUI actually gave us before measuring.
        let width = scroll.contentSize.width
        guard width > 1,
              let layout = textView.layoutManager,
              let container = textView.textContainer else { return }
        if abs(container.containerSize.width - width) > 0.5 {
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        }
        layout.ensureLayout(for: container)
        let used = ceil(layout.usedRect(for: container).height) + textView.textContainerInset.height * 2
        DispatchQueue.main.async {
            if abs(used - scroll.frame.height) > 0.5 { onHeightChange(used) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditorRepresentable

        init(_ parent: EditorRepresentable) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            if let layout = view.layoutManager, let container = view.textContainer {
                layout.ensureLayout(for: container)
                parent.onHeightChange(layout.usedRect(for: container).height + view.textContainerInset.height * 2)
            }
        }

        func textDidBeginEditing(_ notification: Notification) { parent.onFocusChange?(true) }
        func textDidEndEditing(_ notification: Notification) { parent.onFocusChange?(false) }
    }
}
#endif
