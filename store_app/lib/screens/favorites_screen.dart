import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../services/store_repository.dart';
import '../state/favorites.dart';
import '../widgets/product_grid.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  late final Stream<List<Product>> _products = context.read<StoreRepository>().watchProducts();

  @override
  Widget build(BuildContext context) {
    final favorites = context.watch<Favorites>();
    return Scaffold(
      appBar: AppBar(title: const Text('المفضلة')),
      body: StreamBuilder<List<Product>>(
        stream: _products,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyMessage(icon: Icons.wifi_off, text: 'ما كدرنا نحمل المفضلة. تأكد من الإنترنت.');
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final byId = {for (final p in snapshot.data!) p.id: p};
          final products = [for (final id in favorites.ids) ?byId[id]];
          if (products.isEmpty) {
            return const EmptyMessage(
              icon: Icons.favorite_border,
              text: 'مفضلتك فارغة.\nاضغط القلب على أي منتج حتى تلكاه هنا.',
            );
          }
          final dropped = products.where(favorites.priceDropped).toList();
          return CustomScrollView(slivers: [
            if (dropped.isNotEmpty)
              SliverToBoxAdapter(
                child: Card(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: ListTile(
                    leading: const Icon(Icons.trending_down),
                    title: const Text('نزل السعر!'),
                    subtitle: Text(dropped.map((p) => '${p.name}: ${formatPrice(p.price)}').join('\n')),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            SliverProductGrid(products: products),
          ]);
        },
      ),
    );
  }
}
