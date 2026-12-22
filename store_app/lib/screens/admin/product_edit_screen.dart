import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/content.dart';
import '../../models/product.dart';
import '../../services/media_uploader.dart';
import '../../services/similar_products.dart';
import '../../services/store_repository.dart';
import '../../widgets/media_url_field.dart';
import '../../widgets/price_tag.dart';
import '../../widgets/product_image.dart';
import '../product_screen.dart';
import 'content_editors.dart' show validateHttpsUrl;
import 'product_options_editor.dart';

class ProductEditScreen extends StatefulWidget {
  /// null يعني منتج جديد.
  final Product? product;

  const ProductEditScreen({super.key, this.product});

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.product?.name);
  late final _description = TextEditingController(text: widget.product?.description);
  late final _price = TextEditingController(text: widget.product?.price.toString());
  late final _oldPrice = TextEditingController(
    text: (widget.product?.onSale ?? false) ? widget.product!.oldPrice.toString() : '',
  );
  late final _imageUrl = TextEditingController(text: widget.product?.imageUrl);
  late String _categoryId = widget.product?.categoryId ?? '';
  late bool _available = widget.product?.available ?? true;
  late final _options = [for (final o in widget.product?.options ?? const <ProductOption>[]) OptionDraft.from(o)];
  bool _saving = false;

  // للمنتج الجديد: كل المنتجات (حتى المخفية)، حتى نقترح منتج مشابه تنسخ تفاصيله.
  List<Product> _catalog = const [];
  StreamSubscription<List<Product>>? _catalogSub;
  Product? _copied; // آخر منتج انسخت تفاصيله

  bool get _isNew => widget.product == null;

  @override
  void initState() {
    super.initState();
    if (!_isNew) return;
    _catalogSub = context.read<StoreRepository>().watchProducts(includeHidden: true).listen(
          (products) => setState(() => _catalog = products),
          onError: (_) {}, // الاقتراحات إضافة بس: بدونها الصفحة تشتغل عادي
        );
  }

  @override
  void dispose() {
    _catalogSub?.cancel();
    _name.dispose();
    _description.dispose();
    _price.dispose();
    _oldPrice.dispose();
    _imageUrl.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  static int _number(String text) => int.tryParse(text.replaceAll(',', '').trim()) ?? 0;

  /// إذا نزّلت السعر وما كتبت "السعر قبل التخفيض"، السعر القديم يبين مشطوب بنفسه.
  Product get _draft {
    final price = _number(_price.text);
    return Product(
        id: widget.product?.id ?? '',
        name: _name.text.trim(),
        description: _description.text.trim(),
        price: price,
        oldPrice: saleOldPrice(
          previousPrice: widget.product?.price,
          newPrice: price,
          enteredOldPrice: _number(_oldPrice.text),
        ),
        categoryId: _categoryId,
        imageUrl: _imageUrl.text.trim(),
        available: _available,
        options: [for (final o in _options) o.toOption()],
      );
  }

  static String _optionsKey(List<ProductOption> options) => jsonEncode([for (final o in options) o.toMap()]);

  /// ينسخ تفاصيل منتج مشابه: السعر والقسم والوصف والخيارات. الاسم والصورة يبقون للمنتج الجديد.
  /// اللي كتبه المدير بإيده ما ينمسح: نعبي الفارغ، أو اللي جاي من نسخة قبلها وما تغير.
  void _copyFrom(Product source) {
    final last = _copied;
    void fill(TextEditingController field, String value, String? lastValue) {
      if (field.text.trim().isEmpty || field.text == lastValue) field.text = value;
    }

    final keptOptions = _options.isNotEmpty &&
        (_options.any((o) => o.newChoice.text.trim().isNotEmpty) ||
            last == null ||
            _optionsKey(_draft.options) != _optionsKey(last.options));
    setState(() {
      fill(_price, source.price.toString(), last?.price.toString());
      fill(_description, source.description, last?.description);
      if (_categoryId.isEmpty || _categoryId == last?.categoryId) _categoryId = source.categoryId;
      if (!keptOptions) {
        for (final o in _options) {
          o.dispose();
        }
        _options
          ..clear()
          ..addAll(source.options.map(OptionDraft.from));
      }
      _copied = source;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(keptOptions
            ? 'انسخت تفاصيل "${source.name}"، وبقت الخيارات اللي كتبتها إنت'
            : 'انسخت تفاصيل "${source.name}". راجعها وغيّر اللي تريده'),
      ));
  }

  Future<void> _run(Future<void> Function() action, String error) async {
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  /// يتأكد من الحقول قبل الحفظ أو المعاينة.
  bool _validate() {
    // اختيار مكتوب وما انضغط عليه "+": نضيفه بدال ما يضيع.
    for (final o in _options) {
      o.addPending();
    }
    setState(() {});
    return _formKey.currentState!.validate();
  }

  void _save() {
    if (_validate()) _saveProduct(_draft);
  }

  void _saveProduct(Product product) =>
      _run(() => context.read<StoreRepository>().saveProduct(product), 'ما كدرنا نحفظ المنتج');

  /// يفتح صفحة المنتج مثل ما يشوفها الزبون، باللي مكتوب هسه وقبل ما ينحفظ شي.
  Future<void> _preview() async {
    if (!_validate()) return;
    FocusScope.of(context).unfocus();
    final product = _draft;
    final publish = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProductScreen(product: product, preview: true)),
    );
    if (publish == true && mounted) _saveProduct(product.copyWith(available: true));
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف المنتج؟'),
        content: Text('راح ينحذف "${widget.product!.name}" نهائياً.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لا')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('احذف')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _run(
      () => context.read<StoreRepository>().deleteProduct(widget.product!.id),
      'ما كدرنا نحذف المنتج',
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<List<Category>>();
    final similar = _isNew
        ? similarProducts(name: _name.text, categoryId: _categoryId, catalog: _catalog)
        : const <Product>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'منتج جديد' : 'تعديل المنتج'),
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: 'حذف',
              icon: const Icon(Icons.delete_outline),
              onPressed: _saving ? null : _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        // مو ListView: الحقول اللي برا الشاشة لازم تبقى موجودة حتى ينفحصن كلهن.
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 1.6,
              child: ProductImage(
                product: _draft,
                iconSize: 64,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم المنتج'),
              onChanged: (_) => setState(() {}), // الاقتراحات تتحدث ويا الكتابة
              validator: (v) => (v == null || v.trim().isEmpty) ? 'اكتب الاسم' : null,
            ),
            if (similar.isNotEmpty) _SimilarProducts(products: similar, copiedId: _copied?.id, onCopy: _copyFrom),
            const SizedBox(height: 12),
            TextFormField(
              controller: _price,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'السعر', suffixText: 'د.ع'),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final price = int.tryParse((v ?? '').replaceAll(',', '').trim());
                return (price == null || price <= 0) ? 'اكتب سعر صحيح' : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _oldPrice,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'السعر قبل التخفيض (اختياري)',
                suffixText: 'د.ع',
                helperText: 'يبين للزبون مشطوب. إذا نزّلت السعر وتركته فارغ، ياخذ السعر القديم بنفسه.\n'
                    'حتى تشيل التخفيض: امسحه.',
                helperMaxLines: 3,
              ),
              validator: (v) {
                if ((v ?? '').trim().isEmpty) return null;
                final old = int.tryParse(v!.replaceAll(',', '').trim());
                if (old == null || old < 0) return 'اكتب رقم صحيح';
                if (old <= _number(_price.text)) return 'لازم يكون أكبر من السعر الحالي';
                return null;
              },
            ),
            if (_draft.onSale)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  const Text('الزبون يشوف: '),
                  Expanded(child: PriceTag(product: _draft)),
                ]),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('category-${_copied?.id}'), // حتى يبين القسم المنسوخ
              initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
              decoration: InputDecoration(
                labelText: 'القسم',
                helperText: categories.isEmpty ? 'ضيف الأقسام بالأول من تبويب "الأقسام"' : null,
              ),
              items: [
                for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
              validator: (v) => v == null ? 'اختار القسم' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'الوصف'),
            ),
            const SizedBox(height: 12),
            MediaUrlField(
              controller: _imageUrl,
              kind: MediaKind.image,
              label: 'رابط الصورة (اختياري)',
              onChanged: () => setState(() {}),
              validator: validateHttpsUrl,
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('متوفر للزباين'),
              value: _available,
              onChanged: (v) => setState(() => _available = v),
            ),
            const Divider(height: 32),
            ProductOptionsEditor(drafts: _options),
          ]),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('معاينة'),
                onPressed: _saving ? null : _preview,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('حفظ'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// منتجات مشابهة للاسم اللي ينكتب: ضغطة وحدة تنسخ تفاصيلها للمنتج الجديد.
class _SimilarProducts extends StatelessWidget {
  final List<Product> products;
  final String? copiedId;
  final ValueChanged<Product> onCopy;

  const _SimilarProducts({required this.products, required this.copiedId, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('منتجات مشابهة: اضغط حتى تنسخ التفاصيل', style: theme.textTheme.titleSmall),
          ),
          for (final product in products)
            ListTile(
              onTap: () => onCopy(product),
              leading: SizedBox.square(
                dimension: 44,
                child: ProductImage(product: product, iconSize: 22, borderRadius: BorderRadius.circular(8)),
              ),
              title: Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [
                  formatPrice(product.price),
                  for (final o in product.options) '${o.name} (${o.choices.length})',
                ].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Icon(product.id == copiedId ? Icons.check : Icons.copy_outlined),
            ),
        ],
      ),
    );
  }
}
