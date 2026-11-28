// Copyright (C) 2026 David Hobley
//
// This file is part of Shedbooks.
//
// Shedbooks is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Shedbooks is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with Shedbooks. If not, see <https://www.gnu.org/licenses/>.

/// Splits [items] into those still to import and those already present,
/// matching by [fingerprint] with multiplicity: if a fingerprint occurs
/// twice in [items] but once in [existing], one is a duplicate and one is
/// imported. Plain set-membership would also drop the second of two genuine
/// look-alike lines in the same file (e.g. two $800 donations paid the same
/// day with no receipt number) — and re-running an import would never
/// recover it.
({List<T> toImport, int duplicates}) splitOutExisting<T>(
  List<T> items,
  String Function(T) fingerprint,
  Iterable<String> existing,
) {
  final Map<String, int> remaining = {};
  for (final String fp in existing) {
    remaining[fp] = (remaining[fp] ?? 0) + 1;
  }
  final List<T> toImport = [];
  int duplicates = 0;
  for (final T item in items) {
    final String fp = fingerprint(item);
    final int left = remaining[fp] ?? 0;
    if (left > 0) {
      remaining[fp] = left - 1;
      duplicates++;
    } else {
      toImport.add(item);
    }
  }
  return (toImport: toImport, duplicates: duplicates);
}
