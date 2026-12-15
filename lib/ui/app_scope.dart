import 'package:flutter/widgets.dart';

import '../data/book_store.dart';

/// Hands the book down the widget tree and rebuilds the screens above it when
/// it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the
/// app has exactly one piece of shared state, and a dependency that has to be
/// justified in the README should buy more than this.
class BookScope extends InheritedNotifier<BookStore> {
  const BookScope({
    required BookStore super.notifier,
    required super.child,
    super.key,
  });

  static BookStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<BookScope>()
        ?.notifier;
    assert(store != null, 'No BookScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static BookStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<BookScope>();
    assert(scope?.notifier != null, 'No BookScope above this widget');
    return scope!.notifier!;
  }
}
