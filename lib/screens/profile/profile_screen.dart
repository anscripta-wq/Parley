import 'package:url_launcher/url_launcher.dart';
import '../notifications/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/app_models.dart';
import '../../services/sound_service.dart';
import '../../services/supabase_client.dart';
import '../../widgets/common_widgets.dart';

class UserProfileScreen extends StatefulWidget {
  final UserProfile profile;
  final Future Function({
    required String handle,
    required String gender,
    required String country,
    required String nativeLang,
    required String learningLang,
    required String bio,
    String? avatarUrl,
  }) onUpdateProfile;
  final bool isDarkMode;
  final VoidCallback onToggleTheme;
  final List savedPosts;

  const UserProfileScreen({
    super.key,
    required this.profile,
    required this.onUpdateProfile,
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.savedPosts,
  });

  @override
  State createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State {
  bool _isUploadingAvatar = false;
  int _followersCount = 0;
  int _followingCount = 0;

  @override
  void initState() {
    super.initState();
    _loadFollowStats();
  }

  Future<void> _loadFollowStats() async {
    final w = widget as UserProfileScreen;
    try {
      final followers = await supabase.from('follows').select('follower_id').eq('following_id', w.profile.id);
      final following = await supabase.from('follows').select('following_id').eq('follower_id', w.profile.id);
      if (mounted) {
        setState(() {
          _followersCount = (followers as List).length;
          _followingCount = (following as List).length;
        });
      }
    } catch (_) {}
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account Permanently?'),
        content: const Text(
          'This will permanently delete your Parley profile, posts, messages, and followers. This action cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Forever'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await supabase.rpc('delete_own_account');
      await supabase.auth.signOut();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete account: $e')));
      }
    }
  }

  Future _pickAndUploadAvatar() async {
    final w = widget as UserProfileScreen;
    if (_isUploadingAvatar) return;
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 80);
      if (picked == null) return;
      setState(() => _isUploadingAvatar = true);
      final bytes = await picked.readAsBytes();
      final ext = picked.name.split('.').last.toLowerCase();
      final safeExt = (ext == 'png' || ext == 'webp') ? ext : 'jpg';
      final fileName = '${w.profile.id}/avatar_${DateTime.now().millisecondsSinceEpoch}.$safeExt';

      await supabase.storage.from('avatars').uploadBinary(fileName, bytes, fileOptions: FileOptions(contentType: 'image/$safeExt', upsert: true));
      final publicUrl = supabase.storage.from('avatars').getPublicUrl(fileName);

