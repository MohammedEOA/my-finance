import 'dart:io';

import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

/// Built-in backgrounds for shopping lists: a name and a hue (null = plain).
const listBackgrounds = <(String, Color?)>[
  ('بدون', null),
  ('أخضر', Color(0xFF43A047)),
  ('أزرق', Color(0xFF1E88E5)),
  ('وردي', Color(0xFFD81B60)),
  ('برتقالي', Color(0xFFFB8C00)),
  ('بنفسجي', Color(0xFF8E24AA)),
  ('فيروزي', Color(0xFF00897B)),
  ('بني', Color(0xFF8D6E63)),
];

BoxDecoration? listBgDecoration(BuildContext context, int style, String? image) {
  final surface = Theme.of(context).colorScheme.surface;
  if (image != null && File(image).existsSync()) {
    return BoxDecoration(
      image: DecorationImage(
        image: FileImage(File(image)),
        fit: BoxFit.cover,
        // Faded so the list stays easy to read.
        colorFilter: ColorFilter.mode(surface.withValues(alpha: 0.72), BlendMode.srcOver),
      ),
    );
  }
  final hue = listBackgrounds[style % listBackgrounds.length].$2;
  if (hue == null) return null;
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [hue.withValues(alpha: 0.22), hue.withValues(alpha: 0.07)],
    ),
  );
}

/// Paints the chosen background of the shopping list on screen, so each
/// family list looks different and is not confused with another.
class ListBackground extends StatelessWidget {
  final Widget child;
  const ListBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final id = s.listSpaceId;
    final deco = listBgDecoration(context, s.listBgStyle(id), s.listBgImage(id));
    return deco == null ? child : DecoratedBox(decoration: deco, child: child);
  }
}

/// Picks the background of the current list (only on this phone).
Future<void> pickListBackground(BuildContext context) => showModalBottomSheet(
  context: context,
  builder: (c) {
    final s = c.watch<AppState>();
    final id = s.listSpaceId;
    final name = s.spaces.where((x) => x.id == id).firstOrNull?.name ?? '';
    final current = s.listBgStyle(id);
    final image = s.listBgImage(id);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('خلفية قائمة «$name»', style: Theme.of(c).textTheme.titleMedium),
            const Text('تظهر على جوالك فقط، ولا تتغير عند بقية الأعضاء.'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var k = 0; k < listBackgrounds.length; k++)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      await s.setListBg(id, style: k, clearImage: true);
                      if (image != null) _deleteFile(image);
                    },
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: (listBgDecoration(c, k, null) ?? const BoxDecoration()).copyWith(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: image == null && k == current
                              ? Theme.of(c).colorScheme.primary
                              : Theme.of(c).colorScheme.outlineVariant,
                          width: image == null && k == current ? 3 : 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(listBackgrounds[k].$1, style: const TextStyle(fontSize: 12)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.image_outlined),
              label: const Text('صورة من الجوال'),
              onPressed: () async {
                final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
                if (picked == null) return;
                final dir = await getApplicationDocumentsDirectory();
                final path = '${dir.path}/bg-${id.hashCode}-${DateTime.now().millisecondsSinceEpoch}.jpg';
                await File(picked.path).copy(path);
                if (image != null) _deleteFile(image);
                await s.setListBg(id, image: path);
              },
            ),
            if (image != null)
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const Text('حذف الصورة'),
                onPressed: () async {
                  await s.setListBg(id, clearImage: true);
                  _deleteFile(image);
                },
              ),
          ],
        ),
      ),
    );
  },
);

void _deleteFile(String path) {
  try {
    File(path).deleteSync();
  } catch (_) {}
}
