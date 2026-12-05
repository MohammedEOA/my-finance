import 'dart:convert';

/// debtIn / debtOut move money because of a debt (lending, borrowing, repaying).
/// They change account balances but are not counted as income or expense.
enum TxnKind { income, expense, transfer, debtIn, debtOut }

enum AccountType { cash, bank, card, wallet, savings }

const accountTypeLabels = {
  AccountType.cash: 'نقدي',
  AccountType.bank: 'حساب بنكي',
  AccountType.card: 'بطاقة',
  AccountType.wallet: 'محفظة إلكترونية',
  AccountType.savings: 'ادخار',
};

const accountTypeIcons = {
  AccountType.cash: 'cash',
  AccountType.bank: 'bank',
  AccountType.card: 'card',
  AccountType.wallet: 'wallet',
  AccountType.savings: 'savings',
};

class Account {
  final String spaceId;
  final String id;
  final String name;
  final AccountType type;
  final int openingBalance;
  final int color;
  final bool archived;

  const Account({
    this.spaceId = '',
    required this.id,
    required this.name,
    required this.type,
    required this.openingBalance,
    required this.color,
    this.archived = false,
  });

  factory Account.fromMap(Map<String, Object?> m) => Account(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    name: m['name'] as String,
    type: AccountType.values.byName(m['type'] as String),
    openingBalance: m['opening_balance'] as int,
    color: m['color'] as int,
    archived: (m['archived'] as int) == 1,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'type': type.name,
    'opening_balance': openingBalance,
    'color': color,
    'archived': archived ? 1 : 0,
  };
}

class Category {
  final String spaceId;
  final String id;
  final String name;
  final TxnKind kind; // income or expense
  final String icon;
  final int color;

  const Category({
    this.spaceId = '',
    required this.id,
    required this.name,
    required this.kind,
    required this.icon,
    required this.color,
  });

  factory Category.fromMap(Map<String, Object?> m) => Category(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    name: m['name'] as String,
    kind: TxnKind.values.byName(m['kind'] as String),
    icon: m['icon'] as String,
    color: m['color'] as int,
  );

  Map<String, Object?> toMap() => {'id': id, 'name': name, 'kind': kind.name, 'icon': icon, 'color': color};
}

class Txn {
  final String spaceId;
  final String id;
  final TxnKind kind;
  final int amount; // halalas, always positive
  final String accountId;
  final String? toAccountId; // transfers only
  final String? categoryId; // income/expense only
  final DateTime date;
  final String note;
  final String? debtId;
  final String? receipt; // storage path of the receipt photo

  /// When it was first recorded (local time); gives the time of day.
  final DateTime? createdAt;

  /// The month it counts for in reports and the budget («2026-12»), when not
  /// the month of [date]: a salary in the last days of a month is the next
  /// month's, a rent paid early is the month it is for.
  final String? forMonth;

  const Txn({
    this.spaceId = '',
    required this.id,
    required this.kind,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    required this.date,
    this.note = '',
    this.debtId,
    this.receipt,
    this.createdAt,
    this.forMonth,
  });

  /// The month it counts for (the first day of it).
  DateTime get month {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(forMonth ?? '');
    return m == null ? DateTime(date.year, date.month) : DateTime(int.parse(m[1]!), int.parse(m[2]!));
  }

  /// Counted for another month than its date's.
  bool get otherMonth => month != DateTime(date.year, date.month);

  /// The same with [m] as the month it counts for (null: its date's).
  Txn withMonth(DateTime? m) => Txn(
    spaceId: spaceId,
    id: id,
    kind: kind,
    amount: amount,
    accountId: accountId,
    toAccountId: toAccountId,
    categoryId: categoryId,
    date: date,
    note: note,
    debtId: debtId,
    receipt: receipt,
    createdAt: createdAt,
    forMonth: m == null || (m.year == date.year && m.month == date.month)
        ? null
        : '${m.year}-${m.month.toString().padLeft(2, '0')}',
  );

  factory Txn.fromMap(Map<String, Object?> m) => Txn(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    kind: TxnKind.values.byName(m['kind'] as String),
    amount: m['amount'] as int,
    accountId: m['account_id'] as String,
    toAccountId: m['to_account_id'] as String?,
    categoryId: m['category_id'] as String?,
    date: DateTime.parse(m['date'] as String),
    note: (m['note'] as String?) ?? '',
    debtId: m['debt_id'] as String?,
    receipt: m['receipt'] as String?,
    createdAt: DateTime.tryParse((m['created_at'] as String?) ?? '')?.toLocal(),
    forMonth: m['for_month'] as String?,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'amount': amount,
    'account_id': accountId,
    'to_account_id': toAccountId,
    'category_id': categoryId,
    'date': dayString(date),
    // The day is kept without its hour; an hour given (picked by hand, a bank
    // message) is kept as the time it was recorded.
    if (date.hour != 0 || date.minute != 0) 'created_at': date.toUtc().toIso8601String(),
    'debt_id': debtId,
    'note': note,
    'for_month': forMonth,
  };
}

