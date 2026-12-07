import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The platform's own search field.
///
/// `UISearchBar` on iOS 26 is a Liquid Glass capsule: the material, the
/// magnifier, the clear button and the focus ring come from the system. A
/// Flutter text field only imitates it.
///
/// The height is measured by the platform and reported back; the width always
/// fills the parent. A platform view has no intrinsic width, and giving it an
/// infinite one is what crashed the app with a NaN layer position.
class SystemSearchField extends StatefulWidget {
  final String placeholder;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;

  const SystemSearchField({
    super.key,
    required this.placeholder,
    required this.onChanged,
    this.onSubmitted,
  });

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<SystemSearchField> createState() => _SystemSearchFieldState();
}

class _SystemSearchFieldState extends State<SystemSearchField> {
  /// Height reported by the platform. Until it arrives the field is laid out
  /// with a fallback of the same order, never with infinity.
  double _height = 44;
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!SystemSearchField.isSupported) {
      return CupertinoSearchTextField(
        placeholder: widget.placeholder,
        onChanged: widget.onChanged,
      );
    }

    return SizedBox(
      height: _height,
      child: UiKitView(
        viewType: 'slowglot/search',
        layoutDirection: TextDirection.ltr,
        creationParams: {'placeholder': widget.placeholder},
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('slowglot/search_$id');
          _channel?.setMethodCallHandler((call) async {
            switch (call.method) {
              case 'changed':
                if (call.arguments is String) {
                  widget.onChanged(call.arguments as String);
                }
              case 'submitted':
                widget.onSubmitted?.call();
              case 'height':
                final height = (call.arguments as num).toDouble();
                if (height.isFinite && height > 0 && height != _height) {
                  setState(() => _height = height);
                }
            }
            return null;
          });
        },
      ),
    );
  }
}
