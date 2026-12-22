import 'order.dart';

/// إعدادات الهدايا (settings/gift). السيرفر ياخذ سعر التغليف من هنا، مو من التطبيق.
class GiftSettings {
  final bool enabled;
  final bool wrapEnabled;
  final int wrapPrice;

  const GiftSettings({this.enabled = true, this.wrapEnabled = false, this.wrapPrice = 0});

  factory GiftSettings.fromMap(Map<String, dynamic> d) => GiftSettings(
        enabled: d['enabled'] as bool? ?? true,
        wrapEnabled: d['wrapEnabled'] as bool? ?? false,
        wrapPrice: (d['wrapPrice'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() => {'enabled': enabled, 'wrapEnabled': wrapEnabled, 'wrapPrice': wrapPrice};
}

/// أيام التسليم (settings/schedule): كم يوم يحتاج التجهيز، والأيام اللي ما بيها تسليم.
class DeliverySchedule {
  static const maxDaysAhead = 60;

  final int leadDays;
  final Set<String> closedDays; // من weekDays

  const DeliverySchedule({this.leadDays = 1, this.closedDays = const {}});

  factory DeliverySchedule.fromMap(Map<String, dynamic> d) {
    final closed = {for (final x in d['closedDays'] as List? ?? const []) if (weekDays.contains(x)) x as String};
    return DeliverySchedule(
      leadDays: ((d['leadDays'] as num?)?.toInt() ?? 1).clamp(0, 30),
      // مثل السيرفر: كل الأيام مسدودة = غلطة، نعتبرها مفتوحة.
      closedDays: closed.length >= weekDays.length ? const {} : closed,
    );
  }

  Map<String, dynamic> toMap() => {'leadDays': leadDays, 'closedDays': closedDays.toList()};

  /// التواريخ المتاحة للتسليم من اليوم، الأقرب أول.
  List<DateTime> availableDates(DateTime now) {
    final today = baghdadToday(now);
    return [
      for (var i = leadDays; i <= maxDaysAhead; i++)
        if (!closedDays.contains(weekDayName(DateTime(today.year, today.month, today.day + i))))
          DateTime(today.year, today.month, today.day + i),
    ];
  }
}

/// تاريخ اليوم ببغداد (UTC+3)، حتى لو الزبون بدولة ثانية.
DateTime baghdadToday(DateTime now) {
  final b = now.toUtc().add(const Duration(hours: 3));
  return DateTime(b.year, b.month, b.day);
}

/// 2026-12-24
String isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// مناسبة سجلها الزبون حتى نذكره قبلها.
class Occasion {
  final String id;
  final String userId;
  final String title;
  final int month;
  final int day;
  final int daysBefore;
  final String remindOn; // تاريخ الإشعار الجاي
  final String pushToken;

  const Occasion({
    this.id = '',
    required this.userId,
    required this.title,
    required this.month,
    required this.day,
    this.daysBefore = 7,
    required this.remindOn,
    this.pushToken = '',
  });

  factory Occasion.fromMap(String id, Map<String, dynamic> d) => Occasion(
        id: id,
        userId: d['userId'] as String? ?? '',
        title: d['title'] as String? ?? '',
        month: (d['month'] as num?)?.toInt() ?? 1,
        day: (d['day'] as num?)?.toInt() ?? 1,
        daysBefore: (d['daysBefore'] as num?)?.toInt() ?? 7,
        remindOn: d['remindOn'] as String? ?? '',
        pushToken: d['pushToken'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'userId': userId,
        'title': title,
        'month': month,
        'day': day,
        'daysBefore': daysBefore,
        'remindOn': remindOn,
        'pushToken': pushToken,
      };
}

/// موعد المناسبة الجاي (من باچر وفوق).
DateTime nextOccasionDate(int month, int day, DateTime now) {
  final today = baghdadToday(now);
  final thisYear = DateTime(today.year, month, day);
  return thisYear.isAfter(today) ? thisYear : DateTime(today.year + 1, month, day);
}

/// يوم التذكير: قبل المناسبة بـ [daysBefore]، وإذا قريبة وفات وقته فباچر.
DateTime nextReminder(int month, int day, int daysBefore, DateTime now) {
  final date = nextOccasionDate(month, day, now);
  final remind = DateTime(date.year, date.month, date.day - daysBefore);
  final today = baghdadToday(now);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  return remind.isBefore(tomorrow) ? tomorrow : remind;
}

/// تقييم زبون استلم المنتج. يبين للزباين بعد موافقة المدير.
class Review {
  final String id;
  final String productId;
  final String productName;
  final String name;
  final int stars;
  final String text;
  final String imageUrl;
  final bool approved;
  final DateTime? createdAt;

  const Review({
    this.id = '',
    required this.productId,
    this.productName = '',
    this.name = '',
    required this.stars,
    this.text = '',
    this.imageUrl = '',
    this.approved = false,
    this.createdAt,
  });
}
