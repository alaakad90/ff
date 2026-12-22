import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/order.dart';
import '../../models/shop_options.dart';
import '../../services/store_repository.dart';

/// إعدادات الهدايا ومواعيد التسليم.
class ShopSettingsTab extends StatefulWidget {
  const ShopSettingsTab({super.key});

  @override
  State<ShopSettingsTab> createState() => _ShopSettingsTabState();
}

class _ShopSettingsTabState extends State<ShopSettingsTab> {
  late final _repo = context.read<StoreRepository>();
  final _formKey = GlobalKey<FormState>();
  final _wrapPrice = TextEditingController();
  final _leadDays = TextEditingController();
  bool _gifts = true;
  bool _wrap = false;
  Set<String> _closed = {};
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _load() async {
    try {
      final (gift, schedule) = await (_repo.watchGiftSettings().first, _repo.watchSchedule().first).wait;
      if (!mounted) return;
      setState(() {
        _gifts = gift.enabled;
        _wrap = gift.wrapEnabled;
        _wrapPrice.text = '${gift.wrapPrice}';
        _leadDays.text = '${schedule.leadDays}';
        _closed = {...schedule.closedDays};
        _loading = false;
      });
    } catch (_) {
      _snack('ما كدرنا نحمل الإعدادات');
    }
  }

  @override
  void dispose() {
    _wrapPrice.dispose();
    _leadDays.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _repo.saveGiftSettings(
        GiftSettings(enabled: _gifts, wrapEnabled: _wrap, wrapPrice: _number(_wrapPrice.text) ?? 0),
      );
      await _repo.saveSchedule(DeliverySchedule(leadDays: _number(_leadDays.text) ?? 1, closedDays: _closed));
      _snack('انحفظت الإعدادات');
    } catch (_) {
      _snack('ما كدرنا نحفظ');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static int? _number(String text) => int.tryParse(text.replaceAll(',', '').trim());

  static String? Function(String?) _between(int min, int max) => (v) {
        final n = _number(v ?? '');
        return n == null || n < min || n > max ? 'اكتب رقم من $min لـ $max' : null;
      };

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('مواعيد التسليم', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        TextFormField(
          controller: _leadDays,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'كم يوم يحتاج تجهيز الطلب؟',
            helperText: '1 يعني أقرب موعد باچر. الزبون ما يكدر يختار يوم أقرب.',
          ),
          validator: _between(0, 30),
        ),
        const SizedBox(height: 12),
        const Text('أيام ما بيها تسليم:'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final day in weekDays)
            FilterChip(
              label: Text(day),
              selected: _closed.contains(day),
              // لازم يبقى يوم واحد على الأقل مفتوح.
              onSelected: (on) => setState(() {
                if (!on) {
                  _closed.remove(day);
                } else if (_closed.length < weekDays.length - 1) {
                  _closed.add(day);
                }
              }),
            ),
        ]),
        const Divider(height: 40),
        Text('الهدايا', style: theme.textTheme.titleMedium),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('الزبون يكدر يطلب كهدية'),
          subtitle: const Text('اسم المستلم وهاتفه، ورسالة تنطبع على كارت'),
          value: _gifts,
          onChanged: (v) => setState(() => _gifts = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('تغليف هدية'),
          value: _wrap,
          onChanged: _gifts ? (v) => setState(() => _wrap = v) : null,
        ),
        if (_gifts && _wrap)
          TextFormField(
            controller: _wrapPrice,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'سعر التغليف', suffixText: 'د.ع', helperText: '0 = مجاني'),
            validator: _between(0, 1000000),
          ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('حفظ')),
      ])),
    );
  }
}
