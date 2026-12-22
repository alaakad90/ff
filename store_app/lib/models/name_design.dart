import 'package:flutter/services.dart';

import 'product.dart';

/// الاسم والخط ينرسلون ويا اختيارات المنتج بهالأسماء (السيرفر يعرفهم بنفس الأسماء).
const nameTextOption = 'الاسم على المنتج';
const nameFontOption = 'خط الاسم';

/// الخطوط المتوفرة: الاسم اللي يشوفه الزبون ← ملف الخط. كلها مجانية (رخصة OFL).
const nameFonts = {
  'رقعة': 'ArefRuqaa',
  'نسخ': 'Amiri',
  'كوفي': 'ReemKufi',
  'عريض': 'Rakkas',
  'ناعم': 'Lemonada',
};

final _loadedFonts = <String, Future<void>>{};

/// الخطوط تتحمل بس من نحتاجها، حتى الموقع يفتح بسرعة.
Future<void> loadNameFont(String name) {
  final family = nameFonts[name];
  if (family == null) return Future.value();
  return _loadedFonts[family] ??=
      (FontLoader(family)..addFont(rootBundle.load('assets/name_fonts/$family.ttf'))).load();
}

/// إعدادات الكتابة على المنتج: وين يبين الاسم على الصورة، لونه، والخطوط اللي يختار منها الزبون.
class NameDesign {
  final int maxLength;
  final List<String> fonts; // من nameFonts
  final bool required;
  final double x; // مركز الاسم على الصورة، من 0 (يسار) لـ 1 (يمين)
  final double y;
  final double size; // حجم الخط نسبةً لعرض الصورة
  final int color; // ARGB

  const NameDesign({
    this.maxLength = 20,
    this.fonts = const ['رقعة', 'نسخ', 'كوفي', 'عريض', 'ناعم'],
    this.required = false,
    this.x = 0.5,
    this.y = 0.5,
    this.size = 0.12,
    this.color = 0xFF1C1C1E,
  });

  static NameDesign? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final fonts = [
      for (final f in raw['fonts'] as List? ?? const [])
        if (nameFonts.containsKey(f)) f as String,
    ];
    if (fonts.isEmpty) return null;
    double fraction(String key, double fallback) => ((raw[key] as num?)?.toDouble() ?? fallback).clamp(0.0, 1.0);
    return NameDesign(
      maxLength: ((raw['maxLength'] as num?)?.toInt() ?? 20).clamp(1, 60),
      fonts: fonts,
      required: raw['required'] == true,
      x: fraction('x', 0.5),
      y: fraction('y', 0.5),
      size: fraction('size', 0.12),
      color: (raw['color'] as num?)?.toInt() ?? 0xFF1C1C1E,
    );
  }

  Map<String, dynamic> toMap() => {
        'maxLength': maxLength,
        'fonts': fonts,
        'required': required,
        'x': x,
        'y': y,
        'size': size,
        'color': color,
      };

  NameDesign copyWith({
    int? maxLength,
    List<String>? fonts,
    bool? required,
    double? x,
    double? y,
    double? size,
    int? color,
  }) =>
      NameDesign(
        maxLength: maxLength ?? this.maxLength,
        fonts: fonts ?? this.fonts,
        required: required ?? this.required,
        x: x ?? this.x,
        y: y ?? this.y,
        size: size ?? this.size,
        color: color ?? this.color,
      );
}

/// الاسم والخط صالحين لهذا المنتج (لإعادة الطلب). null إذا الاختيار مو من حقول الكتابة.
bool? nameOptionValid(Product product, String option, String value) {
  if (option != nameTextOption && option != nameFontOption) return null;
  final design = product.nameDesign;
  if (design == null) return false;
  return option == nameTextOption ? value.length <= design.maxLength : design.fonts.contains(value);
}
