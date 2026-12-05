import 'package:flutter/material.dart';
import '../models/app_models.dart';
import '../services/presence_service.dart';

class ParleyAvatar extends StatelessWidget {
  final UserProfile profile;
  final double radius;
  final bool showOnlineDot;
  final bool hasStatus;
  final bool hasUnseenStatus;
  final VoidCallback? onTap;

  const ParleyAvatar({
    super.key,
    required this.profile,
    this.radius = 22,
    this.showOnlineDot = true,
    this.hasStatus = false,
    this.hasUnseenStatus = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasUrl = profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty;
    final coreAvatar = CircleAvatar(
      radius: radius,
      backgroundColor: Theme.of(context).colorScheme.primary,
      backgroundImage: hasUrl ? NetworkImage(profile.avatarUrl!) : null,
      child: hasUrl
          ? null
          : Text(
              profile.initial,
              style: TextStyle(
                color: Colors.white,
                fontSize: radius * 0.85,
                fontWeight: FontWeight.bold,
              ),
            ),
    );

    final ringedAvatar = hasStatus
        ? Container(
            padding: const EdgeInsets.all(2.4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: hasUnseenStatus ? const Color(0xFF25D366) : Colors.grey.shade400,
                width: 2.4,
              ),
            ),
            child: coreAvatar,
          )
        : coreAvatar;

    final withPresence = showOnlineDot
        ? ValueListenableBuilder<Set<String>>(
            valueListenable: PresenceService.onlineUserIds,
            builder: (context, onlineIds, _) {
              final isOnline = onlineIds.contains(profile.id);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  ringedAvatar,
                  if (isOnline)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: (radius * 0.52).clamp(10.0, 15.0),
                        height: (radius * 0.52).clamp(10.0, 15.0),
                        decoration: BoxDecoration(
                          color: const Color(0xFF22C55E),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).scaffoldBackgroundColor,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          )
        : ringedAvatar;

    if (onTap == null) return withPresence;
    return GestureDetector(onTap: onTap, child: withPresence);
  }
}


class VerifiedBadge extends StatelessWidget {
  final bool isVerified;
  final double size;

  const VerifiedBadge({super.key, required this.isVerified, this.size = 16});

  @override
  Widget build(BuildContext context) {
    if (!isVerified) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 4.0),
      child: Tooltip(
        message: 'Verified Parley Scholar',
        child: Icon(Icons.verified, color: const Color(0xFF1D9BF0), size: size),
      ),
    );
  }
}
