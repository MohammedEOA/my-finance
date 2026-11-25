import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../ui/freelance_screen.dart' show forName;
import '../../state/freelance.dart';
import '../../util/format.dart';
import '../finance.dart';
import '../store.dart';
import '../text.dart';
import 'trip_screen.dart' show GroupMessageBox, TripScreen, editSessionTimes;
import 'widgets.dart';

/// Finished trips with their group messages; reopen or delete one.
class TripHistoryScreen extends StatelessWidget {
  const TripHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final app = context.watch<AppState>();
    final done = s.finished;
    const gold = Color(0xFF9A5F06);
    return Scaffold(
      appBar: AppBar(title: const Text('سجل المشاوير')),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          Section(
            title: 'مستحق ${forName(app.tripWeeklyName)} الآن',
            children: [
              Text(
                formatMoney(app.freelanceOwed),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: gold, fontWeight: FontWeight.w700),
              ),
              const Text('يشمل كل المشاوير وكل ما في العمل الحر. السداد الأسبوعي من صفحة «العمل الحر».'),
            ],
          ),
          if (done.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'لا توجد مشاوير منتهية بعد. عند الضغط على «وصلت» يُحفظ المشوار هنا.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final t in done)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: ExpansionTile(
                key: ValueKey(t.id),
                shape: const Border(),
                title: Text(
                  'مشوار ${t.no}${t.dests.map(s.districtName).where((e) => e.isNotEmpty).toSet().map((e) => ' — $e').join()}',
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${formatWhen(t.doneAt ?? t.createdAt)} · ${t.specs.map((e) => e.name).join('، ')}'),
                    if (t.doneAt != null)
                      Text('الجلسة ${clockText(t.doneAt!)} – ${t.sessionEnd == null ? '…' : clockText(t.sessionEnd!)}'),
                    const SizedBox(height: 4),
                    t.inSession
                        ? const Pill('● الجلسة جارية', Color(0xFF2E7D32))
                        : const Pill('انتهت', Color(0xFF5B6B7A)),
                  ],
                ),
                trailing: Text(formatMoney(t.remaining), style: const TextStyle(fontWeight: FontWeight.w700)),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                children: [
                  GroupMessageBox(label: 'الرسالة الأولى', text: t.groupMsg),
                  if (t.weekMsg.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    GroupMessageBox(label: 'الرسالة الثانية (الأسبوع)', text: t.weekMsg),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () async {
                          if (!await confirm(
                            context,
                            'إعادة فتح المشوار؟',
                            'يُلغى ما سُجّل له في العمل الحر، وتسجّله من جديد عند «وصلت».',
                            yes: 'إعادة فتح',
                          )) {
                            return;
                          }
                          await app.unrecordTrip(t);
                          await s.reopen(t);
                          if (context.mounted) {
                            Navigator.of(context)
                                .pushReplacement(MaterialPageRoute(builder: (_) => const TripScreen()));
                          }
                        },
                        child: const Text('إعادة فتح للتعديل'),
                      ),
                      OutlinedButton(
                        onPressed: () => editSessionTimes(context, t),
                        child: const Text('تصحيح أوقات الجلسة'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: () async {
                          if (await confirm(
                            context,
                            'حذف المشوار؟',
                            'يُحذف المشوار وما سُجّل له في العمل الحر. لا يمكن التراجع.',
                            yes: 'حذف',
                            danger: true,
                          )) {
                            await app.unrecordTrip(t);
                            await s.deleteTrip(t);
                          }
                        },
                        child: const Text('حذف'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
