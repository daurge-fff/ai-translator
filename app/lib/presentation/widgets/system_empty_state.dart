import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The system's empty state.
///
/// iOS has a dedicated component for "there is nothing here yet": a large
/// glyph, a title, an explanation and an optional action, laid out with the
/// platform's own type scale and spacing. A Flutter column of text in the
/// middle of a screen looks like a placeholder; this looks like the system.
class SystemEmptyState extends StatefulWidget {
  final String symbol;
  final String title;
  final String? message;
  final String? actionTitle;
  final VoidCallback? onAction;

  const SystemEmptyState({
    super.key,
    required this.symbol,
    required this.title,
    this.message,
    this.actionTitle,
    this.onAction,
  });

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  State<SystemEmptyState> createState() => _SystemEmptyStateState();
}

class _SystemEmptyStateState extends State<SystemEmptyState> {
  double _height = 0;
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!SystemEmptyState.isSupported) {
      return _Fallback(
        symbol: widget.symbol,
        title: widget.title,
        message: widget.message,
        actionTitle: widget.actionTitle,
        onAction: widget.onAction,
      );
    }

    return SizedBox(
      height: _height == 0 ? 320 : _height,
      child: UiKitView(
        viewType: 'slowglot/empty_state',
        layoutDirection: TextDirection.ltr,
        creationParams: {
          'symbol': widget.symbol,
          'title': widget.title,
          if (widget.message != null) 'message': widget.message,
          if (widget.actionTitle != null) 'actionTitle': widget.actionTitle,
        },
        creationParamsCodec: const StandardMessageCodec(),
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        onPlatformViewCreated: (id) {
          _channel = MethodChannel('slowglot/empty_state_$id');
          _channel?.setMethodCallHandler((call) async {
            switch (call.method) {
              case 'action':
                widget.onAction?.call();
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

/// Material equivalent, used on Android and as a fallback.
class _Fallback extends StatelessWidget {
  final String symbol;
  final String title;
  final String? message;
  final String? actionTitle;
  final VoidCallback? onAction;

  const _Fallback({
    required this.symbol,
    required this.title,
    this.message,
    this.actionTitle,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _iconFor(symbol),
            size: 44,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 14),
          Text(title, style: theme.textTheme.titleMedium),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
          if (actionTitle != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onAction,
              child: Text(actionTitle!),
            ),
          ],
        ],
      ),
    );
  }

  IconData _iconFor(String symbol) => switch (symbol) {
        'tray' => Icons.inbox_outlined,
        'clock' => Icons.history,
        'text.bubble' => Icons.chat_bubble_outline,
        'magnifyingglass' => Icons.search,
        _ => Icons.inbox_outlined,
      };
}
