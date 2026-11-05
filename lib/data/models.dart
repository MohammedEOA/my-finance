enum TxnKind { income, expense, transfer }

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
  final String id;
  final String name;
  final AccountType type;
  final int openingBalance;
  final int color;
  final bool archived;

  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.openingBalance,
    required this.color,
    this.archived = false,
  });

  factory Account.fromMap(Map<String, Object?> m) => Account(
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
  final String id;
  final String name;
  final TxnKind kind; // income or expense
  final String icon;
  final int color;

  const Category({
    required this.id,
    required this.name,
    required this.kind,
    required this.icon,
    required this.color,
  });

  factory Category.fromMap(Map<String, Object?> m) => Category(
        id: m['id'] as String,
        name: m['name'] as String,
        kind: TxnKind.values.byName(m['kind'] as String),
        icon: m['icon'] as String,
        color: m['color'] as int,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'icon': icon,
        'color': color,
      };
}

class Txn {
  final String id;
  final TxnKind kind;
  final int amount; // halalas, always positive
  final String accountId;
  final String? toAccountId; // transfers only
  final String? categoryId; // income/expense only
  final DateTime date;
  final String note;

  const Txn({
    required this.id,
    required this.kind,
    required this.amount,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    required this.date,
    this.note = '',
  });

  factory Txn.fromMap(Map<String, Object?> m) => Txn(
        id: m['id'] as String,
        kind: TxnKind.values.byName(m['kind'] as String),
        amount: m['amount'] as int,
        accountId: m['account_id'] as String,
        toAccountId: m['to_account_id'] as String?,
        categoryId: m['category_id'] as String?,
        date: DateTime.parse(m['date'] as String),
        note: (m['note'] as String?) ?? '',
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'kind': kind.name,
        'amount': amount,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'category_id': categoryId,
        'date': '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        'note': note,
      };
}
