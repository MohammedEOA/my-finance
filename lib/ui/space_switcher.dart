import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

/// AppBar action that shows the current space and lets you switch.
/// Hidden until a family space exists.
class SpaceSwitcher extends StatelessWidget {
  const SpaceSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    // Family spaces used only for the shared shopping lists are not offered here.
    final spaces = s.spaces.where((sp) => !sp.isFamily || s.hasMoneyData(sp.id)).toList();
    if (spaces.length < 2) return const SizedBox.shrink();
    final current = s.currentSpace;
    return PopupMenuButton<String>(
      tooltip: tr('تبديل المساحة'),
      initialValue: current.id,
      onSelected: (id) => context.read<AppState>().switchSpace(id),
      itemBuilder: (_) => [
        for (final sp in spaces)
          PopupMenuItem(
            value: sp.id,
            child: Row(
              children: [
                Icon(sp.isFamily ? Icons.family_restroom : Icons.person_outline),
                const SizedBox(width: 12),
                Text(sp.name),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Chip(
          avatar: Icon(current.isFamily ? Icons.family_restroom : Icons.person_outline, size: 18),
          label: Text(current.name),
        ),
      ),
    );
  }
}
