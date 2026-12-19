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

/// One membership payment: a Money-In transaction line coded to the
/// Membership income account (or one of its child accounts).
class MembershipPayment {
  /// The paying contact.
  final String contactId;

  /// The contact's name, as recorded on the Contacts page.
  final String contactName;

  /// Date the payment was made.
  final DateTime transactionDate;

  /// Amount paid, in cents (GST-inclusive).
  final int amountCents;

  const MembershipPayment({
    required this.contactId,
    required this.contactName,
    required this.transactionDate,
    required this.amountCents,
  });
}
