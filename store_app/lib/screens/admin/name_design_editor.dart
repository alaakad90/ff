import 'package:flutter/material.dart';

import '../../models/name_design.dart';
import '../../models/product.dart';
import '../../widgets/product_gallery.dart';
import '../../widgets/product_image.dart';

const _colors = {
  'أسود': 0xFF1C1C1E,
  'أبيض': 0xFFFFFFFF,
  'ذهبي': 0xFFC9A227,
  'فضي': 0xFFB8BCC2,
  'بني': 0xFF6B4226,
  'أحمر': 0xFFD32F2F,
};

/// "الزبون يكتب اسم": المدير يسحب الاسم على الصورة لمكانه، ويختار الحجم واللون والخطوط.
class NameDesignEditor extends StatelessWidget {
  final Product product; // للصورة
  final NameDesign? design;
  final ValueChanged<NameDesign?> onChanged;

  const NameDesignEditor({super.key, required this.product, required this.design, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final d = design;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('الزبون يكتب اسم على المنتج'),
        subtitle: const Text('يشوفه مباشرة على الصورة بالخط اللي يختاره'),
        value: d != null,
        onChanged: (on) => onChanged(on ? const NameDesign() : null),
      ),
      if (d != null) ...[
        const Text('اسحب الاسم للمكان الصحيح على الصورة:'),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: productImageRatio,
          child: LayoutBuilder(
            builder: (context, box) {
              void move(Offset p) => onChanged(d.copyWith(
                    x: (p.dx / box.maxWidth).clamp(0.05, 0.95),
                    y: (p.dy / box.maxHeight).clamp(0.05, 0.95),
                  ));
              return GestureDetector(
                key: const ValueKey('name-position'),
                onTapDown: (e) => move(e.localPosition),
                // أفقي وعمودي سوا، حتى السحب يحرك الاسم وما ينزل الصفحة.
                onVerticalDragUpdate: (e) => move(e.localPosition),
                onHorizontalDragUpdate: (e) => move(e.localPosition),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(fit: StackFit.expand, children: [
                    ProductImage(product: product, iconSize: 64),
                    NameOnImage(design: d, text: 'الاسم', font: d.fonts.first),
                  ]),
                ),
              );
            },
          ),
        ),
        Row(children: [
          const Text('الحجم'),
          Expanded(
            child: Slider(
              value: d.size.clamp(0.04, 0.35),
              min: 0.04,
              max: 0.35,
              onChanged: (v) => onChanged(d.copyWith(size: v)),
            ),
          ),
        ]),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final MapEntry(key: name, value: color) in _colors.entries)
            ChoiceChip(
              avatar: CircleAvatar(backgroundColor: Color(color)),
              showCheckmark: false,
              label: Text(name),
              selected: d.color == color,
              onSelected: (_) => onChanged(d.copyWith(color: color)),
            ),
        ]),
        const SizedBox(height: 16),
        const Text('الخطوط اللي يختار منها الزبون:'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final font in nameFonts.keys)
            FilterChip(
              label: Text(font),
              selected: d.fonts.contains(font),
              onSelected: (on) {
                final fonts = [
                  for (final f in nameFonts.keys)
                    if (f == font ? on : d.fonts.contains(f)) f,
                ];
                if (fonts.isNotEmpty) onChanged(d.copyWith(fonts: fonts));
              },
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Text('أكثر عدد حروف: ${d.maxLength}'),
          Expanded(
            child: Slider(
              value: d.maxLength.toDouble().clamp(3, 40),
              min: 3,
              max: 40,
              divisions: 37,
              onChanged: (v) => onChanged(d.copyWith(maxLength: v.round())),
            ),
          ),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('الاسم إجباري'),
          value: d.required,
          onChanged: (v) => onChanged(d.copyWith(required: v)),
        ),
      ],
    ]);
  }
}
