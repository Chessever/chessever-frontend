/// Whether a collapsible day-section list should request the next page after a
/// layout change (e.g. every day collapsed so content no longer fills the
/// viewport). Matches Countrymen / Favorites Games tabs.
///
/// [maxScrollExtent] ≤ 0 means content fits the viewport entirely — collapse
/// can leave `hasMore` stranded with no scroll event left to fire.
bool miniaturesListNeedsMoreAfterLayout({
  required double maxScrollExtent,
  required double pixels,
  required double viewportDimension,
}) {
  if (maxScrollExtent <= 0) return true;
  return maxScrollExtent - pixels <= viewportDimension;
}
