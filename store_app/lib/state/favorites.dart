import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product.dart';

/// المفضلة: محفوظة على الجهاز، فتشتغل حتى بدون حساب. نحفظ ويا كل منتج سعره وقتها
/// حتى نبين للزبون إذا نزل.
class Favorites extends ChangeNotifier {
  static const _key = 'favorites';

  final Map<String, int> _prices = {}; // رقم المنتج ← سعره لما انضاف، الأقدم أول

  /// الأحدث أول.
  List<String> get ids => _prices.keys.toList().reversed.toList();

  bool contains(String productId) => _prices.containsKey(productId);

  bool priceDropped(Product product) => product.price < (_prices[product.id] ?? 0);

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final saved = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
      // اللي انضاف بينما نقرا المحفوظ يبقى.
      final added = Map.of(_prices);
      _prices
        ..clear()
        ..addAll(saved)
        ..addAll(added);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggle(Product product) async {
    if (_prices.remove(product.id) == null) _prices[product.id] = product.price;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(_prices));
    } catch (_) {}
  }
}

/// زر القلب.
class FavoriteButton extends StatelessWidget {
  final Product product;
  final bool onImage; // فوق الصورة: خلفية حتى يبين

  const FavoriteButton({super.key, required this.product, this.onImage = false});

  @override
  Widget build(BuildContext context) {
    final on = context.select<Favorites, bool>((f) => f.contains(product.id));
    return IconButton(
      tooltip: on ? 'شيل من المفضلة' : 'أضف للمفضلة',
      style: onImage
          ? IconButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
              padding: const EdgeInsets.all(6),
              minimumSize: const Size.square(36),
            )
          : null,
      iconSize: onImage ? 20 : 24,
      icon: Icon(on ? Icons.favorite : Icons.favorite_border,
          color: on ? Theme.of(context).colorScheme.secondary : null),
      onPressed: () => context.read<Favorites>().toggle(product),
    );
  }
}
