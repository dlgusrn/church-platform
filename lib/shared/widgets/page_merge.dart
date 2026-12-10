/// Appends one page and returns whether another page is available.
bool appendPage<T>(
  List<T> items,
  List<T> page,
  int size,
  Object Function(T) id,
) {
  // Older servers return the entire list. Exactly size + 1 rows can only
  // be distinguished from a paged result when the first page repeats.
  final replay =
      items.length == size &&
      page.length == size + 1 &&
      items.asMap().entries.every((e) => id(e.value) == id(page[e.key]));
  if (page.length > size + 1 || replay) {
    items
      ..clear()
      ..addAll(page);
    return false;
  }
  items.addAll(page.take(size));
  return page.length > size;
}