/// owedToMe: I lent money (لي). iOwe: I borrowed money (عليّ).
enum DebtDirection { owedToMe, iOwe }

/// lump: paid in one go; free: partial payments with no schedule;
/// scheduled: fixed installments generated up front.
enum DebtMode { lump, free, scheduled }

const weekdayNames = {6: 'السبت', 7: 'الأحد', 1: 'الاثنين', 2: 'الثلاثاء', 3: 'الأربعاء', 4: 'الخميس', 5: 'الجمعة'};

const debtModeLabels = {
  DebtMode.lump: 'سداد كامل مرة واحدة',
  DebtMode.free: 'أقساط حرة بدون مواعيد',
  DebtMode.scheduled: 'أقساط بجدول ثابت',
};

class Debt {
  final String spaceId;
  final String id;
  final DebtDirection direction;
  final String person;
  final int amount;
  final DebtMode mode;
  final DateTime startDate;
  final DateTime? dueDate; // lump mode (optional)
  final String note;

  /// Weekday it is paid on (1 = Monday … 7 = Sunday, like DateTime.weekday);
  /// for a running debt whose amount changes, e.g. income kept for others.
  final int? payWeekday;

  /// Planned payments by month ('2026-12' → halalas), for debts without a schedule.
  /// Saved separately (see AppState.setDebtPlan), so it is not in [toMap].
  final Map<String, int> plan;

  /// Money kept for someone (أمانة): it only passes through the accounts, so it
  /// is left out of the budget, the reports and the month's outlook.
  final bool trust;

  const Debt({
    this.spaceId = '',
    required this.id,
    required this.direction,
    required this.person,
    required this.amount,
    required this.mode,
    required this.startDate,
    this.dueDate,
    this.note = '',
    this.payWeekday,
    this.plan = const {},
    this.trust = false,
  });

  Debt copyWith({int? amount, DateTime? startDate}) => Debt(
    spaceId: spaceId,
    id: id,
    direction: direction,
    person: person,
    amount: amount ?? this.amount,
    mode: mode,
    startDate: startDate ?? this.startDate,
    dueDate: dueDate,
    note: note,
    payWeekday: payWeekday,
    plan: plan,
    trust: trust,
  );

  bool get hasFullDueDate => mode == DebtMode.lump && dueDate != null && payWeekday == null;

  /// Kind of the transaction that repays this debt.
  TxnKind get paymentKind => direction == DebtDirection.owedToMe ? TxnKind.debtIn : TxnKind.debtOut;

  /// Kind of the transaction that created it (money lent out or borrowed in).
  TxnKind get openingKind => direction == DebtDirection.owedToMe ? TxnKind.debtOut : TxnKind.debtIn;

  factory Debt.fromMap(Map<String, Object?> m) => Debt(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    direction: DebtDirection.values.byName(m['direction'] as String),
    person: m['person'] as String,
    amount: m['amount'] as int,
    mode: DebtMode.values.byName(m['mode'] as String),
    startDate: DateTime.parse(m['start_date'] as String),
    dueDate: m['due_date'] == null ? null : DateTime.parse(m['due_date'] as String),
    note: (m['note'] as String?) ?? '',
    payWeekday: m['pay_weekday'] as int?,
    plan: _planFrom(m['plan'] as String?),
    trust: m['kind'] == 'trust',
  );

  static Map<String, int> _planFrom(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
    } catch (_) {
      return const {};
    }
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'direction': direction.name,
    'pay_weekday': payWeekday,
    'person': person,
    'amount': amount,
    'mode': mode.name,
    'start_date': dayString(startDate),
    'due_date': dueDate == null ? null : dayString(dueDate!),
    'note': note,
    'kind': trust ? 'trust' : null,
  };
}

class Installment {
  final String spaceId;
  final String id;
  final String debtId;
  final int seq;
  final DateTime dueDate;
  final int amount;

  const Installment({
    this.spaceId = '',
    required this.id,
    required this.debtId,
    required this.seq,
    required this.dueDate,
    required this.amount,
  });

  factory Installment.fromMap(Map<String, Object?> m) => Installment(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    debtId: m['debt_id'] as String,
    seq: m['seq'] as int,
    dueDate: DateTime.parse(m['due_date'] as String),
    amount: m['amount'] as int,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'debt_id': debtId,
    'seq': seq,
    'due_date': dayString(dueDate),
    'amount': amount,
  };
}

