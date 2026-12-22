import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'models/content.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';
import 'services/auth_service.dart';
import 'services/device_history.dart';
import 'services/media_uploader.dart';
import 'services/note_attachments.dart';
import 'services/order_service.dart';
import 'services/push_service.dart';
import 'services/store_api.dart';
import 'services/store_repository.dart';
import 'services/visit_tracker.dart';
import 'state/cart.dart';
import 'state/favorites.dart';
import 'state/theme_settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // التليفون يعرض الإشعار بنفسه إذا التطبيق مسدود. إذا مفتوح، نعرضه جوة الشاشة.
  if (!kIsWeb) {
    FirebaseMessaging.onMessage.listen((message) {
      final n = message.notification;
      if (n == null) return;
      messengerKey.currentState?.showSnackBar(
        SnackBar(duration: const Duration(seconds: 6), content: Text([n.title, n.body].whereType<String>().join('\n'))),
      );
    });
  }
  final repository = FirestoreStoreRepository();
  final auth = FirebaseAuthService();
  // للإحصائيات: الزوار والحسابات المسجلة.
  VisitTracker(repository).track();
  auth.watchSession().listen((session) {
    if (session.signedIn) repository.recordMember(session.uid).catchError((_) {});
  });
  // بالموقع ما نبين شاشة الشعار: المتصفح يفتح المتجر مباشرة. بالتطبيق تبقى.
  runApp(StoreApp(repository: repository, auth: auth, showSplash: !kIsWeb));
}

final messengerKey = GlobalKey<ScaffoldMessengerState>();

class StoreApp extends StatelessWidget {
  final StoreRepository repository;
  final AuthService auth;
  final OrderNotifier? notifier;
  final MediaUploader? uploader;
  final PushService? push;
  final NoteAttachments? attachments;
  final StoreApi? api;
  final DeviceHistory? history;
  final ThemeSettings? themeSettings;
  final bool showSplash;

  const StoreApp({
    super.key,
    required this.repository,
    required this.auth,
    this.notifier,
    this.uploader,
    this.push,
    this.attachments,
    this.api,
    this.history,
    this.themeSettings,
    this.showSplash = true,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider.value(value: repository),
        Provider.value(value: auth),
        Provider.value(value: notifier ?? OrderNotifier()),
        Provider<MediaUploader>.value(value: uploader ?? SupabaseUploader()),
        Provider.value(value: push ?? const PushService()),
        Provider<NoteAttachments>.value(value: attachments ?? SupabaseNoteAttachments()),
        Provider<StoreApi>.value(value: api ?? HttpStoreApi(auth)),
        Provider<DeviceHistory>.value(value: history ?? const PrefsDeviceHistory()),
        ChangeNotifierProvider(create: (_) => Cart()),
        ChangeNotifierProvider(create: (_) => Favorites()..load()),
        // المظهر (حسب النظام/نهاري/ليلي) محفوظ على الجهاز.
        ChangeNotifierProvider<ThemeSettings>(create: (_) => themeSettings ?? (ThemeSettings()..load())),
        StreamProvider<Session>(
          create: (_) => auth.watchSession(),
          initialData: Session.guest,
          catchError: (_, _) => Session.guest,
        ),
        // الأقسام ومعلومات المتجر تنحتاج بأكثر من صفحة، فنحملها مرة وحدة.
        StreamProvider<List<Category>>(
          create: (_) => repository.watchCategories(),
          initialData: const [],
          catchError: (_, _) => const [],
        ),
        StreamProvider<StoreInfo>(
          create: (_) => repository.watchStoreInfo(),
          initialData: const StoreInfo(),
          catchError: (_, _) => const StoreInfo(),
        ),
      ],
      child: Consumer<ThemeSettings>(
        builder: (context, themeSettings, _) => MaterialApp(
          title: 'متجر لاكاسا',
          scaffoldMessengerKey: messengerKey,
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar', 'IQ'),
          supportedLocales: const [Locale('ar', 'IQ')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildTheme(),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: themeSettings.mode,
          // كيبورد الأرقام والهاتف بالآيفون ما بيه زر "تم": أي ضغطة برّه الحقل تسكّره.
          builder: (context, child) => GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: child,
          ),
          home: showSplash ? const SplashScreen(next: AppShell()) : const AppShell(),
        ),
      ),
    );
  }
}
