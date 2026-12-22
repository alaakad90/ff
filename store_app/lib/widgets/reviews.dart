import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/order.dart';
import '../models/product.dart';
import '../models/shop_options.dart';
import '../services/contact.dart';
import '../services/media_uploader.dart';
import '../services/note_attachments.dart';
import '../services/store_api.dart';
import '../services/store_repository.dart';

const starColor = Color(0xFFF5A623);

class Stars extends StatelessWidget {
  final double value;
  final double size;

  const Stars(this.value, {super.key, this.size = 18});

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${value.toStringAsFixed(1)} من 5',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 1; i <= 5; i++)
            Icon(
              value >= i - 0.25 ? Icons.star : (value >= i - 0.75 ? Icons.star_half : Icons.star_border),
              size: size,
              color: starColor,
            ),
        ]),
      );
}

/// تقييمات المنتج بصفحته. إذا ماكو تقييمات ما نقرا من قاعدة البيانات ولا يبين شي.
class ProductReviews extends StatefulWidget {
  final Product product;

  const ProductReviews({super.key, required this.product});

  @override
  State<ProductReviews> createState() => _ProductReviewsState();
}

class _ProductReviewsState extends State<ProductReviews> {
  late final Stream<List<Review>> _reviews =
      context.read<StoreRepository>().watchProductReviews(widget.product.id);
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    if (product.ratingCount == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 40),
      Text('تقييمات الزباين', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      Row(children: [
        Stars(product.rating),
        const SizedBox(width: 8),
        Text('${product.rating.toStringAsFixed(1)} (${product.ratingCount})'),
      ]),
      StreamBuilder<List<Review>>(
        stream: _reviews,
        builder: (context, snapshot) {
          final reviews = snapshot.data ?? const <Review>[];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final r in _all ? reviews : reviews.take(3)) ReviewTile(review: r),
            if (!_all && reviews.length > 3)
              TextButton(onPressed: () => setState(() => _all = true), child: Text('كل التقييمات (${reviews.length})')),
          ]);
        },
      ),
    ]);
  }
}

class ReviewTile extends StatelessWidget {
  final Review review;

  const ReviewTile({super.key, required this.review});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(review.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                const SizedBox(width: 8),
                Stars(review.stars.toDouble(), size: 15),
              ]),
              if (review.text.isNotEmpty) Text(review.text),
            ]),
          ),
          if (review.imageUrl.isNotEmpty)
            InkWell(
              onTap: () => openLink(review.imageUrl),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  review.imageUrl,
                  width: 64,
                  height: 64,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, size: 40),
                ),
              ),
            ),
        ]),
      );
}

/// أزرار "قيّم" لكل منتج بالطلب المستلم.
class ReviewOrderItems extends StatefulWidget {
  final StoreOrder order;

  const ReviewOrderItems({super.key, required this.order});

  @override
  State<ReviewOrderItems> createState() => _ReviewOrderItemsState();
}

class _ReviewOrderItemsState extends State<ReviewOrderItems> {
  late final _reviewed = {...widget.order.reviewed};

  Future<void> _review(OrderItem item) async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReviewSheet(order: widget.order, item: item),
    );
    if (sent != true || !mounted) return;
    setState(() => _reviewed.add(item.productId));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('شكراً! تقييمك يبين بعد ما يوافق عليه المتجر')));
  }

  @override
  Widget build(BuildContext context) {
    final items = {for (final i in widget.order.items) if (i.productId.isNotEmpty) i.productId: i}.values;
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text('شنو رأيك بالمنتجات؟', style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final item in items)
          ListTile(
            title: Text(item.name),
            trailing: _reviewed.contains(item.productId)
                ? const Text('قيّمته ✓')
                : TextButton.icon(
                    icon: const Icon(Icons.star_border),
                    label: const Text('قيّم'),
                    onPressed: () => _review(item),
                  ),
          ),
      ]),
    );
  }
}

class _ReviewSheet extends StatefulWidget {
  final StoreOrder order;
  final OrderItem item;

  const _ReviewSheet({required this.order, required this.item});

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  final _text = TextEditingController();
  int _stars = 0;
  String _imageUrl = '';
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await action();
    } catch (e) {
      _error = switch (e) {
        StoreApiException(:final message) || UploadException(:final message) => message,
        _ => 'صار خطأ. حاول مرة ثانية.',
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _photo() {
    final attachments = context.read<NoteAttachments>();
    _run(() async => _imageUrl = await attachments.pickImage(camera: false) ?? _imageUrl);
  }

  void _send() {
    final api = context.read<StoreApi>();
    final navigator = Navigator.of(context);
    _run(() async {
      await api.submitReview(
        widget.order,
        Review(productId: widget.item.productId, stars: _stars, text: _text.text.trim(), imageUrl: _imageUrl),
      );
      navigator.pop(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('قيّم ${widget.item.name}', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                tooltip: '$i نجوم',
                iconSize: 36,
                icon: Icon(i <= _stars ? Icons.star : Icons.star_border, color: starColor),
                onPressed: () => setState(() => _stars = i),
              ),
          ]),
          TextField(
            controller: _text,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'اكتب رأيك (اختياري)'),
          ),
          if (context.read<NoteAttachments>().enabled)
            OutlinedButton.icon(
              icon: Icon(_imageUrl.isEmpty ? Icons.add_a_photo_outlined : Icons.check),
              label: Text(_imageUrl.isEmpty ? 'أضف صورة (اختياري)' : 'انضافت الصورة'),
              onPressed: _busy ? null : _photo,
            ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error, style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || _stars == 0 ? null : _send,
            child: Text(_stars == 0 ? 'اختار النجوم' : 'أرسل التقييم'),
          ),
        ]),
      ),
    );
  }
}
