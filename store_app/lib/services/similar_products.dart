import '../models/product.dart';
import 'recommendations.dart' show normalizeArabic;

/// كلمات ما تفيد بالمقارنة.
const _stopWords = {'مع', 'من', 'في', 'الي', 'او', 'عن'};

/// كلمات الاسم بعد توحيد الكتابة وبدون "ال" التعريف، حتى "الساعة" تطابق "ساعه".
Set<String> _words(String text) => {
      for (final word in normalizeArabic(text).split(RegExp(r'[\s\-_،,.()/+]+')))
        if (word.length > 1 && !_stopWords.contains(word))
          word.startsWith('ال') && word.length > 4 ? word.substring(2) : word,
    };

/// نفس الكلمة، أو بعدها تنكتب (3 حروف وأكثر من بدايتها).
bool _sameWord(String typed, String word) => word == typed || (typed.length >= 3 && word.startsWith(typed));

/// منتجات تشبه المنتج الجديد، حتى المدير ينسخ تفاصيلها: الأقرب بالاسم أول، ونفس القسم يتقدم
/// إذا تساووا. إذا ماكو اسم مشابه والقسم مختار، نقترح من نفس القسم.
List<Product> similarProducts({
  required String name,
  required List<Product> catalog,
  String categoryId = '',
  int limit = 3,
}) {
  final typed = _words(name);
  bool sameCategory(Product p) => categoryId.isNotEmpty && p.categoryId == categoryId;

  final scored = <(Product, double)>[];
  for (final product in catalog) {
    final words = _words(product.name);
    final matches = typed.where((t) => words.any((w) => _sameWord(t, w))).length;
    if (matches == 0) continue;
    // عدد الكلمات المشتركة أول، وبعدها القسم، وبعدها الاسم الأقصر (الأقرب للمكتوب).
    scored.add((product, matches + (sameCategory(product) ? 0.5 : 0) + 0.4 * matches / words.length));
  }
  if (scored.isEmpty) return catalog.where(sameCategory).take(limit).toList();
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (product, _) in scored.take(limit)) product];
}
