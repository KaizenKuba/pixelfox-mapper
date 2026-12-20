import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

final _t = DateTime.utc(2026, 12, 20);

void main() {
  test('remember puts the sign first and keeps one entry per address', () {
    final b = const SignBook()
        .remember(SavedSign('Bar Luna', '192.168.1.40', _t))
        .remember(SavedSign('Farmacia', '192.168.1.41', _t))
        .remember(SavedSign('Bar Luna nuevo', '192.168.1.40', _t));
    expect([for (final s in b.signs) s.host], ['192.168.1.40', '192.168.1.41']);
    expect(b.signs.first.name, 'Bar Luna', reason: 'the name in the list is kept');
  });

  test('rename and forget return a new book', () {
    final a = const SignBook().remember(SavedSign('A', 'h1', _t));
    final b = a.rename('h1', ' Bar ');
    expect(a.signs.first.name, 'A');
    expect(b.signs.first.name, 'Bar');
    expect(b.rename('h1', '  ').signs.first.name, 'Bar');
    expect(b.forget('h1').signs, isEmpty);
  });

  test('encode and decode round trip', () {
    final b = const SignBook().remember(SavedSign('Bar', '4.3.2.1', _t));
    final c = SignBook.decode(b.encode());
    expect(c.signs.single.host, '4.3.2.1');
    expect(c.signs.single.lastSeen, _t);
  });

  test('broken data gives an empty book or skips the bad entry', () {
    expect(SignBook.decode('nope').signs, isEmpty);
    expect(SignBook.decode(null).signs, isEmpty);
    expect(SignBook.decode('{"signs":[{"name":"x"},{"host":"h"},{"host":"h"}]}').signs, hasLength(1));
  });

  test('the list is capped', () {
    var b = const SignBook();
    for (var i = 0; i < maxSavedSigns + 5; i++) {
      b = b.remember(SavedSign('s$i', 'h$i', _t));
    }
    expect(b.signs, hasLength(maxSavedSigns));
    expect(b.signs.first.host, 'h${maxSavedSigns + 4}');
  });
}
