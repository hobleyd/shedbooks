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

/// Label of the Membership income GL account. Credits coded to it or its
/// child accounts are membership payments (mirrors the server's
/// `MembershipPaymentCalculator.membershipGlLabel`).
const String kMembershipGlLabel = '4-2010-90';

/// The year the Transactions screen opens on when following a member's
/// Status link: their paid-through year, or [now]'s year when they have
/// none or it is in the future (that screen can't go past this year).
int membershipTransactionsYear(int? paidThroughYear, DateTime now) =>
    paidThroughYear == null || paidThroughYear > now.year ? now.year : paidThroughYear;

/// Status value for a Full Life Member, who never pays and is never overdue.
const String kLifeMemberStatus = 'FLM';

/// The status the Membership screen shows for a member.
///
/// Life members ([kLifeMemberStatus]) always show FLM. Otherwise the latest
/// fully-paid year from membership payments ([paidThroughYear]) wins, and
/// the typed [storedStatus] is only a fallback for members with no paid
/// year (e.g. "2024" carried over from the old spreadsheet).
String effectiveMembershipStatus(String storedStatus, int? paidThroughYear) {
  final String stored = storedStatus.trim();
  if (stored.toUpperCase() == kLifeMemberStatus) return kLifeMemberStatus;
  return paidThroughYear?.toString() ?? stored;
}

/// Whether a member with [effectiveStatus] (see [effectiveMembershipStatus])
/// hasn't paid for the current year as of [now] — i.e. their status isn't
/// FLM and isn't a year on or after `now.year`. So in December 2026 a 2026
/// member is fine; from 1 January 2027 they are overdue until they pay for
/// 2027.
bool isMembershipOverdue(String effectiveStatus, DateTime now) {
  if (effectiveStatus == kLifeMemberStatus) return false;
  final int? year = int.tryParse(effectiveStatus);
  return year == null || year < now.year;
}

/// The usable email addresses of [members], and the names of those without
/// one. Placeholder text such as "N/A" doesn't count as an address, a field
/// may hold several, and an address shared by a household is listed once.
({List<String> addresses, List<String> withoutEmail}) collectEmails(
  Iterable<({String name, String email})> members,
) {
  final RegExp address = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  final Map<String, String> addresses = {};
  final List<String> withoutEmail = [];
  for (final ({String name, String email}) m in members) {
    final List<String> own = m.email.split(RegExp(r'[\s;,]+')).where(address.hasMatch).toList();
    if (own.isEmpty) withoutEmail.add(m.name);
    for (final String a in own) {
      addresses.putIfAbsent(a.toLowerCase(), () => a);
    }
  }
  return (addresses: addresses.values.toList(), withoutEmail: withoutEmail);
}
