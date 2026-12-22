// معاينة الاسم، الصور، التقييمات، الهدية، موعد التسليم، المناسبات، المفضلة، والمخزون.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lacasa_store/models/content.dart';
import 'package:lacasa_store/models/name_design.dart';
import 'package:lacasa_store/models/order.dart';
import 'package:lacasa_store/models/product.dart';
import 'package:lacasa_store/models/shop_options.dart';
import 'package:lacasa_store/screens/product_screen.dart';
import 'package:lacasa_store/services/auth_service.dart';
import 'package:lacasa_store/services/reorder.dart';
import 'package:lacasa_store/services/store_api.dart';
import 'package:lacasa_store/services/store_repository.dart';
import 'package:lacasa_store/state/cart.dart';
import 'package:lacasa_store/state/favorites.dart';
import 'package:lacasa_store/widgets/product_gallery.dart';
import 'package:lacasa_store/widgets/product_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

const medal = Product(
  id: 'medal',
  name: 'ميدالية',
  price: 10000,
  categoryId: 'c',
  nameDesign: NameDesign(maxLength: 10, fonts: ['رقعة', 'كوفي'], required: true),
);
const clock = Product(id: 'clock', name: 'ساعة', price: 20000, categoryId: 'c', stock: 2);

const customer = Session(Role.customer, uid: 'u1', email: 'a@b.c', name: 'علي');
const admin = Session(Role.admin, uid: 'admin', email: 'x@y.z');

