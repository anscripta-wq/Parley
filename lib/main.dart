import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'models/app_models.dart';
import 'screens/auth/auth_screens.dart';
import 'screens/messages/messages_screen.dart';
import 'screens/notifications/notifications_screen.dart';
import 'screens/partners/partners_screen.dart';
import 'screens/posts/posts_screen.dart';
import 'screens/practice/practice_screen.dart';
import 'screens/profile/profile_screen.dart';
import 'services/presence_service.dart';
import 'services/sound_service.dart';
import 'services/supabase_client.dart';
import 'services/system_notification_service.dart';
import 'widgets/common_widgets.dart';

const String _kSupabaseUrl = 'https://wofalpepdexhfzklqmdi.supabase.co';
const String _kSupabaseAnonKey = 'sb_publishable_MDEwz1xdXjhx6Jr_Pu9s-Q_QrozJQF0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: _kSupabaseUrl,
    anonKey: _kSupabaseAnonKey,
  );
  runApp(const ParleyApp());
}

class ParleyApp extends StatefulWidget {
  const ParleyApp({super.key});

  @override
  State<ParleyApp> createState() => _ParleyAppState();
}

class _ParleyAppState extends State<ParleyApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2C5E4E),
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3E7B67),
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: 'Parley',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: lightScheme,
        scaffoldBackgroundColor: const Color(0xFFF7F8F7),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF101513),
      ),
      home: _AuthGate(
        isDarkMode: _themeMode == ThemeMode.dark,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}

class _AuthGate extends StatefulWidget {
  final bool isDarkMode;
  final VoidCallback onToggleTheme;

  const _AuthGate({
    required this.isDarkMode,
    required this.onToggleTheme,
  });

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  StreamSubscription<AuthState>? _authSub;
  User? _user;
  UserProfile? _profile;
  bool _loadingProfile = true;

  @override
  void initState() {
    super.initState();
    _user = supabase.auth.currentUser;
    if (_user != null) {
      _loadProfile(_user!);
    } else {
      _loadingProfile = false;
    }

    _authSub = supabase.auth.onAuthStateChange.listen((data) {
      final nextUser = data.session?.user;
      if (!mounted) return;
      setState(() {
        _user = nextUser;
        _profile = null;
        _loadingProfile = nextUser != null;
      });
      if (nextUser != null) {
        _loadProfile(nextUser);
      } else {
        PresenceService.stopTracking();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    PresenceService.stopTracking();
    super.dispose();
  }

  Future<void> _loadProfile(User user) async {
    try {
      final row = await supabase
          .from('profiles')
          .select()
          .eq('id', user.id)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _profile = row != null ? UserProfile.fromMap(row) : null;
        _loadingProfile = false;
      });
      if (_profile != null) {
        PresenceService.startTracking(user.id);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingProfile = false);
      }
    }
  }

  Future<void> _updateProfile({
    required String handle,
    required String gender,
    required String country,
    required String nativeLang,
    required String learningLang,
    required String bio,
    String? avatarUrl,
  }) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    final cleanHandle = handle.startsWith('@') ? handle.trim() : '@${handle.trim()}';
    final payload = <String, dynamic>{
      'id': user.id,
      'handle': cleanHandle,
      'gender': gender,
      'country': country,
      'native_lang': nativeLang,
      'learning_lang': learningLang,
      'bio': bio,
      if (avatarUrl != null) 'avatar_url': avatarUrl,
    };
    await supabase.from('profiles').upsert(payload);
    await _loadProfile(user);
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingProfile) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_user == null) {
      return const WelcomeScreen();
    }
    if (_profile == null) {
      return OnboardingScreen(
        user: _user!,
        onProfileSaved: (savedProfile) {
          if (!mounted) return;
          setState(() => _profile = savedProfile);
          PresenceService.startTracking(_user!.id);
        },
      );
    }
    return MainScreen(
      currentProfile: _profile!,
      isDarkMode: widget.isDarkMode,
      onToggleTheme: widget.onToggleTheme,
      onUpdateProfile: _updateProfile,
      onProfileChanged: (updated) {
        if (mounted) setState(() => _profile = updated);
      },
    );
  }
}

class MainScreen extends StatefulWidget {
  final UserProfile currentProfile;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final Future<void> Function({
    required String handle,
    required String gender,
    required String country,
    required String nativeLang,
    required String learningLang,
    required String bio,
    String? avatarUrl,
  }) onUpdateProfile;
  final ValueChanged<UserProfile> onProfileChanged;

