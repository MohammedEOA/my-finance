import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../services/sync.dart';
import 'account_screen.dart';
import 'accounts_screen.dart';
import 'family_screen.dart';
import 'categories_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('الحسابات'),
            subtitle: const Text('النقدي والبنوك والبطاقات وأرصدتها'),
            onTap: () => open(const AccountsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('التصنيفات'),
            subtitle: const Text('تصنيفات الدخل والمصروف'),
            onTap: () => open(const CategoriesScreen()),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.cloud_sync_outlined),
            title: const Text('الحساب والمزامنة'),
            subtitle: Text(sync.signedIn ? 'مسجّل باسم ${sync.username}' : 'احفظ بياناتك في السحابة'),
            onTap: () => open(const AccountScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.family_restroom),
            title: const Text('المساحة العائلية'),
            subtitle: const Text('حسابات ومصروفات مشتركة مع العائلة'),
            onTap: () => open(const FamilyScreen()),
          ),
          const AboutListTile(
            icon: Icon(Icons.info_outline),
            applicationName: 'مالي',
            applicationVersion: '0.3.0',
            child: Text('عن التطبيق'),
          ),
        ],
      ),
    );
  }
}
