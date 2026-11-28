/// Gray code helpers. Neighbouring LED numbers differ in only one bit,
/// so one blurry frame can never turn LED 7 into LED 120.
library;

int toGray(int n) => n ^ (n >> 1);

int fromGray(int g) {
  var n = g;
  for (var shift = 1; shift < 32; shift <<= 1) {
    n ^= n >> shift;
  }
  return n;
}

/// Number of bits needed to give every LED (0 .. count-1) its own code.
int bitsFor(int count) {
  if (count < 1) throw ArgumentError.value(count, 'count', 'must be >= 1');
  final b = (count - 1).bitLength;
  return b < 1 ? 1 : b;
}
