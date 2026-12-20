import 'calc.dart';

/// Sales argument for the quote: the same sign as classic glass neon.
///
/// Glass neon (tube + high-voltage transformer) is usually quoted at
/// 15–20 W per metre and is always on at full power; we use the middle,
/// [glassNeonWattsPerMetre]. The LED sign uses [PlanResult.avgWatts]
/// (shows are not all white). Both run the plan's hours a day, 30 days a
/// month, at the plan's kWh price.
const double glassNeonWattsPerMetre = 18;

/// Months per year used to turn the monthly figures into a yearly saving.
const int _monthsPerYear = 12;

class NeonComparison {
  /// Metres of light in the plan (LED strip, neon flex, pixel strings).
  final double metres;
  final double ledCostPerMonth;
  final double glassKwhPerMonth;
  final double glassCostPerMonth;

  const NeonComparison._(this.metres, this.ledCostPerMonth, this.glassKwhPerMonth, this.glassCostPerMonth);

  /// Null when the plan has no metres of light or the LED sign would not
  /// use less (nothing to sell then).
  static NeonComparison? of(PlanResult r) {
    final m = r.metres;
    if (m <= 0) return null;
    final glassKwh = m * glassNeonWattsPerMetre * r.s.hoursPerDay * 30 / 1000;
    final c = NeonComparison._(m, r.energyCostPerMonth, glassKwh, glassKwh * r.s.kwhPrice);
    return c.savingPerMonth > 0 ? c : null;
  }

  double get savingPerMonth => glassCostPerMonth - ledCostPerMonth;
  double get savingPerYear => savingPerMonth * _monthsPerYear;

  /// How much less electricity the LED sign uses, 0..100.
  int get percentLess => glassCostPerMonth <= 0 ? 0 : (100 * savingPerMonth / glassCostPerMonth).round();
}
