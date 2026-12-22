import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lacasa_store/data/catalog.dart';
import 'package:lacasa_store/models/content.dart';
import 'package:lacasa_store/models/order.dart';
import 'package:lacasa_store/models/product.dart';
import 'package:lacasa_store/models/stats.dart';
import 'package:lacasa_store/screens/admin/stats_tab.dart';
import 'package:lacasa_store/screens/product_screen.dart';
import 'package:lacasa_store/screens/search_screen.dart';
import 'package:lacasa_store/services/contact.dart';
import 'package:lacasa_store/services/instagram.dart';
import 'package:lacasa_store/services/media_uploader.dart';
import 'package:lacasa_store/services/note_attachments.dart';
import 'package:lacasa_store/services/order_service.dart';
import 'package:lacasa_store/services/similar_products.dart';
import 'package:lacasa_store/services/store_repository.dart';
import 'package:lacasa_store/services/visit_tracker.dart';
import 'package:lacasa_store/state/cart.dart';
import 'package:lacasa_store/state/theme_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  test('formatPrice adds thousands separators', () {
    expect(formatPrice(500), '500 د.ع');
    expect(formatPrice(25000), '25,000 د.ع');
    expect(formatPrice(1250000), '1,250,000 د.ع');
  });

  test('week days start on Saturday', () {
    expect(weekDayName(DateTime(2026, 10, 24)), 'السبت');
    expect(weekDayName(DateTime(2026, 10, 30)), 'الجمعة');
    expect(weekDayName(DateTime(2026, 10, 26)), 'الإثنين');
  });

  test('Iraqi phone numbers become international for WhatsApp', () {
    expect(internationalPhone('07701234567'), '9647701234567');
    expect(internationalPhone('0770 123 4567'), '9647701234567');
    expect(internationalPhone('+964 770 123 4567'), '9647701234567');
    expect(internationalPhone('009647701234567'), '9647701234567');
    expect(whatsappUri('07701234567').toString(), 'https://wa.me/9647701234567');
  });

  test('cart totals and quantities', () {
    final a = sample(0).copyWith(id: 'a');
    final b = sample(1).copyWith(id: 'b');
    final cart = Cart()
      ..add(a)
      ..add(a, 2)
      ..add(b);
    expect(cart.count, 4);
    expect(cart.total, a.price * 3 + b.price);
    cart.decrement(cart.items.last);
    expect(cart.quantityOf(b), 0);
  });

  test('the same product with different notes stays on separate lines', () {
    final a = sample(0).copyWith(id: 'a');
    final cart = Cart()
      ..add(a, 1, 'بدون لون')
      ..add(a, 2, ' بدون لون ')
      ..add(a);
    expect(cart.items.length, 2);
    expect(cart.quantityOf(a), 4);
    final order = StoreOrder.fromCart(
      const Customer(name: 'x', phone: '07700000000'),
      cart,
      deliveryDay: 'السبت',
      pickupMethod: PickupMethod.delivery,
    );
    expect(order.items.first.note, 'بدون لون');
    expect(OrderItem.fromMap(order.items.first.toMap()).note, 'بدون لون');
    expect(order.items.last.toMap().containsKey('note'), isFalse);
  });

  test('Instagram reel links become embed links', () {
    expect(instagramEmbedUrl('https://www.instagram.com/reel/C7xYz_1-a/?igsh=abc'),
        'https://www.instagram.com/reel/C7xYz_1-a/embed/');
    expect(instagramEmbedUrl('https://instagram.com/reels/ABC/'), 'https://www.instagram.com/reel/ABC/embed/');
    expect(instagramEmbedUrl('https://www.instagram.com/lacasa3d/reel/ABC'),
        'https://www.instagram.com/reel/ABC/embed/');
    expect(instagramEmbedUrl('https://www.instagram.com/p/XYZ/'), 'https://www.instagram.com/p/XYZ/embed/');
    expect(instagramEmbedUrl('https://www.instagram.com/lacasa3d/'), isNull);
    expect(instagramEmbedUrl('https://x/v.mp4'), isNull);
  });

  test('content round trips through maps', () {
    const banner = PromoBanner(title: 'خصم', imageUrl: 'https://x/y.jpg', categoryId: 'c', order: 2);
    expect(PromoBanner.fromMap('b', banner.toMap()).toMap(), banner.toMap());
    const reel = Reel(videoUrl: 'https://x/v.mp4', caption: 'جديد', productId: 'p', active: false);
    expect(Reel.fromMap('r', reel.toMap()).toMap(), reel.toMap());
    const category = Category(name: 'خشب', iconKey: 'chair', order: 3);
    expect(Category.fromMap('c', category.toMap()).toMap(), category.toMap());
  });

  test('Supabase upload paths, content types and public links', () {
    final path = storagePath(
      MediaKind.image,
      'IMG_0001.JPEG',
      now: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      random: Random(1),
    );
    expect(path, matches(RegExp(r'^images/1700000000000-[a-z0-9]{6}\.jpeg$')));
    expect(contentTypeFor(path), 'image/jpeg');
    expect(storagePath(MediaKind.video, 'clip.MOV'), endsWith('.mov'));
    expect(contentTypeFor('videos/x.mov'), 'video/quicktime');
    expect(storagePath(MediaKind.video, 'noext'), endsWith('.mp4'));
    expect(storagePath(MediaKind.image, 'x.exe'), endsWith('.jpg'));
    expect(
      publicUrl('https://abcd.supabase.co/', 'media', 'images/a.jpg'),
      'https://abcd.supabase.co/storage/v1/object/public/media/images/a.jpg',
    );
  });

  test('search matches name and description', () {
    expect(matchesQuery(sample(0), 'بوكس'), isTrue);
    expect(matchesQuery(sample(0), 'شموع'), isTrue);
    expect(matchesQuery(sample(0), 'عطر'), isFalse);
  });

  test('order notifier posts only the order id to the server', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"ok":true}', 200);
    });
    const order = StoreOrder(
      id: 'o42',
      customer: Customer(name: 'علي', phone: '07701234567'),
      items: [],
      total: 1,
    );
    await OrderNotifier(client: client, endpoint: 'https://srv.example/notify-order').notify(order);
    expect(requests.single.url.toString(), 'https://srv.example/notify-order');
    expect(jsonDecode(requests.single.body), {'orderId': 'o42'});

    // بدون رابط، أو بدون رقم طلب، ما يدز شي.
    await OrderNotifier(client: client, endpoint: '').notify(order);
    await OrderNotifier(client: client, endpoint: 'https://srv.example/x').notify(order.copyWith(id: ''));
    expect(requests, hasLength(1));

    // تغيير الحالة يروح لـ /notify-status بنفس السيرفر.
    await OrderNotifier(client: client, endpoint: 'https://srv.example/notify-order').notifyStatus('o42');
    expect(requests.last.url.toString(), 'https://srv.example/notify-status');
    expect(jsonDecode(requests.last.body), {'orderId': 'o42'});

    // فشل السيرفر ما يوكف الطلب.
    final failing = MockClient((_) async => throw Exception('offline'));
    await OrderNotifier(client: failing, endpoint: 'https://srv.example/x').notify(order);
  });

  test('order stats count days, statuses, sales and top products', () {
    final now = DateTime(2026, 10, 24, 15);
    StoreOrder order(int total, OrderStatus status, DateTime at, {String phone = '07701234567', int qty = 1}) =>
        StoreOrder(
          customer: Customer(name: 'x', phone: phone),
          items: [OrderItem(productId: 'p$total', name: 'منتج $total', price: total ~/ qty, quantity: qty)],
          total: total,
          status: status,
          createdAt: at,
        );
    final stats = OrderStats.from([
      order(1000, OrderStatus.done, DateTime(2026, 10, 24, 9), qty: 2),
      order(2000, OrderStatus.pending, DateTime(2026, 10, 22), phone: '0780 000 0000'),
      order(5000, OrderStatus.cancelled, DateTime(2026, 10, 24, 10)),
      order(3000, OrderStatus.confirmed, DateTime(2026, 10, 2), phone: '+964 780 000 0000'),
      order(4000, OrderStatus.done, DateTime(2026, 9, 30)),
    ], now);
    expect(stats.total, 5);
    expect(stats.today, 2);
    expect(stats.week, 3);
    expect(stats.month, 4);
    expect(stats.byStatus[OrderStatus.done], 2);
    expect(stats.delivered, 5000);
    expect(stats.expected, 10000);
    expect(stats.average, 2500);
    expect(stats.customers, 3); // 07701234567، 07800000000، 9647800000000
    expect(stats.lastSevenDays, [0, 0, 0, 0, 1, 0, 2]);
    expect(stats.topProducts.first.name, 'منتج 1000');
    expect(stats.topProducts.first.quantity, 2);
    expect(stats.topProducts.any((p) => p.name == 'منتج 5000'), isFalse); // الملغي ما ينحسب
  });

  test('a device counts as a visitor once a day', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = InMemoryStoreRepository();
    final tracker = VisitTracker(repo);
    await tracker.track(now: DateTime(2026, 10, 24, 9));
    await tracker.track(now: DateTime(2026, 10, 24, 20));
    expect(repo.visits, hasLength(1));
    final first = repo.visits.keys.single;
    repo.visits.clear();
    await tracker.track(now: DateTime(2026, 10, 25, 9));
    expect(repo.visits.keys.single, first); // نفس الجهاز، نفس الرقم
    final stats = await repo.loadVisitorStats(DateTime.now());
    expect(stats.devices, 1);
    expect(stats.today, 1);
  });

  test('user orders only include that user', () async {
    final repo = InMemoryStoreRepository();
    const customer = Customer(name: 'a', phone: '07701234567');
    await repo.placeOrder(const StoreOrder(customer: customer, items: [], total: 1, userId: 'u1'));
    await repo.placeOrder(const StoreOrder(customer: customer, items: [], total: 2, userId: 'u2'));
    final mine = await repo.watchUserOrders('u1').first;
    expect(mine.map((o) => o.total), [1]);
  });

  testWidgets('splash animates the logo then opens the store', (tester) async {
    usePhoneSize(tester);
    await tester.pumpWidget(app(InMemoryStoreRepository(), showSplash: true));
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.image(const AssetImage('assets/images/logo.png')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('home shows search box, banners and categories, with no admin button',
      (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(
      products: [sample(0)],
      categories: sampleCategories,
      banners: const [PromoBanner(title: 'خصم الجمعة', categoryId: 'gifts')],
    );
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();

    expect(find.text('ابحث في كل المنتجات'), findsOneWidget);
    expect(find.text('خصم الجمعة'), findsOneWidget);
    expect(find.text('هدايا'), findsOneWidget);
    expect(find.byTooltip('لوحة التحكم'), findsNothing);
    for (final tab in ['الرئيسية', 'الأقسام', 'ريلز', 'السلة', 'الحساب']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)), findsOneWidget);
    }

    // البنر يفتح القسم المربوط بيه.
    await tester.tap(find.text('خصم الجمعة'));
    await tester.pumpAndSettle();
    expect(find.text(sample(0).name), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'هدايا'), findsOneWidget);
  });

  testWidgets('customer attaches a photo and a voice note to a product', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [sample(0)], categories: sampleCategories);
    final attachments = FakeAttachments();
    await tester.pumpWidget(app(repo, attachments: attachments));
    await tester.pumpAndSettle();

    await tester.tap(find.text(sample(0).name).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'ملاحظات على المنتج (اختياري)'), 'مثل الصورة');

    await tester.ensureVisible(find.text('أرفق صورة'));
    await tester.tap(find.text('أرفق صورة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختار من الصور'));
    await tester.pumpAndSettle();
    expect(find.text('✓ الصورة'), findsOneWidget);

    await tester.tap(find.text('سجّل فويس'));
    await tester.pump();
    expect(attachments.recording, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('جاري التسجيل… 0:02'), findsOneWidget);
    // زر السلة يوكف بينما يتسجل.
    expect(tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed, isNull);
    await tester.tap(find.byTooltip('خلص'));
    await tester.pumpAndSettle();
    expect(find.text('✓ الفويس'), findsOneWidget);

    await tester.tap(find.textContaining('أضف للسلة'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tapTab(tester, 'السلة');
    expect(find.text('🖼️ صورة  🎤 فويس'), findsOneWidget);

    final order = StoreOrder.fromCart(
      const Customer(name: 'x', phone: '07700000000'),
      tester.element(find.byType(NavigationBar)).read<Cart>(),
      deliveryDay: 'السبت',
      pickupMethod: PickupMethod.delivery,
    );
    final item = OrderItem.fromMap(order.items.single.toMap());
    expect(item.note, 'مثل الصورة');
    expect(item.imageUrl, 'https://cdn.example/notes/u/1-a.jpg');
    expect(item.voiceUrl, 'https://cdn.example/notes/u/2-b.m4a');
  });

  test('customer uploads go to their own folder', () {
    final path = notePath('uid42', 'm4a', now: DateTime.fromMillisecondsSinceEpoch(1700000000000), random: Random(1));
    expect(path, matches(RegExp(r'^notes/uid42/1700000000000-[a-z0-9]{6}\.m4a$')));
  });

  testWidgets('tapping outside a field closes the keyboard (iPhone number pad has no Done key)', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [sample(0)], categories: sampleCategories);
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('أضف للسلة').first);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tapTab(tester, 'السلة');
    await tester.tap(find.text('إكمال الطلب'));
    await tester.pumpAndSettle();

    final phone = find.byType(TextFormField).at(1);
    await tester.tap(phone);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    // ضغطة على نص عادي (مو زر ولا حقل).
    await tester.tap(find.text('طريقة الاستلام'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));

    // الضغط على حقل ثاني يبقي الكيبورد مفتوح.
    await tester.tap(find.byType(TextFormField).at(0));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('customer picks dark, light or system appearance from the account page', (tester) async {
    usePhoneSize(tester);
    final settings = ThemeSettings();
    await tester.pumpWidget(app(InMemoryStoreRepository(), themeSettings: settings));
    await tester.pumpAndSettle();
    Brightness brightness() => Theme.of(tester.element(find.byType(NavigationBar))).brightness;
    expect(brightness(), Brightness.light, reason: 'test device is light, and the default follows it');

    await tapTab(tester, 'الحساب');
    await tester.ensureVisible(find.text('المظهر'));
    await tester.tap(find.text('المظهر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ليلي'));
    await tester.pumpAndSettle();
    expect(settings.mode, ThemeMode.dark);
    expect(brightness(), Brightness.dark);
    expect(find.text('ليلي'), findsOneWidget, reason: 'the tile shows the choice');

    await tester.tap(find.text('المظهر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نهاري'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
  });

  testWidgets('about page shows a Facebook button when the owner adds the page', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(info: const StoreInfo(facebook: 'lacasa3d'));
    await tester.pumpWidget(app(repo));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.scrollUntilVisible(find.text('عن المتجر'), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('عن المتجر'));
    await tester.pumpAndSettle();
    expect(find.text('تابعنا على فيسبوك'), findsOneWidget);
    expect(facebookUrl('lacasa3d'), 'https://facebook.com/lacasa3d');
    expect(facebookUrl('https://www.facebook.com/x'), 'https://www.facebook.com/x');
  });

  testWidgets('customer orders with a delivery day', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(products: [sample(0), sample(2)], categories: sampleCategories);
    final notifier = RecordingNotifier();
    final push = FakePush('phone-token-1');
    await tester.pumpWidget(app(repo, notifier: notifier, push: push));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('أضف للسلة').first);
    await tester.pump(const Duration(seconds: 3)); // نستنى رسالة "انضاف للسلة" تختفي
    await tester.pumpAndSettle();
    await tapTab(tester, 'السلة');
    await tester.tap(find.text('إكمال الطلب'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'علي');
    await tester.enterText(fields.at(1), '07701234567');
    await pickGovernorate(tester, 'بغداد');
    await tester.enterText(find.widgetWithText(TextFormField, 'الحي والمنطقة وتفاصيل العنوان'), 'الكرادة');

    // بدون يوم ما يرسل.
    await tester.ensureVisible(find.text('أرسل الطلب'));
    await tester.tap(find.text('أرسل الطلب'));
    await tester.pumpAndSettle();
    expect(find.text('اختار يوم'), findsOneWidget);
    expect(repo.orders, isEmpty);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'الخميس'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'الخميس'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أرسل الطلب'));
    await tester.pumpAndSettle();

    expect(find.text('وصلنا طلبك'), findsOneWidget);
    final order = repo.orders.single;
    expect(order.deliveryDay, 'الخميس');
    expect(order.pickupMethod, PickupMethod.delivery);
    // بدون سيرفر: المحافظة تنكتب بالعنوان، وأجورها (5,000) تنضاف للمجموع.
    expect(order.customer.address, 'بغداد، الكرادة');
    expect(order.total, 25000 + 5000);
    expect(order.userId, isEmpty);
    expect(notifier.sent.single.id, order.id);
    expect(push.asked, 1);
    expect(order.pushToken, 'phone-token-1');
  });

  testWidgets('customer signs up and sees their orders', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository();
    final auth = FakeAuthService();
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');

    await tester.tap(find.text('حساب جديد'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'زينب');
    await tester.enterText(fields.at(1), 'zainab@example.com');
    await tester.enterText(fields.at(2), 'secret1');
    await tester.tap(find.text('سوي الحساب'));
    await tester.pumpAndSettle();

    expect(find.text('زينب'), findsOneWidget);
    final uid = auth.current.uid;
    expect(repo.profiles[uid]?.name, 'زينب');

    await repo.placeOrder(StoreOrder(
      customer: const Customer(name: 'زينب', phone: '07801234567'),
      items: const [OrderItem(productId: 'p', name: 'ساعة خشب', price: 30000, quantity: 1)],
      total: 30000,
      deliveryDay: 'الأحد',
      userId: uid,
    ));
    await tester.tap(find.text('طلباتي'));
    await tester.pumpAndSettle();
    expect(find.text('ساعة خشب × 1'), findsOneWidget);
    expect(find.text('توصيل • الأحد'), findsOneWidget);
  });

  testWidgets('customer signs in with Apple and deletes the account', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository();
    final auth = FakeAuthService()..supportsApple = true;
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');

    await tester.ensureVisible(find.text('المتابعة بحساب Apple'));
    await tester.tap(find.text('المتابعة بحساب Apple'));
    await tester.pumpAndSettle();
    expect(auth.current.uid, 'a1');

    await tester.scrollUntilVisible(find.text('حذف الحساب'), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف الحساب'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing); // داخل بآبل، فما يحتاج باسورد
    await tester.tap(find.text('احذف'));
    await tester.pumpAndSettle();
    expect(auth.deleted, ['a1']);
    expect(find.text('انحذف حسابك'), findsOneWidget);
    expect(find.text('سجل دخول حتى تتابع طلباتك'), findsOneWidget);
  });

  testWidgets('deleting a password account asks for the password', (tester) async {
    usePhoneSize(tester);
    final auth = FakeAuthService();
    await tester.pumpWidget(app(InMemoryStoreRepository(), auth: auth));
    await tester.pumpAndSettle();
    await auth.signIn('a@b.com', 'secret');
    await tapTab(tester, 'الحساب');

    await tester.scrollUntilVisible(find.text('حذف الحساب'), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف الحساب'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'اكتب الباسورد حتى نتأكد'), 'wrong');
    await tester.tap(find.text('احذف'));
    await tester.pumpAndSettle();
    expect(auth.deleted, isEmpty);
    expect(find.text('الإيميل أو الباسورد غلط'), findsOneWidget);
  });

  testWidgets('Google button only shows when configured and signs in', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository();
    final auth = FakeAuthService();
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    expect(find.text('المتابعة بحساب Google'), findsNothing);

    auth.supportsGoogle = true;
    auth.googleName = null; // سكر النافذة
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.ensureVisible(find.text('المتابعة بحساب Google'));
    await tester.tap(find.text('المتابعة بحساب Google'));
    await tester.pumpAndSettle();
    expect(auth.current.signedIn, isFalse);
    expect(find.textContaining('خطأ'), findsNothing);

    auth.googleName = 'حسين';
    await tester.tap(find.text('المتابعة بحساب Google'));
    await tester.pumpAndSettle();
    expect(find.text('حسين'), findsOneWidget);
    expect(find.text('طلباتي'), findsOneWidget);
    expect(repo.profiles['g1']?.name, 'حسين');
  });

  test('lowering a price keeps the old price for the strike-through', () {
    expect(saleOldPrice(previousPrice: 30000, newPrice: 24000, enteredOldPrice: 0), 30000);
    expect(saleOldPrice(previousPrice: 25000, newPrice: 20000, enteredOldPrice: 30000), 30000, reason: 'second cut keeps the first price');
    expect(saleOldPrice(previousPrice: 25000, newPrice: 25000, enteredOldPrice: 0), 0, reason: 'cleared field ends the sale');
    expect(saleOldPrice(previousPrice: 24000, newPrice: 30000, enteredOldPrice: 0), 0, reason: 'price went up');
    expect(saleOldPrice(previousPrice: null, newPrice: 20000, enteredOldPrice: 25000), 25000, reason: 'new product on sale');
    const p = Product(name: 'x', price: 24000, oldPrice: 30000, categoryId: '');
    expect((p.onSale, p.discountPercent), (true, 20));
    expect(Product.fromMap('a', p.toMap()).oldPrice, 30000);
    expect(const Product(name: 'x', price: 30000, oldPrice: 30000, categoryId: '').toMap()['oldPrice'], 0);
  });

  testWidgets('admin lowers a price and customers see the old price struck through', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(
      categories: sampleCategories,
      products: [const Product(id: 'p1', name: 'ساعة خشب', price: 30000, categoryId: 'gifts')],
    );
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('ساعة خشب'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'السعر'), '24000');
    await tester.pumpAndSettle();
    expect(find.text('الزبون يشوف: '), findsOneWidget, reason: 'live preview of the sale');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final saved = (await repo.watchProducts().first).single;
    expect((saved.price, saved.oldPrice), (24000, 30000));

    await tester.tap(find.byTooltip('تسجيل خروج'));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الرئيسية');
    expect(find.text('24,000 د.ع'), findsOneWidget);
    final old = tester.widget<Text>(find.text('30,000 د.ع'));
    expect(old.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('خصم 20%'), findsOneWidget);
  });

  testWidgets('admin adds option fields and the customer must pick before adding to cart', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(
      categories: sampleCategories,
      products: [const Product(id: 'p1', name: 'لوحة اسم', price: 15000, categoryId: 'gifts')],
    );
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('لوحة اسم'));
    await tester.pumpAndSettle();

    final form = find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first;
    Future<void> show(Finder f) async {
      await tester.scrollUntilVisible(f, 200, scrollable: form);
      await tester.pumpAndSettle();
    }

    // حقل بلا اختيارات ما ينحفظ.
    await show(find.text('إضافة حقل'));
    await tester.tap(find.text('إضافة حقل'));
    await tester.pumpAndSettle();
    await show(find.widgetWithText(TextFormField, 'اسم الحقل 1'));
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم الحقل 1'), 'اللون');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('ضيف اختيار واحد على الأقل'), findsOneWidget);
    expect((await repo.watchProducts().first).single.options, isEmpty);

    await show(find.widgetWithText(TextField, 'اختيار جديد'));
    await tester.enterText(find.widgetWithText(TextField, 'اختيار جديد'), 'أبيض');
    await tester.tap(find.byTooltip('أضف الاختيار'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'أبيض'), findsOneWidget);
    // اختيار مكتوب وما انضغط "+": ينحفظ هم.
    await tester.enterText(find.widgetWithText(TextField, 'اختيار جديد'), 'أسود');

    // حقل ثاني اختياري: نوع الخط.
    await show(find.text('إضافة حقل'));
    await tester.tap(find.text('إضافة حقل'));
    await tester.pumpAndSettle();
    await show(find.widgetWithText(TextFormField, 'اسم الحقل 2'));
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم الحقل 2'), 'نوع الخط');
    await tester.enterText(find.widgetWithText(TextField, 'اختيار جديد').last, 'كوفي');
    await tester.enterText(find.widgetWithText(TextField, 'زيادة السعر').last, '3,000');
    await tester.tap(find.byTooltip('أضف الاختيار').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'كوفي (+3,000 د.ع)'), findsOneWidget);
    await tester.pumpAndSettle();
    await show(find.text('لازم الزبون يختار').last);
    await tester.tap(find.text('لازم الزبون يختار').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final saved = (await repo.watchProducts().first).single;
    expect([for (final o in saved.options) '${o.name}: ${o.choices.join('/')} ${o.required}'], [
      'اللون: أبيض/أسود true',
      'نوع الخط: كوفي false',
    ]);
    expect(saved.options.last.extras, {'كوفي': 3000});
    expect(Product.fromMap('p1', saved.toMap()).options.length, 2, reason: 'survives Firestore round trip');

    // الزبون: زر السلة بالشبكة يفتح صفحة المنتج حتى يختار اللون.
    await tester.tap(find.byTooltip('تسجيل خروج'));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الرئيسية');
    await tester.tap(find.byTooltip('أضف للسلة').first);
    await tester.pumpAndSettle();
    expect(find.text('نوع الخط (اختياري)'), findsOneWidget);

    final add = find.textContaining('أضف للسلة •');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('اختار اللون'), findsOneWidget);
    expect(find.byType(ProductScreen), findsOneWidget, reason: 'nothing added yet');

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'أسود'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'أسود'));
    await tester.pumpAndSettle();
    // الخط الكوفي يزيد 3,000 على السعر.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'كوفي (+3,000 د.ع)'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'كوفي (+3,000 د.ع)'));
    await tester.pumpAndSettle();
    expect(find.text('أضف للسلة • 18,000 د.ع'), findsOneWidget);
    await tester.tap(add);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tapTab(tester, 'السلة');
    expect(find.text('🔹 اللون: أسود، نوع الخط: كوفي'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3)); // رسالة "انضاف للسلة" تختفي
    await tester.pumpAndSettle();
    await tester.tap(find.text('إكمال الطلب'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'علي');
    await tester.enterText(fields.at(1), '07701234567');
    await tester.ensureVisible(find.text('استلام من المحل'));
    await tester.tap(find.text('استلام من المحل'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'الخميس'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'الخميس'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('أرسل الطلب'));
    await tester.tap(find.text('أرسل الطلب'));
    await tester.pumpAndSettle();
    final ordered = repo.orders.single.items.single;
    expect(ordered.options, {'اللون': 'أسود', 'نوع الخط': 'كوفي'});
    expect(ordered.price, 18000);
    expect(repo.orders.single.total, 18000);
  });

  test('similar products: closest name first, then the same category', () {
    const clock = Product(id: 'c1', name: 'ساعة خشب دائرية', price: 1, categoryId: 'decor');
    const bigClock = Product(id: 'c2', name: 'الساعة الكبيرة', price: 1, categoryId: 'gifts');
    const board = Product(id: 'b', name: 'بورد زواج', price: 1, categoryId: 'gifts');
    const catalog = [board, bigClock, clock];
    List<String> ids(String name, [String categoryId = '']) =>
        [for (final p in similarProducts(name: name, categoryId: categoryId, catalog: catalog)) p.id];

    expect(ids('ساعه خشب مربعة'), ['c1', 'c2'], reason: 'two shared words beat one');
    expect(ids('ساعة', 'decor'), ['c1', 'c2']);
    expect(ids('ساعة', 'gifts'), ['c2', 'c1']);
    expect(ids('ساع'), hasLength(2), reason: 'while still typing');
    expect(ids(''), isEmpty);
    expect(ids('كوب'), isEmpty);
    expect(ids('كوب', 'gifts'), ['b', 'c2'], reason: 'no similar name: offer the category');
  });

  testWidgets('admin previews a product as the customer sees it, then publishes', (tester) async {
    usePhoneSize(tester);
    const hidden = Product(
      id: 'lamp',
      name: 'لمبة قمر',
      price: 20000,
      categoryId: 'gifts',
      available: false,
      options: [
        ProductOption(name: 'اللون', choices: ['أبيض', 'أصفر'], extras: {'أصفر': 1000}),
      ],
    );
    final repo = InMemoryStoreRepository(categories: sampleCategories, products: [hidden]);
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('لمبة قمر'));
    await tester.pumpAndSettle();

    // حقل ناقص: ماكو معاينة، حتى لو الحقل برا الشاشة.
    final price = find.widgetWithText(TextFormField, 'السعر');
    await tester.enterText(price, '');
    await tester.ensureVisible(find.text('إضافة حقل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('معاينة'));
    await tester.pumpAndSettle();
    expect(find.text('معاينة المنتج'), findsNothing);
    expect(find.text('اكتب سعر صحيح'), findsOneWidget);

    await tester.ensureVisible(price);
    await tester.enterText(price, '22000');
    await tester.tap(find.text('معاينة'));
    await tester.pumpAndSettle();
    expect(find.text('معاينة المنتج'), findsOneWidget);
    expect(find.text('لمبة قمر'), findsOneWidget);

    // الاختيارات تشتغل مثل عند الزبون، بس ماكو شي يدخل للسلة.
    await tester.tap(find.textContaining('أضف للسلة'));
    await tester.pumpAndSettle();
    expect(find.text('اختار اللون'), findsOneWidget);
    await tester.ensureVisible(find.text('أصفر (+1,000 د.ع)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أصفر (+1,000 د.ع)'));
    await tester.pumpAndSettle();
    expect(find.text('أضف للسلة • 23,000 د.ع'), findsOneWidget);
    await tester.tap(find.textContaining('أضف للسلة'));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('معاينة المنتج'));
    expect(context.read<Cart>().count, 0);
    expect((await repo.getProducts(['lamp'])).single.toMap(), hidden.toMap(), reason: 'preview saves nothing');

    // الرجوع يحتفظ بالتعديلات، والنشر يحفظها ويظهر المنتج.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('22000'), findsOneWidget);
    await tester.tap(find.text('معاينة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('انشر'));
    await tester.pumpAndSettle();
    final saved = (await repo.watchProducts().first).single;
    expect(saved.price, 22000);
    expect(saved.available, isTrue);
  });

  testWidgets('admin copies the details of a similar product into a new one', (tester) async {
    usePhoneSize(tester);
    const red = Product(
      id: 'round',
      name: 'ساعة خشب دائرية',
      description: 'خشب زان طبيعي',
      price: 30000,
      oldPrice: 40000,
      categoryId: 'gifts',
      imageUrl: 'https://example.com/a.jpg',
      options: [
        ProductOption(name: 'اللون', choices: ['بني', 'أسود'], extras: {'أسود': 2000}),
      ],
    );
    const other = Product(id: 'square', name: 'ساعة خشب مربعة', description: 'خشب جوز', price: 45000, categoryId: 'gifts');
    final repo = InMemoryStoreRepository(categories: sampleCategories, products: [red, other]);
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    await tester.pumpWidget(app(repo, auth: auth));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('منتج جديد'));
    await tester.pumpAndSettle();
    expect(find.text('منتجات مشابهة: اضغط حتى تنسخ التفاصيل'), findsNothing);

    final form = find.byType(Form);
    Future<void> show(Finder f, double delta) async {
      await tester.scrollUntilVisible(f, delta,
          scrollable: find.descendant(of: form, matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
    }

    Finder suggestion(String name) => find.descendant(of: form, matching: find.widgetWithText(ListTile, name));

    final name = find.widgetWithText(TextFormField, 'اسم المنتج');
    await tester.enterText(name, 'ساعة خشب مثلثة');
    await tester.pumpAndSettle();

    // نسخة أولى، وبعدها المدير يغير رأيه: التفاصيل المنسوخة تتبدل.
    await tester.tap(suggestion('ساعة خشب مربعة'));
    await tester.pumpAndSettle();
    await show(find.text('خشب جوز'), 200);
    await show(name, -200);
    await tester.tap(suggestion('ساعة خشب دائرية'));
    await tester.pumpAndSettle();

    // اللي ينكتب بالإيد ما ينمسح بنسخة ثانية.
    await show(find.widgetWithText(TextFormField, 'السعر'), 200);
    await tester.enterText(find.widgetWithText(TextFormField, 'السعر'), '33000');
    await show(name, -200);
    await tester.tap(suggestion('ساعة خشب دائرية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final products = await repo.watchProducts().first;
    expect(products, hasLength(3), reason: 'the source product stays');
    final saved = products.firstWhere((p) => p.name == 'ساعة خشب مثلثة');
    expect(saved.description, 'خشب زان طبيعي');
    expect(saved.price, 33000);
    expect(saved.oldPrice, 0, reason: 'a sale belongs to the old product');
    expect(saved.categoryId, 'gifts');
    expect(saved.imageUrl, isEmpty);
    expect(saved.options.single.toMap(), red.options.single.toMap());
    expect(products.firstWhere((p) => p.id == 'round').toMap(), red.toMap());
  });

  testWidgets('admin uploads a product photo from the phone', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository(categories: sampleCategories);
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    final uploader = FakeUploader();
    await tester.pumpWidget(app(repo, auth: auth, uploader: uploader));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');
    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    await tapAdminTab(tester, 'المنتجات');
    await tester.pumpAndSettle();
    await tester.tap(find.text('منتج جديد'));
    await tester.pumpAndSettle();

    // بدون إعداد Supabase ماكو زر رفع.
    expect(find.text('اختار صورة من الموبايل'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    uploader
      ..enabled = true
      ..result = 'https://abcd.supabase.co/storage/v1/object/public/media/images/a.jpg';
    await tester.tap(find.text('منتج جديد'));
    await tester.pumpAndSettle();
    // نخلي الزر بنص الشاشة، حتى ما يكون تحت زر "حفظ" الثابت.
    await Scrollable.ensureVisible(tester.element(find.text('اختار صورة من الموبايل')), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختار صورة من الموبايل'));
    await tester.pumpAndSettle();
    expect(uploader.picked, [MediaKind.image]);

    // نرجع لفوك الصفحة (حقل الاسم).
    await tester.scrollUntilVisible(find.widgetWithText(TextFormField, 'اسم المنتج'), -200,
        scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'اسم المنتج'), 'ساعة خشب');
    await tester.enterText(find.widgetWithText(TextFormField, 'السعر'), '30000');
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('هدايا').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final saved = (await repo.watchProducts().first).single;
    expect(saved.name, 'ساعة خشب');
    expect(saved.imageUrl, uploader.result);
  });

  testWidgets('admin login from the account tab opens the control panel', (tester) async {
    usePhoneSize(tester);
    final repo = InMemoryStoreRepository();
    await repo.placeOrder(StoreOrder(
      customer: const Customer(name: 'زينب', phone: '07801234567', address: 'البصرة'),
      items: const [OrderItem(productId: 'p', name: 'كيكة', price: 1000, quantity: 1)],
      total: 1000,
      deliveryDay: 'السبت',
    ));
    final auth = FakeAuthService(adminEmails: {'owner@example.com'});
    final notifier = RecordingNotifier();
    await tester.pumpWidget(app(repo, auth: auth, notifier: notifier, push: FakePush('owner-phone')));
    await tester.pumpAndSettle();
    await tapTab(tester, 'الحساب');

    await tester.enterText(find.byType(TextFormField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextFormField).at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    expect(find.text('الإيميل أو الباسورد غلط'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'دخول'));
    await tester.pumpAndSettle();
    expect(find.text('لوحة التحكم'), findsOneWidget);
    // موبايل المدير يتسجل حتى يوصله إشعار الطلبات الجديدة.
    expect(repo.adminDevices.keys, ['owner-phone']);

    await tester.tap(find.text('زينب'));
    await tester.pumpAndSettle();
    expect(find.text('واتساب'), findsOneWidget);
    expect(find.text('اتصال'), findsOneWidget);
    expect(find.text('توصيل • السبت'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<OrderStatus>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(OrderStatus.delivering.label).last);
    await tester.pumpAndSettle();
    expect(repo.orders.single.status, OrderStatus.delivering);
    // الزبون ينبعثله إشعار بالحالة الجديدة.
    expect(notifier.statusChanges, [repo.orders.single.id]);

    // الإحصائيات.
    await tapAdminTab(tester, 'الإحصائيات');
    await tester.pumpAndSettle();
    expect(find.text('زوار اليوم'), findsOneWidget);
    expect(find.text('طلبات اليوم'), findsOneWidget);
    expect(find.text('أكثر المنتجات طلباً'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('كيكة'),
      200,
      scrollable: find.descendant(of: find.byType(StatsTab), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('كيكة'), findsOneWidget);

    // الأقسام القديمة تنضاف بضغطة.
    await tapAdminTab(tester, 'الأقسام');
    await tester.pumpAndSettle();
    await tester.tap(find.text('أضف الأقسام القديمة'));
    await tester.pumpAndSettle();
    expect((await repo.watchCategories().first).map((c) => c.id), sampleCategories.map((c) => c.id));

    // عرض جديد يبين بالرئيسية.
    await tapAdminTab(tester, 'العروض');
    await tester.pumpAndSettle();
    await tester.tap(find.text('عرض جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'العنوان (اختياري)'),
      'تخفيضات العيد',
    );
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect((await repo.watchBanners().first).single.title, 'تخفيضات العيد');

    await tapTab(tester, 'الرئيسية');
    expect(find.text('تخفيضات العيد'), findsOneWidget);
  });
}
