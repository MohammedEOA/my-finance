import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../services/sync.dart';
import 'widgets.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    return Scaffold(
      appBar: AppBar(title: const Text('الحساب والمزامنة')),
      body: !sync.configured
          ? const EmptyHint(icon: Icons.cloud_off, text: 'المزامنة غير مهيأة في هذه النسخة بعد')
          : sync.signedIn
          ? const _SignedIn()
          : const _SignInForm(),
    );
  }
}

class _SignedIn extends StatelessWidget {
  const _SignedIn();

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    final theme = Theme.of(context);
    String status;
    if (sync.syncing) {
      status = 'جارٍ المزامنة...';
    } else if (sync.error != null) {
      status = sync.error!;
    } else if (sync.lastSync != null) {
      status = 'آخر مزامنة ${DateFormat('d MMMM، h:mm a', 'ar').format(sync.lastSync!)}';
    } else {
      status = 'لم تتم المزامنة بعد';
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(sync.username ?? ''),
            subtitle: const Text('مسجّل الدخول'),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  sync.error != null ? Icons.cloud_off : Icons.cloud_done_outlined,
                  color: sync.error != null ? expenseColor : incomeColor,
                ),
                title: Text(status),
                subtitle: sync.pending > 0 ? Text('${sync.pending} تغيير بانتظار الرفع') : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: FilledButton.icon(
                  onPressed: sync.syncing ? null : sync.sync,
                  icon: sync.syncing
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync),
                  label: const Text('مزامنة الآن'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'بياناتك تُحفظ على جوالك وتُرفع تلقائياً عند توفر الإنترنت. لو غيّرت جوالك، سجّل الدخول بنفس الاسم والرمز وستعود كل بياناتك.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.password),
          label: const Text('تغيير الرمز السري'),
          onPressed: () => _changePassword(context),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: const Text('تسجيل الخروج'),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('تسجيل الخروج؟'),
                content: const Text(
                  'ستُمسح البيانات من هذا الجوال فقط، وتبقى محفوظة في حسابك وتعود عند الدخول مرة أخرى.',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('خروج')),
                ],
              ),
            );
            if (ok != true || !context.mounted) return;
            final err = await context.read<SyncService>().logout();
            if (err != null && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
            }
          },
        ),
      ],
    );
  }
}

Future<void> _changePassword(BuildContext context) async {
  final a = TextEditingController(), b = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('تغيير الرمز السري'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: a,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'الرمز الجديد'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: b,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'تأكيد الرمز'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final err = a.text != b.text ? 'الرمزان غير متطابقين' : await context.read<SyncService>().changePassword(a.text);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'تم تغيير الرمز')));
  }
}

class _SignInForm extends StatefulWidget {
  const _SignInForm();

  @override
  State<_SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<_SignInForm> {
  bool _newAccount = true;
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  Future<void> _submit() async {
    final sync = context.read<SyncService>();
    if (_newAccount && _pass.text != _pass2.text) {
      setState(() => _error = 'الرمزان غير متطابقين');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = _newAccount ? await sync.register(_user.text, _pass.text) : await sync.login(_user.text, _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('حساب جديد')),
            ButtonSegment(value: false, label: Text('لدي حساب')),
          ],
          selected: {_newAccount},
          onSelectionChanged: (v) => setState(() {
            _newAccount = v.first;
            _error = null;
          }),
        ),
        const SizedBox(height: 16),
        Text(
          _newAccount
              ? 'أنشئ حساباً لتُحفظ بياناتك في السحابة وتشاركها مع عائلتك. ما سجّلته على هذا الجوال سيُرفع إلى حسابك.'
              : 'سجّل الدخول لاسترجاع بياناتك من السحابة. لو نسيت الرمز، يعيّن لك مدير المشروع رمزاً جديداً.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _user,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'اسم المستخدم',
            helperText: 'بالإنجليزي: حروف صغيرة وأرقام و _',
            prefixIcon: Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pass,
          obscureText: _hide,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText: 'الرمز السري',
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _hide = !_hide),
            ),
          ),
        ),
        if (_newAccount) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _pass2,
            obscureText: _hide,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'تأكيد الرمز السري', prefixIcon: Icon(Icons.lock_outline)),
          ),
          const SizedBox(height: 8),
          const Text('لو نسيت الرمز لاحقاً، يمكن لمدير المشروع (أنت) تعيين رمز جديد لأي حساب من لوحة Supabase.'),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: const TextStyle(color: expenseColor)),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_newAccount ? 'إنشاء الحساب' : 'دخول'),
          ),
        ),
      ],
    );
  }
}
