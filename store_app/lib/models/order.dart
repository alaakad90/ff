import '../state/cart.dart';
import 'product.dart';

enum OrderStatus {
  pending('new', 'جديد'),
  confirmed('confirmed', 'تم التأكيد'),
  delivering('delivering', 'قيد التوصيل'),
  done('done', 'تم التسليم'),
  cancelled('cancelled', 'ملغي');

  final String value;
  final String label;

  const OrderStatus(this.value, this.label);

  static OrderStatus fromValue(String? value) =>
      values.firstWhere((s) => s.value == value, orElse: () => pending);
}

/// أيام الأسبوع تبدي من السبت، مثل التطبيق القديم.
const weekDays = ['السبت', 'الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];

/// اسم اليوم بالعربي. DateTime.weekday: الإثنين = 1 ... الأحد = 7.
String weekDayName(DateTime date) => weekDays[(date.weekday + 1) % 7];

enum PickupMethod {
  delivery('delivery', 'توصيل'),
  pickup('pickup', 'استلام من المحل');

  final String value;
  final String label;

  const PickupMethod(this.value, this.label);

  static PickupMethod fromValue(String? value) =>
      values.firstWhere((m) => m.value == value, orElse: () => delivery);
}

class Customer {
  final String name;
  final String phone;
  final String address;
  final String notes;

  const Customer({
    required this.name,
    required this.phone,
    this.address = '',
    this.notes = '',
  });

  factory Customer.fromMap(Map<String, dynamic> data) => Customer(
        name: data['name'] as String? ?? '',
        phone: data['phone'] as String? ?? '',
        address: data['address'] as String? ?? '',
        notes: data['notes'] as String? ?? '',
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'phone': phone,
        'address': address,
        'notes': notes,
      };
}

class OrderItem {
  final String productId;
  final String name;
  final int price;
  final int quantity;
  final String note; // ملاحظة الزبون على هذا المنتج
  final String imageUrl; // صورة مرفقة ويا الملاحظة
  final String voiceUrl; // فويس مرفق ويا الملاحظة
  final Map<String, String> options; // اختيارات الزبون، مثل {اللون: أحمر}

  const OrderItem({
    required this.productId,
    required this.name,
    required this.price,
    required this.quantity,
    this.note = '',
    this.imageUrl = '',
    this.voiceUrl = '',
    this.options = const {},
  });

  bool get hasAttachments => imageUrl.isNotEmpty || voiceUrl.isNotEmpty;

  int get total => price * quantity;

  factory OrderItem.fromCartItem(CartItem item) => OrderItem(
        productId: item.product.id,
        name: item.product.name,
        price: item.unitPrice,
        quantity: item.quantity,
        note: item.note,
        imageUrl: item.imageUrl,
        voiceUrl: item.voiceUrl,
        options: item.options,
      );

  factory OrderItem.fromMap(Map<String, dynamic> data) => OrderItem(
        productId: data['productId'] as String? ?? '',
        name: data['name'] as String? ?? '',
        price: (data['price'] as num?)?.toInt() ?? 0,
        quantity: (data['quantity'] as num?)?.toInt() ?? 0,
        note: data['note'] as String? ?? '',
        imageUrl: data['imageUrl'] as String? ?? '',
        voiceUrl: data['voiceUrl'] as String? ?? '',
        options: optionsFromList(data['options']),
      );

  Map<String, dynamic> toMap() => {
        'productId': productId,
        'name': name,
        'price': price,
        'quantity': quantity,
        if (note.isNotEmpty) 'note': note,
        if (imageUrl.isNotEmpty) 'imageUrl': imageUrl,
        if (voiceUrl.isNotEmpty) 'voiceUrl': voiceUrl,
        if (options.isNotEmpty) 'options': optionsToList(options),
      };
}

/// تفاصيل الهدية: لمن، وشنو ينكتب على الكارت، ويا تغليف أو لا.
class OrderGift {
  final bool wrap;
  final String message;
  final String recipientName;
  final String recipientPhone;

  const OrderGift({this.wrap = false, this.message = '', this.recipientName = '', this.recipientPhone = ''});

  static OrderGift? fromMap(Object? d) => d is! Map
      ? null
      : OrderGift(
          wrap: d['wrap'] == true,
          message: d['message'] as String? ?? '',
          recipientName: d['recipientName'] as String? ?? '',
          recipientPhone: d['recipientPhone'] as String? ?? '',
        );

  Map<String, dynamic> toMap() => {
        'wrap': wrap,
        'message': message,
        'recipientName': recipientName,
        'recipientPhone': recipientPhone,
      };
}

/// مرحلة من مراحل الطلب ووقتها (للمتابعة).
class StatusEvent {
  final OrderStatus status;
  final DateTime? at;

  const StatusEvent(this.status, this.at);
}

/// مراحل الطلب بالترتيب، للمتابعة.
const orderSteps = [OrderStatus.pending, OrderStatus.confirmed, OrderStatus.delivering, OrderStatus.done];

class StoreOrder {
  final String id;
  final Customer customer;
  final List<OrderItem> items;
  final int total;
  final String deliveryDay; // من weekDays
  final PickupMethod pickupMethod;
  final String userId; // فارغ إذا الزبون ما مسجل دخول
  final OrderStatus status;
  final DateTime? createdAt;
  final String pushToken; // توكن تليفون الزبون للإشعارات (ينكتب بس، ما ينقرا)
  // الحقول الجاية يكتبها السيرفر (طلبات النسخة الجديدة).
  final int subtotal; // قبل الخصم
  final String couponCode;
  final int couponAmount;
  final int pointsUsed;
  final int pointsDiscount;
  final int pointsEarned; // بعد التسليم
  final List<StatusEvent> statusHistory;
  final bool pricedByServer;
  final int deliveryFee; // أجور التوصيل اللي يدفعها (0 للاستلام أو التوصيل المجاني)
  final String deliveryZone; // اسم المحافظة/القضاء
  final bool freeDelivery; // الكوبون "توصيل مجاني"

  final String deliveryDate; // 2026-12-24، فارغ بالطلبات القديمة
  final OrderGift? gift;
  final int giftFee;
  final List<String> reviewed; // المنتجات اللي قيّمها الزبون
  final String trackingKey; // للزائر بس: مفتاح متابعة الطلب
  final bool holdsStock; // حاجز كمية من المخزون (ترجع إذا انلغى)

  const StoreOrder({
    this.id = '',
    required this.customer,
    required this.items,
    required this.total,
    this.deliveryDay = '',
    this.pickupMethod = PickupMethod.delivery,
    this.userId = '',
    this.status = OrderStatus.pending,
    this.createdAt,
    this.pushToken = '',
    int? subtotal,
    this.couponCode = '',
    this.couponAmount = 0,
    this.pointsUsed = 0,
    this.pointsDiscount = 0,
    this.pointsEarned = 0,
    this.statusHistory = const [],
    this.pricedByServer = false,
    this.deliveryFee = 0,
    this.deliveryZone = '',
    this.freeDelivery = false,
    this.deliveryDate = '',
    this.gift,
    this.giftFee = 0,
    this.reviewed = const [],
    this.trackingKey = '',
    this.holdsStock = false,
  }) : subtotal = subtotal ?? total;

  int get discount => couponAmount + pointsDiscount;

  /// "الخميس 24/12"، أو اسم اليوم بس للطلبات القديمة.
  String get deliveryLabel {
    final date = DateTime.tryParse(deliveryDate);
    return date == null ? deliveryDay : '$deliveryDay ${date.day}/${date.month}';
  }

  /// وقت وصول الطلب لكل مرحلة (آخر مرة).
  DateTime? reachedAt(OrderStatus status) =>
      statusHistory.lastWhere((e) => e.status == status, orElse: () => StatusEvent(status, null)).at ??
      (status == OrderStatus.pending ? createdAt : null);

  factory StoreOrder.fromCart(
    Customer customer,
    Cart cart, {
    required String deliveryDay,
    required PickupMethod pickupMethod,
    String userId = '',
    String pushToken = '',
  }) =>
      StoreOrder(
        customer: customer,
        items: cart.items.map(OrderItem.fromCartItem).toList(),
        total: cart.total,
        deliveryDay: deliveryDay,
        pickupMethod: pickupMethod,
        userId: userId,
        pushToken: pushToken,
      );

  StoreOrder copyWithPushToken(String token) => copyWith(pushToken: token);

  StoreOrder copyWith({
    String? id,
    OrderStatus? status,
    DateTime? createdAt,
    String? pushToken,
    List<StatusEvent>? statusHistory,
  }) =>
      StoreOrder(
        id: id ?? this.id,
        customer: customer,
        items: items,
        total: total,
        deliveryDay: deliveryDay,
        pickupMethod: pickupMethod,
        userId: userId,
        status: status ?? this.status,
        createdAt: createdAt ?? this.createdAt,
        pushToken: pushToken ?? this.pushToken,
        subtotal: subtotal,
        couponCode: couponCode,
        couponAmount: couponAmount,
        pointsUsed: pointsUsed,
        pointsDiscount: pointsDiscount,
        pointsEarned: pointsEarned,
        statusHistory: statusHistory ?? this.statusHistory,
        pricedByServer: pricedByServer,
        deliveryFee: deliveryFee,
        deliveryZone: deliveryZone,
        freeDelivery: freeDelivery,
        deliveryDate: deliveryDate,
        gift: gift,
        giftFee: giftFee,
        reviewed: reviewed,
        trackingKey: trackingKey,
        holdsStock: holdsStock,
      );
}
