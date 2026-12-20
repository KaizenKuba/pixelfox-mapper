import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('PIN is stored hashed and checked', () {
    final c = ClientSetup.create(name: 'Panadería Sol', pin: '2580');
    expect(c.encode(), isNot(contains('2580')));
    expect(c.checkPin('2580'), isTrue);
    expect(c.checkPin('0000'), isFalse);
    expect(c.hasPin, isTrue);
  });

  test('two setups with the same PIN get different hashes', () {
    final a = ClientSetup.create(name: 'A', pin: '1234', salt: 'aaaa');
    final b = ClientSetup.create(name: 'B', pin: '1234', salt: 'bbbb');
    expect(a.pinHash, isNot(b.pinHash));
  });

  test('PIN must be 4 to 8 digits', () {
    expect(ClientSetup.validPin('123'), isFalse);
    expect(ClientSetup.validPin('12a4'), isFalse);
    expect(ClientSetup.validPin('123456789'), isFalse);
    expect(ClientSetup.validPin('1234'), isTrue);
    expect(() => ClientSetup.create(name: 'x', pin: '12'), throwsArgumentError);
  });

  test('survives the round trip through /pfclient.json', () {
    final c = ClientSetup.create(
      name: 'Bar Luna',
      pin: '9999',
      maxBrightness: 180,
      buttons: const [
        ClientButton('Show', 200),
        ClientButton('Navidad', 3, icon: 'xmas'),
      ],
    );
    final back = ClientSetup.decode(c.encode());
    expect(back.name, 'Bar Luna');
    expect(back.maxBrightness, 180);
    expect(back.buttons.map((b) => b.label), ['Show', 'Navidad']);
    expect(back.buttons[1].icon, 'xmas');
    expect(back.checkPin('9999'), isTrue);
  });

  test('junk file gives an empty setup without PIN', () {
    final c = ClientSetup.decode('not json');
    expect(c.hasPin, isFalse);
    expect(c.buttons, isEmpty);
    expect(ClientSetup.decode('{"buttons":[{"label":"x"}]}').buttons, isEmpty);
  });

  test('brightness is limited to the installer maximum', () {
    final c = ClientSetup.create(name: 'x', pin: '1234', maxBrightness: 150);
    expect(c.clampBrightness(255), 150);
    expect(c.clampBrightness(-3), 0);
    expect(c.clampBrightness(90), 90);
  });

  test('buttons come from the named WLED presets, show and studio first', () {
    const presets = {
      '0': {},
      '1': {'n': 'Rojo'},
      '2': {'n': ''},
      '199': {'n': 'Pixel Fox Studio'},
      '200': {'n': 'Show', 'playlist': {}},
      '201': {'n': 'Paso 1'},
      '202': {'n': 'Paso 2'},
    };
    final b = ClientSetup.buttonsFromPresets(presets, showStepCount: 2);
    expect(b.map((x) => x.presetId), [199, 200, 1]);
    expect(b.first.label, 'Pixel Fox Studio');
  });
}
