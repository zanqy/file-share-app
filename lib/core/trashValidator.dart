/// Returns true only when the user typed the exact filename (outer whitespace
/// ignored) to confirm a permanent delete.
bool isConfirmedPermanentDelete(String entered, String actual) {
  final typed = entered.trim();
  if (typed.isEmpty) return false;
  return typed == actual;
}