String dayString(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Space {
  final String id;
  final String name;
  final String kind; // personal | family
  final String? inviteCode;
  final List<String> members;

  const Space({required this.id, required this.name, required this.kind, this.inviteCode, this.members = const []});

  bool get isFamily => kind == 'family';

  factory Space.fromMap(Map<String, Object?> m) => Space(
    id: m['id'] as String,
    name: m['name'] as String,
    kind: m['kind'] as String,
    inviteCode: m['invite_code'] as String?,
    members: ((m['members'] as String?) ?? '').split(',').where((x) => x.isNotEmpty).toList(),
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'kind': kind,
    'invite_code': inviteCode,
    'members': members.join(','),
  };
}

class Budget {
  final String spaceId;
  final String id;
  final String categoryId;
  final int amount; // monthly limit, halalas

  const Budget({this.spaceId = '', required this.id, required this.categoryId, required this.amount});

  factory Budget.fromMap(Map<String, Object?> m) => Budget(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    categoryId: m['category_id'] as String,
    amount: m['amount'] as int,
  );

  Map<String, Object?> toMap() => {'id': id, 'category_id': categoryId, 'amount': amount};
}

enum Frequency { days, weekly, monthly, yearly }

const frequencyLabels = {
  Frequency.days: 'كل عدد من الأيام',
  Frequency.weekly: 'أسبوعياً',
  Frequency.monthly: 'شهرياً',
  Frequency.yearly: 'سنوياً',
};

/// «كل 10 أيام», «كل يومين», «يومياً».
String everyDaysLabel(int n) => switch (n) {
  1 => 'يومياً',
  2 => 'كل يومين',
  final n when n <= 10 => 'كل $n أيام',
  final n => 'كل $n يوماً',
};

class Recurring {
  final String spaceId;
  final String id;
  final TxnKind kind;
  final int amount;
  final String accountId;
  final String? toAccountId;
  final String? categoryId;
  final String note;
  final Frequency frequency;

  /// With [Frequency.days]: how many days apart (stored as «days:N» in frequency).
  final int everyDays;
  final DateTime startDate;
  final DateTime nextDate; // first date not yet generated
  final bool active;

  /// When true nothing is recorded automatically: the owner is reminded on the
  /// due date and taps "paid"; [snoozeDate] holds a postponed date for the
  /// current occurrence.
  final bool confirm;
  final DateTime? snoozeDate;

  /// Already paid toward the current occurrence (partial payments).
  final int partial;

  /// Unpaid remainders of earlier occurrences.
  final int arrears;

  /// Date of the last occurrence when it repeats a set number of times (null = no end).
  final DateTime? endDate;

  /// Expenses recorded in the bill's category count as payments toward it
  /// (a monthly allowance spent bit by bit).
  final bool fromCategory;

  /// Occurrences still to come, counting the current one (null = no end).
  int? get timesLeft {
    if (endDate == null) return null;
    var n = 0;
    var d = nextDate;
    while (!d.isAfter(endDate!) && n < 1000) {
      n++;
      d = after(d);
    }
    return n;
  }

  /// A one-time operation scheduled for a later date (a purchase not made yet).
  bool get once =>
      endDate != null &&
      endDate!.year == startDate.year &&
      endDate!.month == startDate.month &&
      endDate!.day == startDate.day;

  /// «شهرياً», or «مرة واحدة» for a one-time one.
  String get frequencyLabel =>
      once ? 'مرة واحدة' : (frequency == Frequency.days ? everyDaysLabel(everyDays) : frequencyLabels[frequency]!);

  /// Stops once the last occurrence is behind it.
  Recurring settled() => endDate != null && nextDate.isAfter(endDate!) && active ? copyWith(active: false) : this;

  /// The date of the [times]-th occurrence counted from [from] (1 = [from] itself).
  DateTime lastOf(DateTime from, int times) {
    var d = from;
    for (var k = 1; k < times; k++) {
      d = after(d);
    }
    return d;
  }

  /// Still owed for the current occurrence.
  int get remaining => amount - partial;

  /// The date the current occurrence is expected (postponed date if any).
  DateTime get dueDate => snoozeDate ?? nextDate;

  const Recurring({
    this.spaceId = '',
    required this.id,
    required this.kind,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    this.note = '',
    required this.frequency,
    this.everyDays = 1,
    required this.startDate,
    required this.nextDate,
    this.active = true,
    this.confirm = false,
    this.snoozeDate,
    this.partial = 0,
    this.arrears = 0,
    this.endDate,
    this.fromCategory = false,
  });

  factory Recurring.fromMap(Map<String, Object?> m) => Recurring(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    kind: TxnKind.values.byName(m['kind'] as String),
    amount: m['amount'] as int,
    accountId: m['account_id'] as String,
    toAccountId: m['to_account_id'] as String?,
    categoryId: m['category_id'] as String?,
    note: (m['note'] as String?) ?? '',
    frequency: _frequencyOf(m['frequency'] as String),
    everyDays: _daysOf(m['frequency'] as String),
    startDate: DateTime.parse(m['start_date'] as String),
    nextDate: DateTime.parse(m['next_date'] as String),
    active: (m['active'] as int) == 1,
    confirm: ((m['confirm'] as int?) ?? 0) == 1,
    snoozeDate: m['snooze_date'] == null ? null : DateTime.parse(m['snooze_date'] as String),
    partial: (m['partial'] as int?) ?? 0,
    arrears: (m['arrears'] as int?) ?? 0,
    endDate: m['end_date'] == null ? null : DateTime.parse(m['end_date'] as String),
    fromCategory: ((m['from_category'] as int?) ?? 0) == 1,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'amount': amount,
    'account_id': accountId,
    'to_account_id': toAccountId,
    'category_id': categoryId,
    'note': note,
    'frequency': frequency == Frequency.days ? 'days:$everyDays' : frequency.name,
    'start_date': dayString(startDate),
    'next_date': dayString(nextDate),
    'active': active ? 1 : 0,
    'confirm': confirm ? 1 : 0,
    'snooze_date': snoozeDate == null ? null : dayString(snoozeDate!),
    'partial': partial,
    'arrears': arrears,
    'end_date': endDate == null ? null : dayString(endDate!),
    'from_category': fromCategory ? 1 : 0,
  };

  Recurring copyWith({
    DateTime? nextDate,
    bool? active,
    DateTime? snoozeDate,
    bool clearSnooze = false,
    int? partial,
    int? arrears,
    DateTime? endDate,
    bool clearEnd = false,
  }) => Recurring(
    spaceId: spaceId,
    id: id,
    kind: kind,
    amount: amount,
    accountId: accountId,
    toAccountId: toAccountId,
    categoryId: categoryId,
    note: note,
    frequency: frequency,
    everyDays: everyDays,
    startDate: startDate,
    nextDate: nextDate ?? this.nextDate,
    active: active ?? this.active,
    confirm: confirm,
    snoozeDate: clearSnooze ? null : (snoozeDate ?? this.snoozeDate),
    partial: partial ?? this.partial,
    arrears: arrears ?? this.arrears,
    endDate: clearEnd ? null : (endDate ?? this.endDate),
    fromCategory: fromCategory,
  );

  /// The occurrence after [d], keeping the original day of month where possible.
  DateTime after(DateTime d) => switch (frequency) {
    Frequency.days => DateTime(d.year, d.month, d.day + (everyDays < 1 ? 1 : everyDays)),
    Frequency.weekly => DateTime(d.year, d.month, d.day + 7),
    Frequency.monthly => _clampDay(d.year, d.month + 1, startDate.day),
    Frequency.yearly => _clampDay(d.year + 1, startDate.month, startDate.day),
  };

  static DateTime _clampDay(int y, int m, int day) {
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, day > last ? last : day);
  }

  static Frequency _frequencyOf(String v) =>
      v.startsWith('days:') ? Frequency.days : Frequency.values.asNameMap()[v] ?? Frequency.monthly;

  static int _daysOf(String v) => v.startsWith('days:') ? (int.tryParse(v.substring(5)) ?? 1).clamp(1, 3650) : 1;
}

