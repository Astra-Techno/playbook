import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'day_strip.dart';
import '../home_logic.dart';
import '../../../core/lang.dart';

/// Shared with CourtDetailsScreen so the photo flies from card to header.
String venuePhotoHeroTag(Object? courtId) => 'venue-photo-$courtId';

/// Slanted like a jersey number plate.
Widget slanted(Widget child) => Transform(
      transform: Matrix4.skewX(-0.17),
      alignment: Alignment.center,
      child: child,
    );

class VenueCard extends StatefulWidget {
  final Map<String, dynamic> venue;
  final int index;
  final bool isFavorited;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  const VenueCard({
    super.key,
    required this.venue,
    required this.index,
    required this.isFavorited,
    required this.onTap,
    required this.onFavorite,
  });

  @override
  State<VenueCard> createState() => _VenueCardState();
}

class _VenueCardState extends State<VenueCard> with TickerProviderStateMixin {
  late final AnimationController _heartController;
  late final AnimationController _entranceController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;
  bool _pressing = false;

  @override
  void initState() {
    super.initState();
    _heartController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOut,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOutCubic,
    ));

    // Cap stagger delay to avoid long delays on large lists
    final delay = Duration(milliseconds: 80 * widget.index.clamp(0, 5));
    Future.delayed(delay, () {
      if (mounted) _entranceController.forward();
    });
  }

  @override
  void dispose() {
    _heartController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  void _onFavoriteTap() {
    _heartController.forward(from: 0);
    widget.onFavorite();
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = getVenueImage(widget.venue);
    final rate = venueListRate(widget.venue);
    final rating = widget.venue['avg_rating'];
    final reviewCount = int.tryParse('${widget.venue['review_count'] ?? 0}') ?? 0;
    // The API sends `type`; `sport_type` is kept for older payloads.
    final sportType = '${widget.venue['type'] ?? widget.venue['sport_type'] ?? ''}';
    final openNow = isOpenNow(widget.venue, DateTime.now());
    final statusText = openNow
        ? trf('Open now · till {0}', [clockLabel(widget.venue['close_time'] ?? '22:00:00')])
        : trf('Closed · opens {0}', [clockLabel(widget.venue['open_time'] ?? '06:00:00')]);
    final category = sportCategories.firstWhere(
      (c) => c.id == sportType,
      orElse: () => sportCategories.first,
    );

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressing = true),
          onTapUp: (_) => setState(() => _pressing = false),
          onTapCancel: () => setState(() => _pressing = false),
          child: AnimatedScale(
            scale: _pressing ? 0.975 : 1.0,
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 40,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              clipBehavior: Clip.hardEdge,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Image section
                  Stack(
                    children: [
                      // Main image
                      AspectRatio(
                        aspectRatio: 16 / 10,
                        child: Hero(
                          tag: venuePhotoHeroTag(widget.venue['id']),
                          child: CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            color: AppColors.surfaceDim,
                            child: Center(
                              child: Icon(Icons.sports_tennis, size: 40, color: AppColors.textDisabled),
                            ),
                          ),
                          errorWidget: (_, __, ___) => Container(
                            color: AppColors.surfaceDim,
                            child: Center(
                              child: Icon(Icons.image_not_supported_outlined, size: 40, color: AppColors.textDisabled),
                            ),
                          ),
                        ),
                        ),
                      ),

                      // Bottom gradient overlay
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.transparent,
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.5),
                              ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.4, 1.0],
                            ),
                          ),
                        ),
                      ),

                      // Top row: badge + favorite
                      Positioned(
                        top: 12,
                        left: 12,
                        right: 12,
                        child: Row(
                          children: [
                            if (sportType.isNotEmpty)
                              slanted(_AnimatedBadge(
                                text: tr(category.label).toUpperCase(),
                                leading: SportIcon(sportType, size: 13, tint: Colors.white, fallback: category.icon),
                                color: sportTint(sportType).bg,
                                textColor: sportTint(sportType).fg,
                              )),
                            const Spacer(),
                            // Favorite button
                            GestureDetector(
                              onTap: _onFavoriteTap,
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 1.0, end: 1.3).animate(
                                  CurvedAnimation(
                                    parent: _heartController,
                                    curve: Curves.easeOutBack,
                                  ),
                                ),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.95),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.12),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Icon(
                                    widget.isFavorited ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    size: 18,
                                    color: widget.isFavorited ? AppColors.playerPrimary : AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Bottom left: Price tag
                      if (rate != null)
                        Positioned(
                          bottom: 12,
                          left: 12,
                          child: slanted(Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  if (venueRateVaries(widget.venue))
                                    const TextSpan(text: 'from ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textSecondary)),
                                  TextSpan(
                                    text: rupees(rate),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                      color: AppColors.playerInk,
                                    ),
                                  ),
                                  TextSpan(
                                    text: '/hr',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )),
                        ),

                      // Bottom right: Rating
                      if (rating != null)
                        Positioned(
                          bottom: 12,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.secondary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, size: 14, color: Colors.white),
                                const SizedBox(width: 3),
                                Text(
                                  (double.tryParse('$rating') ?? 0).toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),

                  // Card body
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Name + verified badge
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.venue['name'] ?? '',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.playerInk,
                                  height: 1.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (widget.venue['is_verified'] == true) ...[
                              const SizedBox(width: 5),
                              const Icon(Icons.verified_rounded, size: 17, color: AppColors.playerPrimary),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),

                        // Location
                        Row(
                          children: [
                            Icon(AppIcons.mapPin, size: 13, color: AppColors.playerPrimary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                widget.venue['distance_km'] != null
                                    ? trf('{0} km away', [widget.venue['distance_km']])
                                    : widget.venue['location'] ?? tr('Nearby'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        // Matchday day strip for the chosen time (set by Home once strips load).
                        if (widget.venue['strip'] is String) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Text(
                                widget.venue['free_from'] == null ? tr('No free hour left') : freeLabel(widget.venue),
                                style: AppFonts.score(fontSize: 14, color: widget.venue['free_from'] == null ? AppColors.textMuted : sportTint(widget.venue['type']).fg),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          DayStrip(
                            strip: widget.venue['strip'] as String,
                            tone: sportTint(widget.venue['type']).fg,
                            date: widget.venue['strip_date'] as String?,
                            firstHour: int.tryParse('${widget.venue['strip_first'] ?? 6}') ?? 6,
                            highlightHour: freeHour(widget.venue),
                          ),
                        ],
                        const SizedBox(height: 12),

                        // Footer divider
                        Container(
                          height: 1,
                          color: AppColors.borderLight,
                        ),
                        const SizedBox(height: 12),

                        // Footer: status + reviews
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: openNow
                                    ? AppColors.secondary.withValues(alpha: 0.08)
                                    : AppColors.surfaceDim,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: openNow ? AppColors.secondary : AppColors.textMuted,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      statusText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: openNow ? AppColors.secondary : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ),
                            if (reviewCount > 0) ...[
                              const SizedBox(width: 8),
                              Row(
                                children: [
                                  Icon(Icons.chat_bubble_outline_rounded, size: 13, color: AppColors.textMuted),
                                  const SizedBox(width: 4),
                                  Text(
                                    reviewCount == 1 ? tr('1 review') : trf('{0} reviews', [reviewCount]),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedBadge extends StatelessWidget {
  final String text;
  final Color color;
  final Color textColor;
  final Widget? leading;

  const _AnimatedBadge({
    required this.text,
    required this.color,
    required this.textColor,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}
