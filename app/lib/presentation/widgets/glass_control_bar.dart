import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

/// One control inside a floating glass row.
class GlassControl {
  final String action;

  /// Text on the control. Omit for an icon-only control.
  final String? label;

  /// SF Symbol name for an icon-only control.
  final String? symbol;

  /// When set, the control is a segmented group instead of a single button.
  final List<String>? segments;
  final int? selectedIndex;

  /// Prominent glass: used for the selected or primary control.
  final bool selected;

  const GlassControl({
    required this.action,
    this.label,
    this.symbol,
    this.segments,
    this.selectedIndex,
    this.selected = false,
  });

  Map<String, dynamic> toMap() => {
        'action': action,
        if (label != null) 'label': label,
        if (symbol != null) 'symbol': symbol,
        if (segments != null) 'kind': 'segment',
        if (segments != null) 'segments': segments,
        if (selectedIndex != null) 'selectedIndex': selectedIndex,
        'selected': selected,
      };
}

/// A row of platform glass controls.
///
/// This is the floating pill UIKit puts at the top of a screen: `Edit` on one
/// side, a segmented control in the middle, a menu button on the other. The
/// material and the press response are the system's; Flutter only supplies the
/// labels, the symbols and the actions.
class GlassControlBar extends StatefulWidget {
  final List<GlassControl> controls;
  final ValueChanged<String> onAction;

  const GlassControlBar({
    super.key,
    required this.controls,
    required this.onAction,
  });

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<GlassControlBar> createState() => _GlassControlBarState();
}

class _GlassControlBarState extends State<GlassControlBar> {
  /// The platform measures its own content and reports back. No size is chosen
  /// here: a glass capsule's height and width come from the system's own
  /// metrics, and inventing numbers made the controls look wrong next to real
  /// system chrome.
  Size _size = Size.zero;
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!GlassControlBar.isSupported) {
      return _Fallback(
        controls: widget.controls,
        onAction: widget.onAction,
      );
    }

    final view = UiKitView(
      viewType: 'slowglot/glass_control',
      layoutDirection: TextDirection.ltr,
      creationParams: {
        'items': [for (final c in widget.controls) c.toMap()],
      },
      creationParamsCodec: const StandardMessageCodec(),
      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
      onPlatformViewCreated: (id) {
        _channel = MethodChannel('slowglot/glass_control_$id');
        _channel?.setMethodCallHandler((call) async {
          if (call.method == 'tap' && call.arguments is String) {
            widget.onAction(call.arguments as String);
          }
          if (call.method == 'size' && call.arguments is List) {
            final args = call.arguments as List;
            final size = Size(
              (args[0] as num).toDouble(),
              (args[1] as num).toDouble(),
            );
            if (size.width.isFinite &&
                size.height.isFinite &&
                size.width > 0 &&
                size != _size) {
              setState(() => _size = size);
            }
          }
          return null;
        });
      },
    );

    // Zero until the platform reports; zero is finite, so it cannot produce a
    // NaN position, and it is not a size of my choosing.
    // The platform reports its own fitted size; until then render nothing
    // rather than a guessed box.
    return SizedBox(
      width: _size.width,
      height: _size.height,
      child: view,
    );
  }
}

/// The same shapes drawn with Material, for Android and for the rare case the
/// platform view cannot be created.
class _Fallback extends StatelessWidget {
  final List<GlassControl> controls;
  final ValueChanged<String> onAction;

  const _Fallback({required this.controls, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Row(
      children: [
        for (final control in controls)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: control.segments != null
                ? SegmentedButton<int>(
                    segments: [
                      for (var i = 0; i < control.segments!.length; i++)
                        ButtonSegment(
                          value: i,
                          label: Text(control.segments![i]),
                        ),
                    ],
                    selected: {control.selectedIndex ?? 0},
                    showSelectedIcon: false,
                    onSelectionChanged: (value) =>
                        onAction('${control.action}:${value.first}'),
                  )
                : TextButton(
                    onPressed: () => onAction(control.action),
                    style: TextButton.styleFrom(
                      backgroundColor: control.selected
                          ? theme.colorScheme.primary.withValues(alpha: 0.16)
                          : theme.colorScheme.surfaceContainerHighest,
                      shape: const StadiumBorder(),
                    ),
                    child: Text(control.label ?? ''),
                  ),
          ),
      ],
    );
  }
}
