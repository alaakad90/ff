import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../screens/product_screen.dart';
import '../state/cart.dart';
import '../state/favorites.dart';
import '../theme.dart';
import 'price_tag.dart';
import 'product_image.dart';
import 'reviews.dart' show starColor;

void showAddedToCart(BuildContext context, Product product) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('انضاف "${product.name}" للسلة'),
      duration: const Duration(seconds: 1),
    ));
}

void showStockLimit(BuildContext context, Product product) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('باقي ${product.maxQuantity} بس من "${product.name}"، وبسلتك ${context.read<Cart>().quantityOf(product)}')));
}

/// "باقي 3" إذا الكمية قليلة، أو "نفدت الكمية". null إذا أكو هواية أو المدير ما محدد كمية.
String? stockLabel(Product product) => switch (product.stock) {
      null => null,
      <= 0 => 'نفدت الكمية',
      <= 5 => 'باقي ${product.stock}',
      _ => null,
    };

const _labelStyle = TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700);

class _ImageLabel extends StatelessWidget {
  final Color color;
  final Widget child;

  const _ImageLabel({required this.color, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: child,
      );
}

/// شبكة منتجات داخل CustomScrollView.
class SliverProductGrid extends StatelessWidget {
  final List<Product> products;

  const SliverProductGrid({super.key, required this.products});

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      sliver: SliverGrid.builder(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.68,
        ),
        itemCount: products.length,
        itemBuilder: (context, i) => ProductCard(product: products[i]),
      ),
    );
  }
}

class ProductCard extends StatelessWidget {
  final Product product;
  // بالعروض الذكية نفس المنتج ممكن يبين مرتين بنفس الصفحة، فبلا Hero هناك.
  final bool hero;

  const ProductCard({super.key, required this.product, this.hero = true});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ProductScreen(product: product)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProductImage(product: product, hero: hero),
                  if (product.onSale)
                    PositionedDirectional(
                      top: 8,
                      start: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: brandRed,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'خصم ${product.discountPercent}%',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  PositionedDirectional(top: 4, end: 4, child: FavoriteButton(product: product, onImage: true)),
                  if (product.ratingCount > 0)
                    PositionedDirectional(
                      bottom: 8,
                      start: 8,
                      child: _ImageLabel(
                        color: Colors.black54,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.star, size: 13, color: starColor),
                          const SizedBox(width: 3),
                          Text(product.rating.toStringAsFixed(1), style: _labelStyle),
                        ]),
                      ),
                    ),
                  if (stockLabel(product) case final label?)
                    PositionedDirectional(
                      bottom: 8,
                      end: 8,
                      child: _ImageLabel(
                        color: product.soldOut ? Colors.black87 : brandRed,
                        child: Text(label, style: _labelStyle),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Text(
                product.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 6),
                      child: PriceTag(
                        product: product,
                        showBadge: false,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.secondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'أضف للسلة',
                    iconSize: 20,
                    icon: const Icon(Icons.add_shopping_cart),
                    onPressed: product.soldOut ? null : () {
                      // منتج بيه خيارات إجبارية (مثل اللون): يفتح صفحته حتى الزبون يختار.
                      if (product.needsChoices) {
                        Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => ProductScreen(product: product)));
                        return;
                      }
                      final cart = context.read<Cart>();
                      if (!cart.canAdd(product)) return showStockLimit(context, product);
                      cart.add(product);
                      showAddedToCart(context, product);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;

  const EmptyMessage({super.key, required this.icon, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
