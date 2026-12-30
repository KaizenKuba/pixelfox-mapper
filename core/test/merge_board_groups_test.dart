import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

StudioClip clipOn(int track) => StudioClip(id: 'c$track', track: track, startMs: 0, durMs: 1000);

void main() {
  group('mergeBoardGroups (Studio Componentes save)', () {
    test('groups that moved keep their colour and their tracks follow them', () {
      final p = StudioProject(
        groups: [
          StudioGroup('scan0', 'Zorro', [0, 1, 2], color: 1),
          StudioGroup('scan1', 'Árbol', [3, 4], color: 2),
          StudioGroup('mine', 'Ojos', [1], color: 3),
        ],
        tracks: [StudioTrack('a', Zone.all, group: 'scan0'), StudioTrack('b', Zone.all, group: 'scan1')],
      );
      // The tree is now the first piece on the board.
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Árbol', [0, 1, 2, 3]),
        StudioGroup('scan1', 'Zorro', [4, 5]),
      ]);
      expect(p.tracks[0].group, 'scan1');
      expect(p.tracks[1].group, 'scan0');
      expect(p.groups.firstWhere((g) => g.id == 'scan1').color, 1);
      expect(p.groups.any((g) => g.id == 'mine'), isTrue);
    });

    test('a piece removed in Componentes leaves every list (Mamfred 30.12)', () {
      final p = StudioProject(
        groups: [
          StudioGroup('scan0', 'Matriz 1', [0, 1]),
          StudioGroup('scan1', 'Cinta 2', [2, 3]),
        ],
        tracks: [
          StudioTrack('Todos los LED', Zone.all),
          StudioTrack('Matriz 1', Zone.all, group: 'scan0'),
          StudioTrack('Cinta 2', Zone.all, group: 'scan1'),
        ],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Matriz 1', [0, 1]),
        StudioGroup('scan1', 'Matriz 2', [4, 5]),
      ]);
      expect(p.groups.map((g) => g.name), ['Matriz 1', 'Matriz 2']);
      expect(p.tracks.any((t) => t.name == 'Cinta 2'), isFalse);
    });

    test('a removed piece\'s track with blocks stays and lights the whole sign', () {
      final p = StudioProject(
        groups: [
          StudioGroup('scan0', 'Zorro', [0, 1]),
          StudioGroup('scan1', 'Árbol', [2, 3]),
        ],
        tracks: [
          StudioTrack('Árbol', Zone.all, group: 'scan1'),
          StudioTrack('Zorro', Zone.all, group: 'scan0'),
        ],
        clips: [clipOn(0), clipOn(1)],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Zorro', [0, 1]),
      ]);
      expect(p.tracks.length, 2);
      expect(p.tracks[0].group, isNull);
      expect(p.groups.map((g) => g.name), ['Zorro']);
    });

    test('an empty track of a removed piece goes and later blocks keep their track', () {
      final p = StudioProject(
        groups: [
          StudioGroup('scan0', 'Zorro', [0, 1]),
          StudioGroup('scan1', 'Árbol', [2, 3]),
        ],
        tracks: [
          StudioTrack('Árbol', Zone.all, group: 'scan1'),
          StudioTrack('Zorro', Zone.all, group: 'scan0'),
        ],
        clips: [clipOn(1)],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Zorro', [0, 1]),
      ]);
      expect(p.tracks.map((t) => t.name), ['Zorro']);
      expect(p.clips.single.track, 0);
    });

    test('a new piece gets its own track (Mamfred 30.12)', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'Matriz 1', [0, 1])],
        tracks: [
          StudioTrack('Salidas', Zone.all, outputs: true),
          StudioTrack('Todos los LED', Zone.all),
        ],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Matriz 1', [0, 1]),
        StudioGroup('scan1', 'Cinta 2', [2, 3]),
      ]);
      // Only the new piece: Matriz 1 was already there (its track may have
      // been deleted on purpose).
      expect(p.tracks.where((t) => t.group == 'scan0'), isEmpty);
      expect(p.tracks.where((t) => t.group == 'scan1').map((t) => t.name), ['Cinta 2']);
      expect(p.tracks.first.outputs, isTrue);
    });

    test('new piece tracks go on top of the light tracks and blocks keep their track', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'Matriz 1', [0, 1])],
        tracks: [
          StudioTrack('Salidas', Zone.all, outputs: true),
          StudioTrack('Todos los LED', Zone.all),
          StudioTrack('Matriz 1', Zone.all, group: 'scan0'),
        ],
        clips: [clipOn(1), clipOn(2)],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Matriz 1', [0, 1]),
        StudioGroup('scan1', 'Cinta 2', [2, 3]),
      ]);
      expect(p.tracks.map((t) => t.name), ['Salidas', 'Cinta 2', 'Todos los LED', 'Matriz 1']);
      expect(p.clips.map((c) => p.tracks[c.track].name), ['Todos los LED', 'Matriz 1']);
    });

    test('a piece track the user deleted does not come back on the next save', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'Matriz 1', [0, 1]), StudioGroup('scan1', 'Cinta 2', [2, 3])],
        tracks: [StudioTrack('Todos los LED', Zone.all), StudioTrack('Matriz 1', Zone.all, group: 'scan0')],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Matriz 1', [0, 1]),
        StudioGroup('scan1', 'Cinta 2', [2, 3]),
      ]);
      expect(p.tracks.map((t) => t.name), ['Todos los LED', 'Matriz 1']);
    });

    test('the last light track is never dropped', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'A', [0, 1]), StudioGroup('scan1', 'B', [2, 3])],
        tracks: [
          StudioTrack('Salidas', Zone.all, outputs: true),
          StudioTrack('A', Zone.all, group: 'scan0'),
          StudioTrack('B', Zone.all, group: 'scan1'),
        ],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'C', [5, 6]),
      ]);
      expect(p.tracks.where((t) => !t.outputs), hasLength(1));
    });

    test('two pieces with the same name are told apart by their LEDs', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'Cinta 2', [0, 1]), StudioGroup('scan1', 'Cinta 2', [2, 3])],
        tracks: [
          StudioTrack('Todos', Zone.all),
          StudioTrack('primera', Zone.all, group: 'scan0'),
          StudioTrack('segunda', Zone.all, group: 'scan1'),
        ],
        clips: [clipOn(1), clipOn(2)],
      );
      // The first "Cinta 2" is removed; the second one is now scan0.
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Cinta 2', [2, 3]),
      ]);
      expect(p.tracks.firstWhere((t) => t.name == 'segunda').group, 'scan0');
      expect(p.tracks.firstWhere((t) => t.name == 'primera').group, isNull);
    });

    test('a board of one piece adds no track (it is the whole sign)', () {
      final p = StudioProject(
        groups: [],
        tracks: [StudioTrack('Todos los LED', Zone.all)],
      );
      mergeBoardGroups(p, [
        StudioGroup('scan0', 'Matriz 1', [0, 1]),
      ]);
      expect(p.tracks.length, 1);
    });

    test('a renamed piece with the same LEDs keeps its tracks', () {
      final p = StudioProject(
        groups: [StudioGroup('scan0', 'Parte 1', [0, 1, 2], color: 9)],
        tracks: [StudioTrack('a', Zone.all, group: 'scan0')],
      );
      final rename = mergeBoardGroups(p, [
        StudioGroup('scan0', 'Zorro', [0, 1, 2]),
      ]);
      expect(p.tracks.single.group, 'scan0');
      expect(p.groups.single.color, 9);
      expect(rename, {'scan0': 'scan0'});
    });
  });
}