class Goal {
  final String spaceId;
  final String id;
  final String name;
  final int target;
  final int saved;
  final DateTime? targetDate;
  final String? accountId; // when set, progress follows that account's balance
  final String icon;
  final int color;

  const Goal({
    this.spaceId = '',
    required this.id,
    required this.name,
    required this.target,
    this.saved = 0,
    this.targetDate,
    this.accountId,
    this.icon = 'savings',
    this.color = 0xFF2E7D32,
  });

  factory Goal.fromMap(Map<String, Object?> m) => Goal(
    spaceId: (m['space_id'] as String?) ?? '',
    id: m['id'] as String,
    name: m['name'] as String,
    target: m['target'] as int,
    saved: m['saved'] as int,
    targetDate: m['target_date'] == null ? null : DateTime.parse(m['target_date'] as String),
    accountId: m['account_id'] as String?,
    icon: m['icon'] as String,
    color: m['color'] as int,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'target': target,
    'saved': saved,
    'target_date': targetDate == null ? null : dayString(targetDate!),
    'account_id': accountId,
    'icon': icon,
    'color': color,
  };
}

/// One edit or deletion of a transaction.
class TxnChange {
  final String txnId;
  final bool deleted;
  final DateTime at;
  final Txn before;
  final Txn? after;
  const TxnChange({required this.txnId, required this.deleted, required this.at, required this.before, this.after});
}
