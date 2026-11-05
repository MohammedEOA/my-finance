import 'package:flutter/material.dart';

import 'accounts_screen.dart';
import 'categories_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(children: [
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
        const ListTile(
          enabled: false,
          leading: Icon(Icons.handshake_outlined),
          title: Text('الديون'),
          subtitle: Text('قريباً في التحديث القادم'),
        ),
        const ListTile(
          enabled: false,
          leading: Icon(Icons.family_restroom),
          title: Text('المساحة العائلية والمزامنة'),
          subtitle: Text('قريباً'),
        ),
        const AboutListTile(
          icon: Icon(Icons.info_outline),
          applicationName: 'مالي',
          applicationVersion: '0.1.0',
          child: Text('عن التطبيق'),
        ),
      ]),
    );
  }
}
