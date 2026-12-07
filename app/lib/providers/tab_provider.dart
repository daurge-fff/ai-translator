import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which top-level tab is showing.
///
/// Lives in a provider so a screen can send the user to another tab, which is
/// what opening a saved translation from history does: it needs the translator
/// in front of the user, not a copy on the history screen.
final tabIndexProvider = StateProvider<int>((ref) => 0);

/// The tab that shows the translator.
const int translateTab = 0;
