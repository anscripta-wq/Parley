import 'package:flutter/material.dart';
import '../../models/app_models.dart';
import '../../services/sound_service.dart';
import '../../services/supabase_client.dart';
import '../../widgets/common_widgets.dart';
import '../messages/messages_screen.dart';
import '../notifications/notifications_screen.dart';

class PartnersScreen extends StatefulWidget {
  final UserProfile currentProfile;

  const PartnersScreen({super.key, required this.currentProfile});

  @override
  State createState() => _PartnersScreenState();
}

class _PartnersScreenState extends State {
  String _searchQuery = '';
  bool _onlyLanguageMatches = false;
  bool _isLoading = true;
  List<UserProfile> _partners = [];
  Set<String> _followingIds = {};

  @override
  void initState() {
    super.initState();
    _loadPartners();
  }

  Future<void> _loadPartners() async {
    final w = widget as PartnersScreen;
    try {
      final rows = await supabase
          .from('profiles')
          .select()
          .neq('id', w.currentProfile.id)
          .order('created_at', ascending: false);

      List followRows = [];
      try {
        followRows = await supabase
            .from('follows')
            .select('following_id')
            .eq('follower_id', w.currentProfile.id);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _partners = (rows as List).map((r) => UserProfile.fromMap(r as Map)).toList();
          _followingIds = followRows.map((r) => (r as Map)['following_id'].toString()).toSet();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleFollow(UserProfile partner) async {
    final w = widget as PartnersScreen;
    final wasFollowing = _followingIds.contains(partner.id);
    setState(() {
      if (wasFollowing) {
        _followingIds.remove(partner.id);
      } else {
        _followingIds.add(partner.id);
        SoundService.playMessageChime();
      }
    });
    try {
      if (wasFollowing) {
        await supabase
            .from('follows')
            .delete()
            .eq('follower_id', w.currentProfile.id)
            .eq('following_id', partner.id);
      } else {
        await supabase.from('follows').upsert({
          'follower_id': w.currentProfile.id,
          'following_id': partner.id,
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as PartnersScreen;
    final filtered = _partners.where((partner) {
      final matchesQuery = _searchQuery.isEmpty ||
          partner.handle.toLowerCase().contains(_searchQuery) ||
          partner.nativeLang.toLowerCase().contains(_searchQuery) ||
          partner.learningLang.toLowerCase().contains(_searchQuery);
      final matchesLang = !_onlyLanguageMatches ||
          partner.nativeLang.toLowerCase() == w.currentProfile.learningLang.toLowerCase();
      return matchesQuery && matchesLang;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fellow Readers'),
        actions: [
          NotificationBellButton(currentProfile: w.currentProfile),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadPartners),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search by @handle or language...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Theme.of(context).cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide(color: Theme.of(context).dividerColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14.0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: Text('Speaks ${w.currentProfile.learningLang}'),
                selected: _onlyLanguageMatches,
                onSelected: (val) => setState(() => _onlyLanguageMatches = val),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No matching readers found.',
                          style: TextStyle(color: Theme.of(context).disabledColor),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final partner = filtered[index];
                          final isFollowing = _followingIds.contains(partner.id);
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              leading: ParleyAvatar(profile: partner),
                              title: Text(
                                '${partner.handle} ${partner.countryFlag}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text('${partner.country} • Speaks ${partner.nativeLang}'),
                              trailing: SizedBox(
                                height: 34,
                                child: isFollowing
                                    ? OutlinedButton(
                                        onPressed: () => _toggleFollow(partner),
                                        child: const Text('Following', style: TextStyle(fontSize: 12)),
                                      )
                                    : ElevatedButton(
                                        onPressed: () => _toggleFollow(partner),
                                        child: const Text('Follow', style: TextStyle(fontSize: 12)),
                                      ),
                              ),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PartnerDetailScreen(
                                      currentProfile: w.currentProfile,
                                      partner: partner,
                                    ),
                                  ),
                                );
                                _loadPartners();
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

class PartnerDetailScreen extends StatefulWidget {
  final UserProfile currentProfile;
  final UserProfile partner;

  const PartnerDetailScreen({
    super.key,
    required this.currentProfile,
    required this.partner,
  });

  @override
  State<PartnerDetailScreen> createState() => _PartnerDetailScreenState();
}

class _PartnerDetailScreenState extends State<PartnerDetailScreen> {
  bool _isFollowing = false;
  int _followersCount = 0;
  int _followingCount = 0;

  @override
  void initState() {
    super.initState();
    _loadFollowStats();
  }

  Future<void> _loadFollowStats() async {
    try {
      final followers = await supabase
          .from('follows')
          .select('follower_id')
          .eq('following_id', widget.partner.id);
      final following = await supabase
          .from('follows')
          .select('following_id')
          .eq('follower_id', widget.partner.id);
      final list = followers as List;
      if (mounted) {
        setState(() {
          _followersCount = list.length;
          _followingCount = (following as List).length;
          _isFollowing = list.any((r) => (r as Map)['follower_id'] == widget.currentProfile.id);
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFollow() async {
    final next = !_isFollowing;
    setState(() {
      _isFollowing = next;
      _followersCount = (_followersCount + (next ? 1 : -1)).clamp(0, 999999);
    });
    if (next) SoundService.playMessageChime();
    try {
      if (next) {
        await supabase.from('follows').upsert({
          'follower_id': widget.currentProfile.id,
          'following_id': widget.partner.id,
        });
      } else {
        await supabase
            .from('follows')
            .delete()
            .eq('follower_id', widget.currentProfile.id)
            .eq('following_id', widget.partner.id);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final partner = widget.partner;
    return Scaffold(
      appBar: AppBar(
        title: Text(partner.handle),
        actions: [
          PopupMenuButton(
            onSelected: (v) async {
              if (v == 'block') {
                await supabase.from('blocked_users').upsert({
                  'blocker_id': widget.currentProfile.id,
                  'blocked_id': partner.id,
                });
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              } else {
                await supabase.from('reports').insert({
                  'reporter_id': widget.currentProfile.id,
                  'target_user_id': partner.id,
                  'reason': 'Reported user profile',
                });
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Report submitted.')),
                  );
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'report', child: Text('Report User')),
              PopupMenuItem(value: 'block', child: Text('Block User', style: TextStyle(color: Colors.red))),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            ParleyAvatar(profile: partner, radius: 48),
            const SizedBox(height: 16),
            Text(partner.handle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('$_followersCount Followers', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 20),
                Text('$_followingCount Following', style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                Chip(label: Text('${partner.countryFlag} ${partner.country}')),
                Chip(label: Text(partner.gender)),
                Chip(label: Text('Native: ${partner.nativeLang}')),
                Chip(label: Text('Learning: ${partner.learningLang}')),
              ],
            ),
            const SizedBox(height: 24),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('About Me', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                partner.bio.isEmpty ? 'No bio provided yet.' : partner.bio,
                style: const TextStyle(fontSize: 16, fontStyle: FontStyle.italic),
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: _isFollowing
                        ? OutlinedButton.icon(
                            icon: const Icon(Icons.check),
                            label: const Text('Following'),
                            onPressed: _toggleFollow,
                          )
                        : ElevatedButton.icon(
                            icon: const Icon(Icons.person_add),
                            label: const Text('Follow'),
                            onPressed: _toggleFollow,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.chat),
                      label: const Text('Message'),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ChatScreen(
                              currentProfile: widget.currentProfile,
                              partner: partner,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
