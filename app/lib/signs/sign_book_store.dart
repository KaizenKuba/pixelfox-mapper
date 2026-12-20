import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps "Mis letreros" on this phone or PC.
class SignBookStore {
  static const _key = 'pf.signBook';

  /// Changes run one after another, each on the stored book, so a connect
  /// and a rename at the same time don't undo each other.
  static Future<void> _queue = Future.value();

  static Future<SignBook> load() async {
    final p = await SharedPreferences.getInstance();
    return SignBook.decode(p.getString(_key));
  }

  static Future<SignBook> update(SignBook Function(SignBook) change) {
    final done = _queue.then((_) async {
      final next = change(await load());
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, next.encode());
      return next;
    });
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Adds or refreshes the sign the app just connected to.
  static Future<void> remember(String name, String host) =>
      update((b) => b.remember(SavedSign(name, host, DateTime.now().toUtc())));
}
