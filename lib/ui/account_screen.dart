import 'package:flutter/material.dart' hide Text, InputDecoration;
import '../util/format.dart' show uiLocale;

import '../i18n/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../services/sync.dart';
import '../state/app_state.dart';
import 'widgets.dart';
import 'unsaved_guard.dart';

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
      status = 'آخر مزامنة ${DateFormat('d MMMM، h:mm a', uiLocale).format(sync.lastSync!)}';
    } else {
      status = 'لم تتم المزامنة بعد';
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text(context.watch<AppState>().nameOf(sync.username ?? '')),
            subtitle: Text('اسم الدخول: ${sync.username ?? ''}\nالاسم أعلاه هو ما تراه العائلة'),
            isThreeLine: true,
            trailing: TextButton(onPressed: () => editDisplayName(context), child: const Text('تغيير الاسم')),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: Icon(Icons.email_outlined, color: sync.email == null ? expenseColor : null),
            title: Text(sync.email ?? 'لا يوجد بريد للاسترجاع'),
            subtitle: Text(sync.email == null ? 'أضف بريداً ليمكنك استرجاع الرمز إن نسيته' : 'بريد استرجاع الرمز'),
            trailing: TextButton(
              onPressed: () => _editEmail(context),
              child: Text(sync.email == null ? 'إضافة' : 'تغيير'),
            ),
          ),
        ),
        if (sync.serverOutdated) ...[
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              leading: Icon(Icons.warning_amber, color: expenseColor),
              title: Text('قاعدة البيانات في السحابة تحتاج تحديثاً'),
              subtitle: Text('بعض الميزات الجديدة لن تُزامَن حتى يُشغَّل ملف التحديث في Supabase.'),
            ),
          ),
        ],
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
          'بياناتك تُحفظ على جوالك وتُرفع تلقائياً عند توفر الإنترنت. لو غيّرت جوالك، سجّل الدخول بنفس الحساب وستعود كل بياناتك.',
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
  final ok = await showFormDialog<bool>(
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
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_user, _email, _pass, _pass2]) {
      c.dispose();
    }
    super.dispose();
  }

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
    final err = _newAccount
        ? await sync.register(_user.text, _email.text, _pass.text)
        : await sync.login(_user.text, _pass.text);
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
              : 'سجّل الدخول لاسترجاع بياناتك من السحابة.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _user,
          textDirection: TextDirection.ltr,
          autocorrect: false,
          keyboardType: _newAccount ? TextInputType.text : TextInputType.emailAddress,
          decoration: InputDecoration(
            labelText: _newAccount ? 'اسم المستخدم' : 'اسم المستخدم أو البريد',
            helperText: _newAccount ? 'بالإنجليزي: حروف صغيرة وأرقام و _' : null,
            prefixIcon: const Icon(Icons.person_outline),
          ),
        ),
        if (_newAccount) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _email,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'البريد الإلكتروني',
              helperText: 'يصلك عليه كود لاسترجاع الرمز إن نسيته',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
        ],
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
        if (!_newAccount) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(initialLogin: _user.text.trim()))),
            child: const Text('نسيت الرمز السري؟'),
          ),
        ],
      ],
    );
  }
}

/// Two steps: send a code to the account's email, then enter it with a new password.
class ForgotPasswordScreen extends StatefulWidget {
  final String initialLogin;
  const ForgotPasswordScreen({super.key, this.initialLogin = ''});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _login = TextEditingController(text: widget.initialLogin);
  final _code = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  String? _email; // set once the code was sent
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_login, _code, _pass, _pass2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final (email, err) = await context.read<SyncService>().sendRecoveryCode(_login.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
      if (email != null) _email = email;
    });
  }

  Future<void> _reset() async {
    if (_pass.text != _pass2.text) {
      setState(() => _error = 'الرمزان غير متطابقين');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await context.read<SyncService>().resetWithCode(_email!, _code.text, _pass.text);
    if (!mounted) return;
    if (err == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تعيين الرمز الجديد ودخلت حسابك')));
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sent = _email != null;
    return Scaffold(
      appBar: AppBar(title: const Text('استرجاع الرمز السري')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!sent) ...[
            const Text('اكتب اسم المستخدم أو البريد، وسنرسل كوداً إلى بريدك المسجّل.'),
            const SizedBox(height: 16),
            TextField(
              controller: _login,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'اسم المستخدم أو البريد',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
          ] else ...[
            Text('أرسلنا كوداً إلى $_email. اكتبه هنا مع الرمز الجديد. (تفقّد مجلد الرسائل غير المرغوبة)'),
            const SizedBox(height: 16),
            TextField(
              controller: _code,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الكود من البريد', prefixIcon: Icon(Icons.pin_outlined)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pass,
              obscureText: true,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'الرمز الجديد', prefixIcon: Icon(Icons.lock_outline)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pass2,
              obscureText: true,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'تأكيد الرمز', prefixIcon: Icon(Icons.lock_outline)),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: const TextStyle(color: expenseColor)),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : (sent ? _reset : _send),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(sent ? 'تعيين الرمز الجديد' : 'إرسال الكود'),
            ),
          ),
          if (sent) TextButton(onPressed: _busy ? null : _send, child: const Text('إعادة إرسال الكود')),
        ],
      ),
    );
  }
}

/// Adds or changes the email used for password recovery.
Future<void> _editEmail(BuildContext context) async {
  final sync = context.read<SyncService>();
  final messenger = ScaffoldMessenger.of(context);
  final email = TextEditingController(text: sync.email ?? '');
  final ok = await showFormDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('بريد الاسترجاع'),
      content: TextField(
        controller: email,
        textDirection: TextDirection.ltr,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(labelText: 'البريد الإلكتروني'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إرسال كود')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final newEmail = email.text.trim().toLowerCase();
  final err = await sync.requestEmailChange(newEmail);
  if (err != null) {
    messenger.showSnackBar(SnackBar(content: Text(err)));
    return;
  }
  if (!context.mounted) return;
  final code = TextEditingController();
  final confirmed = await showFormDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('تأكيد البريد'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('أرسلنا كوداً إلى $newEmail'),
          const SizedBox(height: 12),
          TextField(
            controller: code,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'الكود'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد')),
      ],
    ),
  );
  if (confirmed != true) return;
  final err2 = await sync.confirmEmailChange(newEmail, code.text);
  messenger.showSnackBar(SnackBar(content: Text(err2 ?? 'تم حفظ بريد الاسترجاع')));
}

/// Changes the name family members see (the sign-in username does not change).
Future<void> editDisplayName(BuildContext context) async {
  final sync = context.read<SyncService>();
  final s = context.read<AppState>();
  final c = TextEditingController(text: s.people[sync.username ?? ''] ?? '');
  final name = await showFormDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('اسمك الظاهر للعائلة'),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'مثلاً: محمد'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
  if (name == null || !context.mounted) return;
  final err = await sync.setDisplayName(name);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'تم تغيير الاسم')));
  }
}
