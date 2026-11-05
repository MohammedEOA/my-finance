import 'package:flutter/material.dart';

import '../util/format.dart';

class ColorPicker extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const ColorPicker({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final c in appColors)
          InkWell(
            onTap: () => onChanged(c),
            customBorder: const CircleBorder(),
            child: CircleAvatar(
              radius: 16,
              backgroundColor: Color(c),
              child: c == value ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
            ),
          ),
      ]);
}

class IconPicker extends StatelessWidget {
  final String value;
  final int color;
  final ValueChanged<String> onChanged;
  const IconPicker({super.key, required this.value, required this.color, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (final e in appIcons.entries)
          IconButton(
            isSelected: e.key == value,
            style: IconButton.styleFrom(
              backgroundColor: e.key == value ? Color(color).withValues(alpha: 0.2) : null,
            ),
            icon: Icon(e.value, color: Color(color)),
            onPressed: () => onChanged(e.key),
          ),
      ]);
}