  const MainScreen({
    super.key,
    required this.currentProfile,
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.onUpdateProfile,
    required this.onProfileChanged,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _navIndex = 0;
  List<PostItem> _posts = [];
  bool _loadingPosts = true;
  int _activeSecondsToday = 0;
  bool _showStreakCelebration = false;
  Timer? _sessionTimer;
  RealtimeChannel? _notifChannel;

  static const int _kRequiredSecondsForStreak = 300; // 5 minutes
  static const int _kBlueTickTargetDays = 100;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemNotificationService.requestPermission();
    _refreshPosts();
    _startSessionTracker();
    _subscribeRealtimeNotifications();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionTimer?.cancel();
    if (_notifChannel != null) {
      supabase.removeChannel(_notifChannel!);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startSessionTracker();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _sessionTimer?.cancel();
    }
  }

  void _startSessionTracker() {
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      setState(() => _activeSecondsToday += 1);
      if (_activeSecondsToday == _kRequiredSecondsForStreak) {
        await _completeDailyStreakIfEligible();
      }
    });
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _completeDailyStreakIfEligible() async {
    final p = widget.currentProfile;
    final today = _todayKey();
    if (p.lastVerifiedDay == today) return;

    final nextVerifiedDays = p.verifiedStreakDays + 1;
    final earnedBlueTick =
        p.isVerified || nextVerifiedDays >= _kBlueTickTargetDays;

    try {
      await supabase.from('profiles').update({
        'streak_count': p.streakCount + 1,
        'verified_streak_days': nextVerifiedDays,
        'last_verified_day': today,
        'is_verified': earnedBlueTick,
      }).eq('id', p.id);

      final updated = UserProfile(
        id: p.id,
        handle: p.handle,
        gender: p.gender,
        country: p.country,
        nativeLang: p.nativeLang,
        learningLang: p.learningLang,
        bio: p.bio,
        avatarUrl: p.avatarUrl,
        streakCount: p.streakCount + 1,
        isVerified: earnedBlueTick,
        verifiedStreakDays: nextVerifiedDays,
        lastVerifiedDay: today,
        isAdmin: p.isAdmin,
      );

      if (!mounted) return;
      widget.onProfileChanged(updated);
      SoundService.playMessageChime();
      setState(() => _showStreakCelebration = true);
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showStreakCelebration = false);
      });
    } catch (_) {}
  }

  void _subscribeRealtimeNotifications() {
    final myId = widget.currentProfile.id;
    _notifChannel = supabase
        .channel('parley_notifs_$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: myId,
          ),
          callback: (payload) {
            final item = NotificationItem.fromMap(payload.newRecord);
            SoundService.playMessageChime();
            SystemNotificationService.showOutsidePopup(
              title: 'Parley',
              body: item.summaryText,
            );
          },
        )
        .subscribe();
  }

  Future<void> _refreshPosts() async {
    setState(() => _loadingPosts = true);
    try {
      final rows = await supabase
          .from('posts')
          .select()
          .order('created_at', ascending: false);
      final parsed = (rows as List)
          .map((e) => PostItem.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (!mounted) return;
      setState(() {
        _posts = parsed;
        _loadingPosts = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingPosts = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.currentProfile;
    final remainingSecs =
        (_kRequiredSecondsForStreak - _activeSecondsToday).clamp(0, _kRequiredSecondsForStreak);
    final mins = (remainingSecs ~/ 60).toString().padLeft(2, '0');
    final secs = (remainingSecs % 60).toString().padLeft(2, '0');

    final pages = [
      PostsScreen(
        currentProfile: p,
        posts: _posts,
        isLoading: _loadingPosts,
        onRefresh: _refreshPosts,
        onStateChange: () => setState(() {}),
      ),
      PartnersScreen(currentProfile: p),
      MessagesScreen(currentProfile: p),
      PracticeScreen(currentProfile: p),
      UserProfileScreen(
        profile: p,
        onUpdateProfile: widget.onUpdateProfile,
        isDarkMode: widget.isDarkMode,
        onToggleTheme: widget.onToggleTheme,
        savedPosts: _posts.where((post) => post.isSaved).toList(),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Text('Parley', style: TextStyle(fontWeight: FontWeight.bold)),
            if (p.isVerified) ...[
              const SizedBox(width: 6),
              VerifiedBadge(isVerified: p.isVerified),
            ],
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Chip(
              avatar: const Icon(Icons.local_fire_department, color: Colors.deepOrange, size: 18),
              label: Text(
                '${p.streakCount}d • ${p.verifiedStreakDays}/$_kBlueTickTargetDays • $mins:$secs',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => NotificationsScreen(currentProfile: p),
                ),
              );
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          IndexedStack(
            index: _navIndex,
            children: pages,
          ),
          if (_showStreakCelebration)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Material(
                elevation: 6,
                borderRadius: BorderRadius.circular(14),
                color: Colors.deepOrange,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department, color: Colors.white),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '5-minute session complete! Streak: ${p.streakCount}d (${p.verifiedStreakDays}/$_kBlueTickTargetDays toward Blue Tick)',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) => setState(() => _navIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dynamic_feed_outlined), selectedIcon: Icon(Icons.dynamic_feed), label: 'Feed'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Partners'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Messages'),
          NavigationDestination(icon: Icon(Icons.call_outlined), selectedIcon: Icon(Icons.call), label: 'Practice'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}