StoreOrder doneOrder({List<String> reviewed = const []}) => StoreOrder(
      id: 'o1',
      customer: const Customer(name: 'علي', phone: '07701234567'),
      items: const [OrderItem(productId: 'clock', name: 'ساعة', price: 20000, quantity: 1)],
      total: 20000,
      userId: 'u1',
      status: OrderStatus.done,
      createdAt: DateTime(2026, 12, 1),
      pricedByServer: true,
      reviewed: reviewed,
    );

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('new product fields round trip, and old products still load', () {
    const p = Product(
      name: 'x', price: 1000, categoryId: 'c', imageUrl: 'https://x/1.jpg', images: ['https://x/2.jpg'], stock: 3, //
      nameDesign: NameDesign(x: 0.2, y: 0.8, color: 0xFFFFFFFF, fonts: ['نسخ']),
    );
    final back = Product.fromMap('id', p.toMap());
    expect(back.toMap(), p.toMap());
    expect(back.allImages, ['https://x/1.jpg', 'https://x/2.jpg']);
    expect(p.toMap().containsKey('ratingSum'), isFalse, reason: 'only the server writes ratings');

    final old = Product.fromMap('id', const {'name': 'x', 'price': 1000});
    expect(old.stock, isNull);
    expect(old.soldOut, isFalse);
    expect(old.nameDesign, isNull);
  });

  test('delivery dates respect preparation time, closed days and Baghdad time', () {
    // 22:30 UTC الثلاثاء = الأربعاء ببغداد.
    final now = DateTime.utc(2026, 12, 22, 22, 30);
    const schedule = DeliverySchedule(leadDays: 2, closedDays: {'الجمعة'});
    final dates = schedule.availableDates(now);
    expect(isoDate(baghdadToday(now)), '2026-12-23');
    expect(dates.take(2).map(isoDate), ['2026-12-26', '2026-12-27']);
    expect(dates.any((d) => weekDayName(d) == 'الجمعة'), isFalse);
    expect(isoDate(dates.last), '2027-02-21');
  });

  test('occasion reminders: before the date, or tomorrow when it is close', () {
    final now = DateTime.utc(2026, 12, 22, 9);
    expect(isoDate(nextReminder(1, 10, 7, now)), '2027-01-03');
    expect(isoDate(nextReminder(12, 25, 7, now)), '2026-12-23');
    expect(isoDate(nextReminder(12, 22, 7, now)), '2027-12-15');
  });

  test('cart and reorder respect stock and name settings', () {
    final cart = Cart()..add(clock, 2);
    cart.increment(cart.items.first);
    expect(cart.count, 2);
    expect(cart.canAdd(clock), isFalse);

    ReorderChange change(Product now, {int quantity = 1, Map<String, String> options = const {}}) => ReorderLine(
          OrderItem(productId: now.id, name: '', price: now.price, quantity: quantity, options: options),
          now,
        ).change;
    expect(change(clock, quantity: 2), ReorderChange.same);
    expect(change(clock, quantity: 3), ReorderChange.unavailable);
    expect(change(medal, options: {nameTextOption: 'علي', nameFontOption: 'كوفي'}), ReorderChange.same);
    expect(change(medal, options: {nameTextOption: 'علي', nameFontOption: 'نسخ'}), ReorderChange.unavailable);
  });

  test('saving a product keeps ratings, and stock when it was not edited', () async {
    final repo = InMemoryStoreRepository(products: [clock.copyWith(ratingSum: 9, ratingCount: 2)]);
    await repo.saveProduct(clock.copyWith(stock: 7), keepStock: true);
    var saved = (await repo.getProducts(['clock'])).single;
    expect((saved.stock, saved.ratingSum, saved.ratingCount), (2, 9, 2));
    await repo.saveProduct(clock.copyWith(stock: 7));
    saved = (await repo.getProducts(['clock'])).single;
    expect(saved.stock, 7);
  });

  test('the API sends gift, date and reviews the way the server reads them', () async {
    final bodies = <String, Map<String, dynamic>>{};
    final api = HttpStoreApi(
      FakeAuthService(),
      baseUrl: 'https://x',
      client: MockClient((r) async {
        bodies[r.url.path] = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'subtotal': 1000, 'total': 4000, 'giftFee': 3000, 'items': [], //
            'unavailable': [
              {'productId': 'p', 'name': 'ساعة', 'reason': 'stock', 'left': 1},
            ],
          })),
          200,
        );
      }),
    );
    final quote = await api.quote(const OrderRequest(
      lines: [], deliveryDate: '2026-12-24', gift: OrderGift(wrap: true, message: 'مبروك', recipientName: 'سارة'), //
    ));
    expect(quote.giftFee, 3000);
    expect(quote.unavailable.single, 'ساعة (باقي 1 بس، قلل العدد)');
    expect(bodies['/api/quote']!['deliveryDate'], '2026-12-24');
    expect(bodies['/api/quote']!['gift'], {'wrap': true, 'message': 'مبروك', 'recipientName': 'سارة', 'recipientPhone': ''});

    await api.submitReview(doneOrder(), const Review(productId: 'clock', stars: 4, text: 'حلو'));
    expect(bodies['/api/reviews'], {'orderId': 'o1', 'productId': 'clock', 'stars': 4, 'text': 'حلو'});
    await api.moderateReview('r1', approve: false);
    expect(bodies['/api/admin/review'], {'id': 'r1', 'action': 'delete'});
  });

  testWidgets('the customer sees the name on the photo and it goes with the order', (tester) async {
    usePhoneSize(tester);
    await tester.runAsync(() => loadNameFont('كوفي'));
    await tester.pumpWidget(app(InMemoryStoreRepository(products: const [medal])));
    await tester.pumpAndSettle();
    // الاسم إجباري: زر السلة بالبطاقة يفتح صفحة المنتج.
    await tester.tap(find.byTooltip('أضف للسلة'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('أضف للسلة •'));
    await tester.pump();
    expect(find.text('اكتب الاسم اللي تريده على المنتج'), findsOneWidget);

    final field = find.widgetWithText(TextField, 'الاسم على المنتج');
    await tester.ensureVisible(field);
    await tester.enterText(field, 'زينب');
    await tester.pump();
    final onImage = find.descendant(of: find.byType(NameOnImage), matching: find.text('زينب'));
    expect(onImage, findsOneWidget);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'كوفي'));
    expect(tester.widget<Text>(onImage).style!.fontFamily, 'ReemKufi');

    // مركز الاسم = مركز الصورة (0.5، 0.5).
    final delta = tester.getCenter(onImage) - tester.getCenter(find.byType(ProductGallery));
    expect(delta.distance, lessThan(1));

    await tester.tap(find.textContaining('أضف للسلة •'));
    await tester.pumpAndSettle();
    await tapTab(tester, 'السلة');
    expect(find.text('🔹 الاسم على المنتج: زينب، خط الاسم: كوفي'), findsOneWidget);
  });

  testWidgets('photos swipe, and a long name stays inside the photo', (tester) async {
    usePhoneSize(tester);
    const p = Product(
      id: 'g', name: 'x', price: 1000, categoryId: 'c', imageUrl: 'https://x/1.jpg', images: ['https://x/2.jpg', 'https://x/3.jpg'], //
      nameDesign: NameDesign(x: 0.8, size: 0.35, maxLength: 40),
    );
    await tester.pumpWidget(app(InMemoryStoreRepository(products: const [p])));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ProductCard));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('صورة 1 من 3'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(300, 0)); // عربي: الجاية من اليسار
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('صورة 2 من 3'), findsOneWidget);

    final field = find.widgetWithText(TextField, 'الاسم على المنتج (اختياري)');
    await tester.enterText(field, 'عبد الرحمن عبد العزيز عبد الكريم');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('صورة 1 من 3'), findsOneWidget, reason: 'typing returns to the photo with the name');
    final box = tester.getRect(find.descendant(of: find.byType(NameOnImage), matching: find.byType(FittedBox)));
    final photo = tester.getRect(find.byType(ProductGallery));
    expect(box.left >= photo.left - 1 && box.right <= photo.right + 1, isTrue, reason: '$box in $photo');
  });

  testWidgets('low stock shows, limits quantity, and sold out cannot be ordered', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock]);
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();
    expect(find.text('باقي 2'), findsOneWidget);
    await tester.tap(find.byType(ProductCard));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byIcon(Icons.add));
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add)).onPressed, isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await repo.saveProduct(clock.copyWith(stock: 0));
    await tester.pumpAndSettle();
    expect(find.text('نفدت الكمية'), findsOneWidget);
    await tester.tap(find.byType(ProductCard));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'اطلب الآن')).onPressed, isNull);
  });

  testWidgets('favourites: heart, saved on the device, and price drops show', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock]);
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('أضف للمفضلة'));
    await tester.pumpAndSettle();
    final again = Favorites();
    await again.load();
    expect(again.contains('clock'), isTrue);

    await repo.saveProduct(const Product(id: 'clock', name: 'ساعة', price: 15000, categoryId: 'c'));
    await tester.tap(find.byTooltip('المفضلة'));
    await tester.pumpAndSettle();
    expect(find.text('نزل السعر!'), findsOneWidget);
    await tester.tap(find.byTooltip('شيل من المفضلة').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('مفضلتك فارغة'), findsOneWidget);
  });

  testWidgets('gift with wrapping and a delivery date reach the order', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock])
      ..giftSettings = const GiftSettings(wrapEnabled: true, wrapPrice: 3000)
      ..schedule = const DeliverySchedule(leadDays: 3);
    final auth = FakeAuthService();
    final api = FakeStoreApi(repo, auth);
    await tester.pumpWidget(app(repo, auth: auth, api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ProductCard));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اطلب الآن'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'الاسم'), 'علي');
    await tester.enterText(find.widgetWithText(TextFormField, 'رقم الهاتف'), '07701234567');
    await tapVisible(tester, find.text('استلام من المحل'));

    final first = const DeliverySchedule(leadDays: 3).availableDates(DateTime.now()).first;
    await tapVisible(tester, find.widgetWithText(ChoiceChip, weekDayName(first)));
    await tapVisible(tester, find.text('هذا الطلب هدية'));
    await tapVisible(tester, find.text('تغليف هدية'));
    expect(find.text('تغليف الهدية'), findsOneWidget);
    expect(find.text('23,000 د.ع'), findsOneWidget);

    // اسم المستلم إجباري، حتى لو برا الشاشة.
    await tester.tap(find.text('أرسل الطلب'));
    await tester.pumpAndSettle();
    expect(api.placed, isEmpty);
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم المستلم'), 'سارة');
    await tester.enterText(find.widgetWithText(TextFormField, 'رسالة الكارت (اختياري)'), 'مبروك');
    await tester.tap(find.text('أرسل الطلب'));
    await tester.pumpAndSettle();
    final sent = api.placed.single;
    expect(sent.deliveryDate, isoDate(first));
    expect(sent.deliveryDay, weekDayName(first));
    expect(sent.expectedTotal, 23000);
    expect((sent.gift!.recipientName, sent.gift!.message, sent.gift!.wrap), ('سارة', 'مبروك', true));
  });

  testWidgets('a delivered order can be reviewed once', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock]);
    await repo.putOrder(doneOrder());
    final auth = FakeAuthService(current: customer);
    final api = FakeStoreApi(repo, auth);
    await tester.pumpWidget(app(repo, auth: auth, api: api));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.tap(find.text('طلباتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تابع الطلب'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('قيّم'));
    await tester.tap(find.byTooltip('4 نجوم'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'شغل مرتب');
    await tester.tap(find.text('أضف صورة (اختياري)'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('أرسل التقييم'));
    final (order, review) = api.sentReviews.single;
    expect((order.id, review.productId, review.stars, review.text), ('o1', 'clock', 4, 'شغل مرتب'));
    expect(review.imageUrl, isNotEmpty);
    expect(find.text('قيّمته ✓'), findsOneWidget);
  });

  testWidgets('customers see approved reviews only', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock.copyWith(ratingSum: 5, ratingCount: 1)]);
    repo.reviews['a'] = const Review(id: 'a', productId: 'clock', name: 'سارة', stars: 5, text: 'روعة', approved: true);
    repo.reviews['b'] = const Review(id: 'b', productId: 'clock', name: 'x', stars: 1, text: 'ينتظر');
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();
    expect(find.text('5.0'), findsOneWidget);
    await tester.tap(find.byType(ProductCard));
    await tester.pumpAndSettle();
    expect(find.text('روعة'), findsOneWidget);
    expect(find.text('ينتظر'), findsNothing);
  });

  testWidgets('the admin approves reviews and sets gift and schedule', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [clock]);
    repo.reviews['b'] = const Review(id: 'b', productId: 'clock', productName: 'ساعة', name: 'علي', stars: 5, text: 'حلو');
    final auth = FakeAuthService(current: admin);
    await tester.pumpWidget(app(repo, auth: auth, api: FakeStoreApi(repo, auth)));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tapAdminTab(tester, 'التقييمات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('وافق'));
    await tester.pumpAndSettle();
    expect(repo.reviews['b']!.approved, isTrue);
    expect(find.text('ظاهر للزباين ✓'), findsOneWidget);

    await tapAdminTab(tester, 'الهدايا والمواعيد');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '2');
    await tapVisible(tester, find.widgetWithText(FilterChip, 'الجمعة'));
    await tapVisible(tester, find.text('تغليف هدية'));
    await tester.enterText(find.widgetWithText(TextFormField, 'سعر التغليف'), '3000');
    await tapVisible(tester, find.text('حفظ'));
    expect(repo.schedule.leadDays, 2);
    expect(repo.schedule.closedDays, {'الجمعة'});
    expect((repo.giftSettings.wrapEnabled, repo.giftSettings.wrapPrice), (true, 3000));
  });

  testWidgets('the admin adds photos, stock, and places the name on the photo', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(
      products: [const Product(id: 'clock', name: 'ساعة', price: 20000, categoryId: 'c', imageUrl: 'https://x/main.jpg')],
      categories: const [Category(id: 'c', name: 'ساعات')],
    );
    await tester.pumpWidget(app(
      repo,
      auth: FakeAuthService(current: admin),
      uploader: FakeUploader(enabled: true, result: 'https://x/second.jpg'),
    ));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'ساعة'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.bySemanticsLabel('أضف صورة'));
    await tapVisible(tester, find.byTooltip('خليها الرئيسية'));
    await tester.enterText(find.widgetWithText(TextFormField, 'الكمية بالمخزن (اختياري)'), '4');
    await tapVisible(tester, find.text('الزبون يكتب اسم على المنتج'));
    final photo = find.byKey(const ValueKey('name-position'));
    await tester.ensureVisible(photo);
    await tester.pumpAndSettle();
    final rect = tester.getRect(photo);
    await tester.tapAt(rect.topLeft + Offset(rect.width * 0.25, rect.height * 0.75));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final saved = (await repo.getProducts(['clock'])).single;
    expect(saved.imageUrl, 'https://x/second.jpg');
    expect(saved.images, ['https://x/main.jpg']);
    expect(saved.stock, 4);
    expect(saved.nameDesign!.x, closeTo(0.25, 0.02));
    expect(saved.nameDesign!.y, closeTo(0.75, 0.02));
  });

  testWidgets('occasions: add one with a reminder, then delete it', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository();
    await tester.pumpWidget(app(repo, auth: FakeAuthService(current: customer), push: FakePush('tok')));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.tap(find.text('مناسباتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مناسبة جديدة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'عيد ميلاد سارة');
    await tester.tap(find.text('الشهر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('آذار').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اليوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final saved = repo.occasions.values.single;
    expect((saved.userId, saved.month, saved.day, saved.pushToken), ('u1', 3, 5, 'tok'));
    expect(saved.remindOn, isoDate(nextReminder(3, 5, 7, DateTime.now())));
    expect(find.text('5 آذار • نذكرك قبلها بـ 7 يوم'), findsOneWidget);

    await tester.tap(find.byTooltip('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('احذف'));
    await tester.pumpAndSettle();
    expect(repo.occasions, isEmpty);
  });

  testWidgets('admin preview shows the name field too', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(app(InMemoryStoreRepository()));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(NavigationBar));
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProductScreen(product: medal, preview: true)));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'الاسم على المنتج'), findsOneWidget);
  });
}
