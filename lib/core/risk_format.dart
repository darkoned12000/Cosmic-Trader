import 'package:cosmic_trader/services/planet_trade_service.dart';

/// A failure risk as the player sees it: **one decimal place, never rounded to a
/// whole percent**.
///
/// The rounding this replaces was not a cosmetic choice. The per-hop risk is
/// `0.006 * hops`, so the reachable figures are:
///
/// | hops | true risk | `.round()` said |
/// |---|---|---|
/// | 1 | 0.6% | 1% |
/// | 2 | 1.2% | 1% |
/// | 3 | 1.8% | 2% |
/// | 4 | 2.4% | 2% |
///
/// **Four of those five routes collapsed onto two labels**, and one of the pairs
/// differed by a third. A player choosing between a 2-hop and a 3-hop run was
/// shown `1%` for the first and `2%` for the second — fine — but a 3-hop and a
/// 4-hop run both read `2%`, which is a 33% relative difference presented as the
/// same number. That is the same failure as a quoted figure quietly changing
/// meaning: the decision was made on a number that was not the number.
///
/// Rounding is also wrong in the other direction at the low end: 0.6% rendered as
/// `1%` is a 67% *over*statement on a nearly-safe route, which discourages exactly
/// the short hops the risk model is built to reward.
///
/// Trailing zeros are stripped, so 3.0% reads `3%` rather than `3.0%` — the
/// precision that matters is the one the number actually has.
///
/// Derived from the service rather than formatted independently here, so the
/// figure on the card and the figure the premium is priced from cannot disagree
/// about how to be shown. That is the second place this number lives, and a
/// third copy would be a third chance to drift.
String formatRiskPercent(double risk) {
  final scaled = risk * 100;
  // Integer hundredths, **not** `scaled - scaled.floor()`. Subtracting the whole
  // part is the obvious way to take a fraction and it is wrong in binary floating
  // point -- `1.8 - 1` is 0.7999999999999998.
  //
  // I then wrote a comment claiming that made it a hazard here, and **fault
  // injection showed it did not**: swapping in the subtraction still passed every
  // test, because the trailing `.round()` recovers the 79.99999 the subtraction
  // produces. So the subtraction is not a *hazard* in this function, merely a
  // longer route to the same integer -- and a comment naming a defence that is not
  // load-bearing is worse than no comment, because it tells the next reader not to
  // look.
  //
  // The integer path is kept because it cannot drift, not because the other one
  // breaks. What is actually guarded is the observable output: `1.8%` prints
  // `1.8%`.
  final hundredths = (scaled * 100).round();
  final whole = hundredths ~/ 100;
  final frac = hundredths % 100;
  if (frac == 0) return '$whole%';
  // A trailing zero is not precision the number has: 3.0% is 3%.
  if (frac % 10 == 0) return '$whole.${frac ~/ 10}%';
  return '$whole.${frac.toString().padLeft(2, '0')}%';
}

/// The risk the service would quote for [plan], as the card prints it.
///
/// Exists so a guard can assert the *displayed* string against the *priced*
/// figure rather than recomputing either.
String riskLabelFor(TradePlan plan) =>
    formatRiskPercent(PlanetTradeService.orderRiskFraction(plan));
