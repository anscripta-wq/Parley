import 'package:flutter/material.dart';
import '../../models/app_models.dart';
import '../../services/sound_service.dart';
import '../../services/supabase_client.dart';
import '../../widgets/common_widgets.dart';
import '../notifications/notifications_screen.dart';
import '../partners/partners_screen.dart';

class PostsScreen extends StatefulWidget {
  final UserProfile currentProfile;
  final List posts;
  final bool isLoading;
  final Future Function() onRefresh;
  final VoidCallback onStateChange;

  const PostsScreen({
    super.key,
    required this.currentProfile,
    required this.posts,
    required this.isLoading,
    required this.onRefresh,
    required this.onStateChange,
  });

  @override
  State createState() => _PostsScreenState();
}

class _PostsScreenState extends State {
  final TextEditingController _postSearchController = TextEditingController();
  String _postSearchQuery = '';
  bool _onlyFollowing = false;
  Set<String> _followingIds = {};

  @override
  void initState() {
    super.initState();
    _loadFollowing();
  }

  @override
  void dispose() {
    _postSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadFollowing() async {
    final w = widget as PostsScreen;
    try {
      final rows = await supabase
          .from('follows')
          .select('following_id')
          .eq('follower_id', w.currentProfile.id);
      if (mounted) {
        setState(() {
          _followingIds = (rows as List).map((r) => (r as Map)['following_id'].toString()).toSet();
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFollowAuthor(String authorId) async {
    final w = widget as PostsScreen;
    if (authorId == w.currentProfile.id || authorId.isEmpty) return;
    final wasFollowing = _followingIds.contains(authorId);
    setState(() {
      if (wasFollowing) {
        _followingIds.remove(authorId);
      } else {
        _followingIds.add(authorId);
        SoundService.playMessageChime();
      }
    });
    try {
      if (wasFollowing) {
        await supabase
            .from('follows')
            .delete()
            .eq('follower_id', w.currentProfile.id)
            .eq('following_id', authorId);
      } else {
        await supabase.from('follows').upsert({
          'follower_id': w.currentProfile.id,
          'following_id': authorId,
        });
      }
    } catch (_) {}
  }

  Future _createPost(String text) async {
    final w = widget as PostsScreen;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    final rawId = w.currentProfile.id.trim();
    final authId = supabase.auth.currentUser?.id ?? '';
    final validUserId = uuidRegex.hasMatch(rawId)
        ? rawId
        : (uuidRegex.hasMatch(authId) ? authId : '00000000-0000-0000-0000-000000000000');

    try {
      await supabase.from('posts').insert({
        'user_id': validUserId,
        'author_handle': w.currentProfile.handle.isNotEmpty ? w.currentProfile.handle : 'Scholar',
        'content': trimmed,
        'likes_count': 0,
      });
      await w.onRefresh();
    } catch (e) {
      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Post Error'),
            content: SelectableText('$e\n\nSent user_id: $validUserId'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
    }
  }

  Future _toggleLike(PostItem post) async {
    final w = widget as PostsScreen;
    final nextLiked = !post.isLiked;
    final nextLikes = (post.likesCount + (nextLiked ? 1 : -1)).clamp(0, 999999);

    setState(() {
      post.isLiked = nextLiked;
      post.likesCount = nextLikes;
    });
    w.onStateChange();

    try {
      if (nextLiked) {
        await supabase.from('post_likes').upsert({
          'post_id': post.id,
          'user_id': w.currentProfile.id,
        });
      } else {
        await supabase
            .from('post_likes')
            .delete()
            .eq('post_id', post.id)
            .eq('user_id', w.currentProfile.id);
      }
    } catch (_) {}
  }

  void _showLikersSheet(PostItem post) {
    final w = widget as PostsScreen;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).cardColor,
      builder: (ctx) => FutureBuilder(
        future: supabase.from('post_likes').select('user_id').eq('post_id', post.id),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox(height: 220, child: Center(child: CircularProgressIndicator()));
          }
          final likeRows = (snapshot.data as List?) ?? [];
          final userIds = likeRows.map((r) => (r as Map)['user_id'].toString()).toList();
          if (userIds.isEmpty) {
            return const SizedBox(height: 180, child: Center(child: Text('No appreciations yet.')));
          }
          return FutureBuilder(
            future: supabase.from('profiles').select().inFilter('id', userIds),
            builder: (context, profSnap) {
              if (profSnap.connectionState == ConnectionState.waiting) {
                return const SizedBox(height: 220, child: Center(child: CircularProgressIndicator()));
              }
              final likers = ((profSnap.data as List?) ?? [])
                  .map((r) => UserProfile.fromMap(r as Map))
                  .toList();
              return Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Appreciated by (${likers.length})',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: likers.length,
                        itemBuilder: (context, i) {
                          final u = likers[i];
                          return ListTile(
                            leading: ParleyAvatar(profile: u, radius: 18),
                            title: Text('${u.handle} ${u.countryFlag}',
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${u.nativeLang} • ${u.country}'),
                            onTap: u.id == w.currentProfile.id
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => PartnerDetailScreen(
                                          currentProfile: w.currentProfile,
                                          partner: u,
                                        ),
                                      ),
                                    );
                                  },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future _toggleSave(PostItem post) async {
    final w = widget as PostsScreen;
    final nextSaved = !post.isSaved;

    setState(() {
      post.isSaved = nextSaved;
    });
    w.onStateChange();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(nextSaved ? 'Saved to your readings.' : 'Removed from saved.'),
        duration: const Duration(seconds: 1),
      ),
    );

    try {
      if (nextSaved) {
        await supabase.from('saved_posts').upsert({
          'post_id': post.id,
          'user_id': w.currentProfile.id,
        });
      } else {
        await supabase
            .from('saved_posts')
            .delete()
            .eq('post_id', post.id)
            .eq('user_id', w.currentProfile.id);
      }
    } catch (_) {}
  }

  Future _deletePost(PostItem post) async {
    final w = widget as PostsScreen;
    try {
      await supabase.from('posts').delete().eq('id', post.id);
      await w.onRefresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete post: $e')),
        );
      }
    }
  }

  void _openComments(PostItem post) {
    final w = widget as PostsScreen;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      builder: (context) => _CommentsSheet(
        post: post,
        currentProfile: w.currentProfile,
        onCommentAdded: () {
          setState(() {
            post.commentsCount += 1;
          });
          w.onStateChange();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as PostsScreen;
    final filteredPosts = w.posts.where((p) {
      final post = p as PostItem;
      final matchesSearch = _postSearchQuery.isEmpty ||
          post.content.toLowerCase().contains(_postSearchQuery) ||
          post.authorHandle.toLowerCase().contains(_postSearchQuery);
      final matchesFollow = !_onlyFollowing || _followingIds.contains(post.userId);
      return matchesSearch && matchesFollow;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('The Common Room'),
        actions: [
          NotificationBellButton(currentProfile: w.currentProfile),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: TextField(
              controller: _postSearchController,
              onChanged: (value) => setState(() => _postSearchQuery = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search discussions...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _postSearchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _postSearchController.clear();
                          setState(() => _postSearchQuery = '');
                        },
                      ),
                filled: true,
                fillColor: Theme.of(context).cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(28),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All Discussions'),
                  selected: !_onlyFollowing,
                  onSelected: (_) => setState(() => _onlyFollowing = false),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Following (${_followingIds.length})'),
                  selected: _onlyFollowing,
                  onSelected: (_) => setState(() => _onlyFollowing = true),
                ),
              ],
            ),
          ),
          Expanded(
            child: w.isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () async {
                      await w.onRefresh();
                      await _loadFollowing();
                    },
                    child: filteredPosts.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 120),
                              Center(
                                child: Text(
                                  _onlyFollowing
                                      ? 'No posts from scholars you follow yet.'
                                      : 'No posts yet. Be the first to share a thought!',
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: filteredPosts.length,
                            itemBuilder: (context, index) {
                              final post = filteredPosts[index] as PostItem;
                              final isMine = post.userId == w.currentProfile.id;
                              final isFollowing = _followingIds.contains(post.userId);

                              return Card(
                                margin: const EdgeInsets.only(bottom: 16),
                                child: Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          CircleAvatar(
                                            backgroundColor: Theme.of(context).colorScheme.primary,
                                            child: Text(post.initial, style: const TextStyle(color: Colors.white)),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(post.authorHandle,
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                                Text(post.timeAgo,
                                                    style: TextStyle(color: Theme.of(context).disabledColor, fontSize: 12)),
                                              ],
                                            ),
                                          ),
                                          if (!isMine && post.userId.isNotEmpty)
                                            TextButton(
                                              onPressed: () => _toggleFollowAuthor(post.userId),
                                              child: Text(
                                                isFollowing ? 'Following' : '+ Follow',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: isFollowing
                                                      ? Theme.of(context).disabledColor
                                                      : Theme.of(context).colorScheme.primary,
                                                ),
                                              ),
                                            ),
                                          IconButton(
                                            icon: Icon(
                                              post.isSaved ? Icons.bookmark : Icons.bookmark_border,
                                              color: post.isSaved ? Theme.of(context).colorScheme.primary : Colors.grey,
                                            ),
                                            onPressed: () => _toggleSave(post),
                                          ),
                                          if (isMine)
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                              onPressed: () => _deletePost(post),
                                            )
                                          else
                                            PopupMenuButton<String>(
                                              icon: const Icon(Icons.more_vert, size: 18, color: Colors.grey),
                                              onSelected: (val) async {
                                                if (val == 'report') {
                                                  await supabase.from('reports').insert({
                                                    'reporter_id': w.currentProfile.id,
                                                    'target_user_id': post.userId,
                                                    'post_id': post.id,
                                                    'reason': 'Reported post from Common Room',
                                                  });
                                                  if (mounted) {
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      const SnackBar(content: Text('Post reported for review.')),
                                                    );
                                                  }
                                                } else if (val == 'block' && post.userId.isNotEmpty) {
                                                  await supabase.from('blocked_users').upsert({
                                                    'blocker_id': w.currentProfile.id,
                                                    'blocked_id': post.userId,
                                                  });
                                                  await w.onRefresh();
                                                  if (mounted) {
                                                    ScaffoldMessenger.of(context).showSnackBar(
                                                      SnackBar(content: Text('Blocked ${post.authorHandle}.')),
                                                    );
                                                  }
                                                }
                                              },
                                              itemBuilder: (_) => const [
                                                PopupMenuItem(value: 'report', child: Text('Report Post')),
                                                PopupMenuItem(value: 'block', child: Text('Block User', style: TextStyle(color: Colors.red))),
                                              ],
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        post.content,
                                        style: const TextStyle(fontSize: 15, fontStyle: FontStyle.italic, height: 1.5),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          IconButton(
                                            onPressed: () => _toggleLike(post),
                                            icon: Icon(
                                              post.isLiked ? Icons.favorite : Icons.favorite_border,
                                              size: 20,
                                              color: post.isLiked
                                                  ? Colors.red
                                                  : Theme.of(context).textTheme.bodyLarge?.color,
                                            ),
                                          ),
                                          InkWell(
                                            onTap: post.likesCount > 0 ? () => _showLikersSheet(post) : () => _toggleLike(post),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                                              child: Text(
                                                post.likesCount == 0
                                                    ? 'Appreciate'
                                                    : '${post.likesCount} ${post.likesCount == 1 ? 'Like' : 'Likes'}',
                                                style: TextStyle(
                                                  fontWeight: post.likesCount > 0 ? FontWeight.w600 : FontWeight.normal,
                                                  color: post.isLiked
                                                      ? Colors.red
                                                      : Theme.of(context).textTheme.bodyLarge?.color,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          TextButton.icon(
                                            onPressed: () => _openComments(post),
                                            icon: const Icon(Icons.chat_bubble_outline, size: 19),
                                            label: Text(
                                              post.commentsCount == 0 ? 'Discuss' : '${post.commentsCount} Comments',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Theme.of(context).cardColor,
            builder: (context) => _CreatePostSheet(onPost: _createPost),
          );
        },
        icon: const Icon(Icons.edit, color: Colors.white),
        label: const Text('Write a Post', style: TextStyle(color: Colors.white)),
        backgroundColor: const Color(0xFF3E2F2F),
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  final PostItem post;
  final UserProfile currentProfile;
  final VoidCallback onCommentAdded;

  const _CommentsSheet({
    required this.post,
    required this.currentProfile,
    required this.onCommentAdded,
  });

  @override
  State createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State {
  final TextEditingController _commentController = TextEditingController();
  List _comments = [];
  bool _isLoading = true;
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    _loadComments();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future _loadComments() async {
    final w = widget as _CommentsSheet;
    try {
      final rows = await supabase
          .from('post_comments')
          .select()
          .eq('post_id', w.post.id)
          .order('created_at', ascending: true);

      if (mounted) {
        setState(() {
          _comments = (rows as List).map((r) => CommentItem.fromMap(r as Map)).toList();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future _addComment() async {
    final w = widget as _CommentsSheet;
    final text = _commentController.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    _commentController.clear();

    try {
      await supabase.from('post_comments').insert({
        'post_id': w.post.id,
        'user_id': w.currentProfile.id,
        'author_handle': w.currentProfile.handle,
        'content': text,
      });
      w.onCommentAdded();
      await _loadComments();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not post comment: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2)),
            ),
            const Padding(
              padding: EdgeInsets.all(14.0),
              child: Text('Margin Notes & Replies', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _comments.isEmpty
                      ? const Center(child: Text('No comments yet. Start the discussion!'))
                      : ListView.builder(
                          controller: scrollController,
                          padding: const EdgeInsets.all(16),
                          itemCount: _comments.length,
                          itemBuilder: (context, index) {
                            final c = _comments[index] as CommentItem;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 14.0),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor: Theme.of(context).colorScheme.primary,
                                    child: Text(c.initial, style: const TextStyle(color: Colors.white, fontSize: 12)),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(c.authorHandle,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                            const SizedBox(width: 8),
                                            Text(c.timeAgo,
                                                style: TextStyle(fontSize: 11, color: Theme.of(context).disabledColor)),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(c.content, style: const TextStyle(fontSize: 14)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentController,
                      onSubmitted: (_) => _addComment(),
                      decoration: InputDecoration(
                        hintText: 'Add a margin note...',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(Icons.send, color: Theme.of(context).colorScheme.primary),
                    onPressed: _addComment,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreatePostSheet extends StatefulWidget {
  final Future Function(String) onPost;
  const _CreatePostSheet({required this.onPost});

  @override
  State createState() => _CreatePostSheetState();
}

class _CreatePostSheetState extends State {
  final TextEditingController _controller = TextEditingController();
  bool _isPosting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as _CreatePostSheet;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 16,
        right: 16,
        top: 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Write a Post', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, fontFamily: 'Georgia')),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Share a literary thought, a language question, or start a debate...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _isPosting
                ? null
                : () async {
                    if (_controller.text.trim().isEmpty) return;
                    setState(() => _isPosting = true);
                    await w.onPost(_controller.text);
                    if (mounted) Navigator.pop(context);
                  },
            child: Text(_isPosting ? 'Publishing...' : 'Publish to the Feed'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
