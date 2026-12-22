import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/shop_options.dart';
import '../../services/push_service.dart';
import '../../services/store_repository.dart';
import '../../widgets/product_grid.dart';

const _months = [
  'كانون الثاني', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', //
  'تموز', 'آب', 'أيلول', 'تشرين الأول', 'تشرين الثاني', 'كانون الأول',
];

/// مناسبات الزبون: نرسله إشعار قبل كل وحدة، كل سنة.
class OccasionsScreen extends StatefulWidget {
  final String userId;

  const OccasionsScreen({super.key, required this.userId});

  @override
  State<OccasionsScreen> createState() => _OccasionsScreenState();
}

class _OccasionsScreenState extends State<OccasionsScreen> {
  late final _repo = context.read<StoreRepository>();
  late final Stream<List<Occasion>> _occasions = _repo.watchOccasions(widget.userId);

  void _error(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _add() async {
    final push = context.read<PushService>();
    final draft = await showDialog<Occasion>(
      context: context,
      builder: (_) => _OccasionDialog(userId: widget.userId),
    );
    if (draft == null) return;
    final token = await push.deviceToken();
    try {
      await _repo.saveOccasion(Occasion.fromMap('', {...draft.toMap(), 'pushToken': token}));
      if (token.isEmpty) {
        _error('انحفظت، بس الإشعارات مو مفعّلة هنا. فعّلها من إعدادات الموبايل، وافتح التطبيق على الموبايل.');
      } else {
        await _repo.refreshOccasionToken(widget.userId, token);
      }
    } catch (_) {
      _error('ما كدرنا نحفظ المناسبة');
    }
  }

  Future<void> _delete(Occasion occasion) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('تحذف "${occasion.title}"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لا')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('احذف')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _repo.deleteOccasion(occasion.id);
    } catch (_) {
      _error('ما كدرنا نحذف المناسبة');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('مناسباتي')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add),
          label: const Text('مناسبة جديدة'),
        ),
        body: StreamBuilder<List<Occasion>>(
          stream: _occasions,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const EmptyMessage(icon: Icons.wifi_off, text: 'ما كدرنا نحمل مناسباتك');
            final items = snapshot.data;
            if (items == null) return const Center(child: CircularProgressIndicator());
            if (items.isEmpty) {
              return const EmptyMessage(
                icon: Icons.cake_outlined,
                text: 'سجل عيد ميلاد أو عيد زواج، ونذكرك قبله بأيام حتى تلحق على الهدية.',
              );
            }
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              for (final o in items)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.cake_outlined),
                    title: Text(o.title),
                    subtitle: Text('${o.day} ${_months[o.month - 1]} • نذكرك قبلها بـ ${o.daysBefore} يوم'),
                    trailing: IconButton(
                      tooltip: 'حذف',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(o),
                    ),
                  ),
                ),
            ]);
          },
        ),
      );
}

class _OccasionDialog extends StatefulWidget {
  final String userId;

  const _OccasionDialog({required this.userId});

  @override
  State<_OccasionDialog> createState() => _OccasionDialogState();
}

class _OccasionDialogState extends State<_OccasionDialog> {
  final _title = TextEditingController();
  int? _month;
  int? _day;
  int _daysBefore = 7;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  // 2024 سنة كبيسة، حتى 29 شباط ينقبل.
  int get _daysInMonth => _month == null ? 31 : DateUtils.getDaysInMonth(2024, _month!);

  @override
  Widget build(BuildContext context) {
    final ready = _title.text.trim().isNotEmpty && _month != null && _day != null;
    return AlertDialog(
      title: const Text('مناسبة جديدة'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _title,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'المناسبة', hintText: 'عيد ميلاد سارة'),
            onChanged: (_) => setState(() {}),
          ),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                key: ValueKey('day-$_month'),
                initialValue: _day,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'اليوم'),
                items: [for (var d = 1; d <= _daysInMonth; d++) DropdownMenuItem(value: d, child: Text('$d'))],
                onChanged: (v) => setState(() => _day = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الشهر'),
                items: [
                  for (final (i, name) in _months.indexed)
                    DropdownMenuItem(value: i + 1, child: Text(name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _month = v;
                  if ((_day ?? 0) > _daysInMonth) _day = null;
                }),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _daysBefore,
            decoration: const InputDecoration(labelText: 'ذكرني قبلها بـ'),
            items: const [
              DropdownMenuItem(value: 3, child: Text('3 أيام')),
              DropdownMenuItem(value: 7, child: Text('أسبوع')),
              DropdownMenuItem(value: 14, child: Text('أسبوعين')),
            ],
            onChanged: (v) => setState(() => _daysBefore = v ?? 7),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('رجوع')),
        TextButton(
          onPressed: !ready
              ? null
              : () => Navigator.pop(
                    context,
                    Occasion(
                      userId: widget.userId,
                      title: _title.text.trim(),
                      month: _month!,
                      day: _day!,
                      daysBefore: _daysBefore,
                      remindOn: isoDate(nextReminder(_month!, _day!, _daysBefore, DateTime.now())),
                    ),
                  ),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