      await w.onUpdateProfile(
        handle: w.profile.handle.replaceFirst('@', ''),
        gender: w.profile.gender,
        country: w.profile.country,
        nativeLang: w.profile.nativeLang,
        learningLang: w.profile.learningLang,
        bio: w.profile.bio,
        avatarUrl: publicUrl,
      );
      SoundService.playMessageChime();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile photo updated!')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not upload photo: $e')));
    } finally {
      if (mounted) setState(() => _isUploadingAvatar = false);
    }
  }

  Future _showEditProfileDialog() async {
    final w = widget as UserProfileScreen;
    final handleCtrl = TextEditingController(text: w.profile.handle.replaceFirst('@', ''));
    final bioCtrl = TextEditingController(text: w.profile.bio);
    String gender = (w.profile.gender == 'Male' || w.profile.gender == 'Female') ? w.profile.gender : 'Male';
    String country = kCountryFlags.containsKey(w.profile.country) ? w.profile.country : 'Pakistan';
    String native = kSupportedLanguages.contains(w.profile.nativeLang) ? w.profile.nativeLang : 'English (US) 🇺🇸';
    String learning = kSupportedLanguages.contains(w.profile.learningLang) ? w.profile.learningLang : 'English (UK) 🇬🇧';
    String error = '';
    final countries = kCountryFlags.keys.toList()..sort();

    await showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Edit Profile'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: handleCtrl, decoration: const InputDecoration(labelText: 'Username', prefixText: '@')),
                const SizedBox(height: 12),
                DropdownButtonFormField(
                  initialValue: gender,
                  decoration: const InputDecoration(labelText: 'Gender'),
                  items: const [
                    DropdownMenuItem(value: 'Male', child: Text('👨 Male')),
                    DropdownMenuItem(value: 'Female', child: Text('👩 Female')),
                  ],
                  onChanged: (v) => setModalState(() => gender = (v ?? gender).toString()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField(
                  initialValue: country,
                  decoration: const InputDecoration(labelText: 'Country'),
                  items: countries.map((c) => DropdownMenuItem(value: c, child: Text('${countryToFlag(c)}  $c'))).toList(),
                  onChanged: (v) => setModalState(() => country = (v ?? country).toString()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField(
                  initialValue: native,
                  decoration: const InputDecoration(labelText: 'Native Language'),
                  items: kSupportedLanguages.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
                  onChanged: (v) => setModalState(() => native = (v ?? native).toString()),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField(
                  initialValue: learning,
                  decoration: const InputDecoration(labelText: 'Learning Language'),
                  items: kSupportedLanguages.map((l) => DropdownMenuItem(value: l, child: Text(l))).toList(),
                  onChanged: (v) => setModalState(() => learning = (v ?? learning).toString()),
                ),
                const SizedBox(height: 12),
                TextField(controller: bioCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio')),
                if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8.0), child: Text(error, style: const TextStyle(color: Colors.red, fontSize: 12))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final clean = handleCtrl.text.trim().toLowerCase().replaceFirst('@', '');
                if (clean.isEmpty) {
                  setModalState(() => error = 'Username cannot be empty.');
                  return;
                }
                try {
                  await w.onUpdateProfile(
                    handle: clean,
                    gender: gender,
                    country: country,
                    nativeLang: native,
                    learningLang: learning,
                    bio: bioCtrl.text.trim(),
                    avatarUrl: w.profile.avatarUrl,
                  );
                  SoundService.playMessageChime();
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                } on PostgrestException catch (e) {
                  setModalState(() => error = e.code == '23505' ? 'That username is already taken.' : e.message);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _openSavedReadings() {
    final w = widget as UserProfileScreen;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Saved Readings', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Expanded(
              child: w.savedPosts.isEmpty
                  ? const Center(child: Text('No bookmarked posts yet. Tap the bookmark icon on any post!'))
                  : ListView.builder(
                      itemCount: w.savedPosts.length,
                      itemBuilder: (context, index) {
                        final p = w.savedPosts[index] as PostItem;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text(p.authorHandle, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(p.content, maxLines: 3, overflow: TextOverflow.ellipsis),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as UserProfileScreen;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [NotificationBellButton(currentProfile: w.profile), IconButton(icon: const Icon(Icons.edit), onPressed: _showEditProfileDialog)],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 28),
            Stack(
              alignment: Alignment.bottomRight,
              children: [
                InkWell(
                  onTap: _pickAndUploadAvatar,
                  borderRadius: BorderRadius.circular(50),
                  child: _isUploadingAvatar ? const CircleAvatar(radius: 48, child: CircularProgressIndicator()) : ParleyAvatar(profile: w.profile, radius: 48),
                ),
                CircleAvatar(
                  radius: 16,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  child: IconButton(padding: EdgeInsets.zero, icon: const Icon(Icons.camera_alt, size: 16, color: Colors.white), onPressed: _pickAndUploadAvatar),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${w.profile.handle} ${w.profile.countryFlag}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                VerifiedBadge(isVerified: w.profile.isVerified, size: 22),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('$_followersCount Followers', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 20),
                Text('$_followingCount Following', style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            Text('${w.profile.gender} • ${w.profile.country}', style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Text(w.profile.bio, style: TextStyle(color: Theme.of(context).disabledColor, fontSize: 14, fontStyle: FontStyle.italic), textAlign: TextAlign.center),
            ),
            ListTile(
              leading: Icon(Icons.privacy_tip_outlined, color: Theme.of(context).colorScheme.primary),
              title: const Text('Privacy Policy & Support'),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () => launchUrl(Uri.parse('https://anscripta-wq.github.io/Parley/privacy.html'), mode: LaunchMode.externalApplication),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: Container(
                decoration: BoxDecoration(color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(12), border: Border.all(color: Theme.of(context).dividerColor)),
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.flag, color: Theme.of(context).colorScheme.primary),
                      title: const Text('Native Language'),
                      trailing: Text(w.profile.nativeLang, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.language, color: Theme.of(context).colorScheme.secondary),
                      title: const Text('Learning Language'),
                      trailing: Text(w.profile.learningLang, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.secondary)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.local_fire_department, color: Colors.orange.shade600),
                      title: const Text('Reading Streak'),
                      trailing: Text('${w.profile.streakCount} day(s)', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.verified, color: Color(0xFF1D9BF0)),
                      title: const Text('Blue Tick Verification'),
                      subtitle: Text(
                        w.profile.isVerified
                            ? 'Verified Parley Scholar ✓'
                            : '${w.profile.verifiedStreakDays} / 100 consecutive days (5 min/day)',
                      ),
                      trailing: Text(
                        w.profile.isVerified ? 'Verified' : '${(w.profile.verifiedStreakDays).clamp(0, 100)}%',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1D9BF0)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: Icon(Icons.bookmarks_outlined, color: Theme.of(context).colorScheme.primary),
              title: const Text('Saved Readings'),
              trailing: Text('${w.savedPosts.length} saved', style: TextStyle(color: Theme.of(context).disabledColor)),
              onTap: _openSavedReadings,
            ),
            ListTile(
              leading: Icon(Icons.dark_mode, color: Theme.of(context).colorScheme.secondary),
              title: const Text('Night Reading Mode'),
              trailing: Switch(value: w.isDarkMode, onChanged: (_) => w.onToggleTheme(), activeThumbColor: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: () async => await supabase.auth.signOut(),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: const BorderSide(color: Colors.red)),
                  child: const Text('Log Out'),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _confirmDeleteAccount,
              child: const Text('Delete Account Permanently', style: TextStyle(color: Colors.red, fontSize: 13)),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}
