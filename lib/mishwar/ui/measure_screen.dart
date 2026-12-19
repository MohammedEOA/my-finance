import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../../util/format.dart';
import '../device.dart' show resolveShort;
import '../geo.dart';
import '../models.dart';
import '../store.dart';
import 'widgets.dart';
import '../../ui/unsaved_guard.dart';

/// Trips with no distance: each place they need (where I set off, each
/// specialist, each customer), the missing ones added by hand, then measured again.
class MissingDistanceScreen extends StatefulWidget {
  final List<String> tripIds;
  final String title;
  const MissingDistanceScreen({super.key, required this.tripIds, this.title = 'مشاوير بلا مسافة'});

  @override
  State<MissingDistanceScreen> createState() => _MissingDistanceScreenState();
}

class _MissingDistanceScreenState extends State<MissingDistanceScreen> {
  final _busy = <String>{};
  final _failed = <String>{};

  @override
  Widget build(BuildContext context) {
    final s = context.watch<MishwarStore>();
    final trips = [for (final id in widget.tripIds) ?s.trips.where((t) => t.id == id).firstOrNull];
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.only(top: 6, bottom: 32),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('أضف الموقع الناقص (✗) بلصق رابط خرائط، ثم اضغط «احسب المسافة» (يحتاج الإنترنت).'),
          ),
          for (final t in trips) _trip(context, s, t),
        ],
      ),
    );
  }

  Widget _trip(BuildContext context, MishwarStore s, Trip t) {
    final theme = Theme.of(context);
    Widget place(String label, LatLng? loc, Future<void> Function(LatLng, String) set, {List<StartPlace>? saved}) =>
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            loc == null ? Icons.cancel_outlined : Icons.check_circle_outline,
            color: loc == null ? theme.colorScheme.error : const Color(0xFF2E7D32),
          ),
          title: Text(label),
          subtitle: loc == null ? const Text('لا موقع') : null,
          trailing: TextButton(
            onPressed: () async {
              final got = await _askPlace(context, label, saved: saved);
              if (got != null) await set(got.$1, got.$2);
            },
            child: Text(loc == null ? 'أضف' : 'غيّر'),
          ),
        );
    return Section(
      title: 'مشوار ${t.no} · ${formatShortDate(t.doneAt ?? t.createdAt)}',
      children: [
        place('مكان الانطلاق', t.startLoc, (l, _) async {
          t.startLoc = l;
          await s.save(now: true);
        }, saved: s.places.where((p) => p.loc != null).toList()),
        for (final x in t.specs)
          place('المختص: ${x.name}', s.pickLoc(x), (l, raw) async {
            final sp = s.specialist(x.sid);
            if (sp != null && sp.loc == null) {
              sp.loc = l; // their usual place, kept for next time
            } else {
              x.from = l; // somewhere else this time
            }
            await s.save(now: true);
          }),
        for (final d in t.dests)
          place('العميل${s.districtName(d).isEmpty ? '' : ' — ${s.districtName(d)}'}', d.loc, (l, raw) async {
            d.loc = l;
            if (raw.isNotEmpty) d.locRaw = raw;
            await s.save(now: true);
          }),
        if (t.km > 0 && MishwarStore.lacksDistance(t))
          Text(
            'المسافة جزئية: ${t.km.toStringAsFixed(1)} كم (مقطع لم يُحسب بعد)',
            style: const TextStyle(color: Color(0xFF9A5F06), fontWeight: FontWeight.w600),
          )
        else if (t.km > 0)
          Text(
            'المسافة: ${t.km.toStringAsFixed(1)} كم ✓',
            style: const TextStyle(color: Color(0xFF2E7D32), fontWeight: FontWeight.w600),
          ),
        if (_failed.contains(t.id))
          Text(
            'لم تكتمل: تحقق من الإنترنت أو أضف الموقع الناقص (ما حُسب قبل يبقى).',
            style: TextStyle(color: theme.colorScheme.error),
          ),
        FilledButton.tonalIcon(
          onPressed: _busy.contains(t.id)
              ? null
              : () async {
                  setState(() {
                    _busy.add(t.id);
                    _failed.remove(t.id);
                  });
                  final ok = await s.remeasure(t);
                  if (!mounted) return;
                  setState(() {
                    _busy.remove(t.id);
                    if (!ok) _failed.add(t.id);
                  });
                },
          icon: _busy.contains(t.id)
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.route_outlined, size: 18),
          label: const Text('احسب المسافة'),
        ),
      ],
    );
  }
}

/// A place: one of the saved start places, or a pasted Maps link (or coordinates).
Future<(LatLng, String)?> _askPlace(BuildContext context, String label, {List<StartPlace>? saved}) async {
  final link = TextEditingController();
  String? error;
  var busy = false;
  return showFormSheet<(LatLng, String)>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(c).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(label, style: Theme.of(c).textTheme.titleMedium),
            for (final p in saved ?? const <StartPlace>[])
              OutlinedButton(onPressed: () => Navigator.pop(c, (p.loc!, p.raw)), child: Text(p.name)),
            TextField(
              controller: link,
              autofocus: saved == null || saved.isEmpty,
              decoration: const InputDecoration(labelText: 'رابط الموقع (خرائط قوقل) أو الإحداثيات'),
            ),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final raw = link.text.trim();
                      set(() {
                        busy = true;
                        error = null;
                      });
                      final l = parseLoc(raw) ?? await resolveShort(raw);
                      if (!c.mounted) return;
                      if (l == null) {
                        set(() {
                          busy = false;
                          error = 'لم أجد موقعاً في الرابط';
                        });
                        return;
                      }
                      Navigator.pop(c, (l, raw));
                    },
              child: Text(busy ? 'جارٍ القراءة…' : 'استخدم هذا الموقع'),
            ),
          ],
        ),
      ),
    ),
  );
}
