import 'package:pixelfox_core/pixelfox_core.dart';
import 'package:test/test.dart';

void main() {
  test('whole-sign steps have one colour, group steps light single LEDs', () {
    expect(const InstallStep(InstallStepKind.red).solidColour, (128, 0, 0));
    expect(const InstallStep(InstallStepKind.white).solidColour, (77, 77, 77));
    expect(const InstallStep(InstallStepKind.group).solidColour, isNull);
  });
}
