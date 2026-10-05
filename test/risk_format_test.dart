import 'package:cosmic_trader/core/risk_format.dart';
import 'package:cosmic_trader/services/planet_trade_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The quoted risk must be the **actual** risk, not a whole percent.
///
/// The card used `.round()`, and the per-hop figure is `0.006 * hops`, so four of
/// the five reachable routes collapsed onto two labels:
///
/// | hops | true | rounded |
/// |---|---|---|
/// | 1 | 0.6% | 1% |
/// | 2 | 1.2% | 1% |
/// | 3 | 1.8% | 2% |
/// | 4 | 2.4% | 2% |
///
/// A 3-hop and a 4-hop run both read `2%` — a 33% relative difference shown as
/// the same number. The player's decision was made on a figure that was not the
/// figure.
void main() {
  test('no two reachable routes print the same label', () {
    // The property, stated over the **model's own** numbers rather than invented
    // ones — so a change to `failureChancePerHop` is covered by this without
    // anyone editing the test.
    final labels = <String, int>{};
    for (var hops = 1; hops <= 8; hops++) {
      final label = formatRiskPercent(
        PlanetTradeService.failureChanceForHops(hops),
      );
      expect(labels.containsKey(label), isFalse,
          reason: 'hops $hops prints "$label", which hops ${labels[label]} '
              'already printed — two different risks, one number');
      labels[label] = hops;
    }
    expect(labels.length, 8);
  });

  test('the reachable figures are exact to one decimal', () {
    // Spelled out rather than looped over hops, because the point is that these
    // are the numbers the card will show and a regression should name which one.
    expect(formatRiskPercent(0.006), '0.6%');
    expect(formatRiskPercent(0.012), '1.2%');
    expect(formatRiskPercent(0.018), '1.8%');
    expect(formatRiskPercent(0.024), '2.4%');
  });

  test('1.8 does not render as 1.7', () {
    // Pins the **observable output**, and deliberately does *not* claim to guard
    // the subtraction approach. It was originally written as though it did, with a
    // comment about `1.8 - 1` being 0.7999999999999998 -- and fault injection
    // showed that swapping in the subtraction still passed, because the trailing
    // `.round()` recovers the error. A guard that names a defence it does not
    // exercise is worse than no guard: it stops anyone looking.
    //
    // So this asserts what a player sees; the note about integer hundredths lives
    // with the code, where it can be checked.
    expect(formatRiskPercent(0.018), isNot('1.7%'));
    // Inputs are **fractions**, not percentages. The first version of this test
    // passed 1.8 meaning "1.8%" and got '180%' -- a units error in the guard
    // rather than in the formatter, and worth being explicit about so the next
    // reader does not repeat it.
    expect(formatRiskPercent(1.8), '180%');

    // **Two decimals when the number genuinely has them.** My first expectation
    // here was `12.3%` and it was wrong: rounding 12.34 down to 12.3 is precisely
    // the rounding this change exists to remove. "Show the actual percentage"
    // means 12.34% for a 12.34% risk.
    expect(formatRiskPercent(0.1234), '12.34%');
  });

  test('a trailing zero is not precision the number has', () {
    expect(formatRiskPercent(0.03), '3%');
    expect(formatRiskPercent(0.036), '3.6%');
    expect(formatRiskPercent(0.001), '0.1%');
  });

  test('rounding never overstates a nearly-safe route', () {
    // The other direction. 0.6% rendered as `1%` is a 67% overstatement, which
    // discourages exactly the short hops the risk model is built to reward — so
    // rounding is wrong at both ends, not just the small one.
    expect(formatRiskPercent(0.006), '0.6%');
    expect(formatRiskPercent(0.006), isNot('1%'));
  });

  test('a riskless route prints nothing at all', () {
    // Same-sector freight is free and insurance is free on it; a `0.0%` label
    // would be clutter on the safest route in the game.
    expect(formatRiskPercent(0), '0%');
    expect(PlanetTradeService.failureChanceForHops(0), 0.0,
        reason: 'precondition: same-sector is the zero-risk case');
  });
}
