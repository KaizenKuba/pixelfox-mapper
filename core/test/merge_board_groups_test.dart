import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  group('mergeBoardGroups (Studio Componentes save, 0.41)', () {
    test('groups that moved keep their colour and their tracks follow them', () {
      final groups = [
        StudioGroup('scan0', 'Zorro', [0, 1, 2], color: 1),
        StudioGroup('scan1', 'Árbol', [3, 4], color: 2),
        StudioGroup('mine', 'Ojos', [1], color: 3),
      ];
      final tracks = [StudioTrack('a', Zone.all, group: 'scan0'), StudioTrack('b', Zone.all, group: 'scan1')];
      // The tree is now the first piece on the board.
      final fresh = [
        StudioGroup('scan0', 'Árbol', [0, 1, 2, 3]),
        StudioGroup('scan1', 'Zorro', [4, 5]),
      ];
      mergeBoardGroups(groups, fresh, tracks);
      expect(tracks[0].group, 'scan1');
      expect(tracks[1].group, 'scan0');
      expect(groups.firstWhere((g) => g.id == 'scan1').color, 1);
      expect(groups.any((g) => g.id == 'mine'), isTrue);
    });

    test('a removed piece still used by a track stays as the user\'s own group', () {
      final groups = [
        StudioGroup('scan0', 'Zorro', [0, 1]),
        StudioGroup('scan1', 'Árbol', [2, 3]),
      ];
      final tracks = [StudioTrack('a', Zone.all, group: 'scan1')];
      mergeBoardGroups(groups, [
        StudioGroup('scan0', 'Zorro', [0, 1]),
      ], tracks);
      final g = groups.firstWhere((g) => g.id == tracks[0].group);
      expect(g.id.startsWith('scan'), isFalse);
      expect(g.leds, [2, 3]);
      expect(groups.length, 2);
    });

    test('an unused removed piece is dropped', () {
      final groups = [
        StudioGroup('scan0', 'Zorro', [0, 1]),
        StudioGroup('scan1', 'Árbol', [2, 3]),
      ];
      mergeBoardGroups(groups, [
        StudioGroup('scan0', 'Zorro', [0, 1]),
      ], []);
      expect(groups.map((g) => g.name), ['Zorro']);
    });

    test('a renamed piece with the same LEDs keeps its tracks', () {
      final groups = [
        StudioGroup('scan0', 'Parte 1', [0, 1, 2], color: 9),
      ];
      final tracks = [StudioTrack('a', Zone.all, group: 'scan0')];
      final rename = mergeBoardGroups(groups, [
        StudioGroup('scan0', 'Zorro', [0, 1, 2]),
      ], tracks);
      expect(tracks[0].group, 'scan0');
      expect(groups.single.color, 9);
      expect(rename, {'scan0': 'scan0'});
    });
  });
}
