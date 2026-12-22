import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/shop_options.dart';
import '../../services/store_api.dart';
import '../../services/store_repository.dart';
import '../../widgets/product_grid.dart';
import '../../widgets/reviews.dart';

/// التقييمات: الجديدة أول، وما تبين للزباين إلا بعد الموافقة.
class ReviewsTab extends StatefulWidget {
  const ReviewsTab({super.key});

  @override
  State<ReviewsTab> createState() => _ReviewsTabState();
}

class _ReviewsTabState extends State<ReviewsTab> {
  late final Stream<List<Review>> _reviews = context.read<StoreRepository>().watchReviews();
  final _busy = <String>{};

  Future<void> _moderate(Review review, bool approve) async {
    final api = context.read<StoreApi>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy.add(review.id));
    try {
      await api.moderateReview(review.id, approve: approve);
    } on StoreApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('ما كدرنا نحفظ')));
    } finally {
      if (mounted) setState(() => _busy.remove(review.id));
    }
  }

  Future<void> _delete(Review review) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف التقييم؟'),
        content: Text('راح ينحذف تقييم ${review.name} نهائياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لا')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('احذف')),
        ],
      ),
    );
    if (ok == true && mounted) await _moderate(review, false);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Review>>(
        stream: _reviews,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyMessage(icon: Icons.error_outline, text: 'ما كدرنا نحمل التقييمات');
          }
          final all = snapshot.data;
          if (all == null) return const Center(child: CircularProgressIndicator());
          if (all.isEmpty) {
            return const EmptyMessage(
              icon: Icons.star_border,
              text: 'ماكو تقييمات بعد. الزبون يقيّم بعد ما تصير حالة طلبه "تم التسليم".',
            );
          }
          final reviews = [...all.where((r) => !r.approved), ...all.where((r) => r.approved)];
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: reviews.length,
            itemBuilder: (context, i) {
              final r = reviews[i];
              final busy = _busy.contains(r.id);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(r.productName, style: Theme.of(context).textTheme.titleSmall),
                    ReviewTile(review: r),
                    Row(children: [
                      Expanded(child: Text(r.approved ? 'ظاهر للزباين ✓' : 'ينتظر موافقتك')),
                      TextButton(onPressed: busy ? null : () => _delete(r), child: const Text('حذف')),
                      if (!r.approved)
                        TextButton(onPressed: busy ? null : () => _moderate(r, true), child: const Text('وافق')),
                    ]),
                  ]),
                ),
              );
            },
          );
        },
      );
}
