import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../community_reports_api.dart';
import '../guides_api.dart';
import '../navable_design.dart';
import 'community_photos_sheet.dart';

/// The icon for an accessibility feature, matching the Home filter chips.
IconData iconForFeature(String name) {
  final feature = name.toLowerCase();
  if (feature.contains('ramp')) return Icons.accessible_forward_rounded;
  if (feature.contains('elevator')) return Icons.elevator_outlined;
  if (feature.contains('entrance')) return Icons.meeting_room_outlined;
  if (feature.contains('restroom') || feature.contains('toilet')) {
    return Icons.wc_rounded;
  }
  if (feature.contains('tactile')) return Icons.blind_rounded;
  if (feature.contains('parking')) return Icons.local_parking_rounded;
  if (feature.contains('seat')) return Icons.event_seat_outlined;
  return Icons.accessible_rounded;
}

/// A feature's exact spot, shown on the map while its guide is open.
class GuideSpot {
  const GuideSpot({required this.point, required this.icon});

  final LatLng point;
  final IconData icon;

  @override
  bool operator ==(Object other) =>
      other is GuideSpot && other.point == point && other.icon == icon;

  @override
  int get hashCode => Object.hash(point, icon);
}

/// The temporary round marker at a [GuideSpot]. Separate from the map's pins.
class GuideSpotMarker extends StatelessWidget {
  const GuideSpotMarker({super.key, required this.icon});

  static const size = 48.0;

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: NavAblePalette.greenDark,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Icon(icon, color: Colors.white, size: 24),
    );
  }
}

/// Floating feature icons above the place card. Tapping one opens where to
/// find that feature in place of the card.
class PlaceGuidePanel extends StatefulWidget {
  const PlaceGuidePanel({
    super.key,
    required this.locationId,
    required this.features,
    required this.isGuest,
    required this.placeCard,
    required this.loadGuides,
    required this.onSpotChanged,
    required this.onAddGuide,
    required this.onGoToSpot,
    required this.onDirections,
    this.onOpenChanged,
    this.loadCommunityReports,
    this.loadAllFeatures,
    this.onAddMissing,
  });

  final String locationId;
  final List<String> features;
  final bool isGuest;
  final Widget placeCard;
  final Future<List<FeatureGuide>> Function(String locationId) loadGuides;

  /// The place's verified reports; those about a feature show in its guide.
  final Future<List<CommunityReport>> Function(String locationId)?
  loadCommunityReports;

  /// The spot to show on the map; null when there is none.
  final ValueChanged<GuideSpot?> onSpotChanged;
  final ValueChanged<String> onAddGuide;
  final ValueChanged<FeatureGuide> onGoToSpot;
  final VoidCallback onDirections;

  /// Whether a feature's guide is showing in place of the place card.
  final ValueChanged<bool>? onOpenChanged;

  /// Every feature NavAble tracks. With [onAddMissing], a + icon follows the
  /// row while the place lacks some of them.
  final Future<List<GuideFeature>> Function()? loadAllFeatures;

  /// Called with the features the place has no icon for, in order.
  final ValueChanged<List<String>>? onAddMissing;

  @override
  State<PlaceGuidePanel> createState() => _PlaceGuidePanelState();
}

class _PlaceGuidePanelState extends State<PlaceGuidePanel> {
  /// Null until loaded, and after a failed load: the row then stays hidden
  /// rather than claiming that no guides exist.
  Map<String, List<FeatureGuide>>? _guides;
  String? _openFeature;
  int _request = 0;
  List<CommunityReport> _reports = const [];
  int _reportsRequest = 0;

  /// Null until loaded, and after a failed load: no + icon then.
  List<String>? _allFeatures;

  @override
  void initState() {
    super.initState();
    _load();
    _loadReports();
    _loadAllFeatures();
    _reportClosedAfterFrame();
  }

  /// A new panel starts closed, so nothing from an earlier place stays on
  /// the map. Waits for the frame because the parent is still building.
  void _reportClosedAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onSpotChanged(null);
      widget.onOpenChanged?.call(false);
    });
  }

  @override
  void didUpdateWidget(covariant PlaceGuidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locationId == widget.locationId) return;
    final hadGuideOpen = _openFeature != null;
    _guides = null;
    _openFeature = null;
    _reports = const [];
    _load();
    _loadReports();
    if (hadGuideOpen) _reportClosedAfterFrame();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final guides = await widget.loadGuides(widget.locationId);
      if (!mounted || request != _request) return;
      setState(() => _guides = guidesByFeature(guides));
    } on Exception {
      // Guides are extra help: the place card keeps working without them.
    }
  }

  Future<void> _loadReports() async {
    final load = widget.loadCommunityReports;
    if (load == null) return;
    final request = ++_reportsRequest;
    try {
      final reports = await load(widget.locationId);
      if (!mounted || request != _reportsRequest) return;
      setState(() => _reports = reports);
    } on Exception {
      // Visitors' photos are extra: guides work the same without them.
    }
  }

  Future<void> _loadAllFeatures() async {
    final load = widget.loadAllFeatures;
    if (load == null || widget.onAddMissing == null) return;
    try {
      final features = await load();
      if (!mounted) return;
      setState(() => _allFeatures = [for (final f in features) f.name]);
    } on Exception {
      // Adding a missing feature is extra: the row works without it.
    }
  }

  /// The place's listed features, then any others an admin approved a
  /// guide for.
  List<String> get _shownFeatures {
    final shown = [...widget.features];
    final keys = {for (final feature in shown) featureKey(feature)};
    for (final guides in (_guides ?? const {}).values) {
      final name = guides.first.featureName;
      if (keys.add(featureKey(name))) shown.add(name);
    }
    return shown;
  }

  /// Features the place has no icon for; empty until all features load.
  List<String> _missingFrom(List<String> shown) {
    final keys = {for (final feature in shown) featureKey(feature)};
    return [
      for (final feature in _allFeatures ?? const <String>[])
        if (!keys.contains(featureKey(feature))) feature,
    ];
  }

  List<FeatureGuide> _guidesFor(String feature) =>
      _guides?[featureKey(feature)] ?? const [];

  List<CommunityReport> _photosFor(String feature) =>
      photosForFeature(_reports, feature);

  void _showSpot(FeatureGuide? guide) {
    widget.onSpotChanged(
      guide != null && guide.hasPin
          ? GuideSpot(
              point: LatLng(guide.latitude!, guide.longitude!),
              icon: iconForFeature(guide.featureName),
            )
          : null,
    );
  }

  void _toggle(String feature) {
    if (_openFeature == feature) {
      _close();
      return;
    }
    setState(() => _openFeature = feature);
    _showSpot(_guidesFor(feature).firstOrNull);
    widget.onOpenChanged?.call(true);
  }

  void _close() {
    setState(() => _openFeature = null);
    widget.onSpotChanged(null);
    widget.onOpenChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final open = _openFeature;
    final shown = _shownFeatures;
    final missing = _missingFrom(shown);
    final onAddMissing = widget.onAddMissing;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_guides != null && (shown.isNotEmpty || missing.isNotEmpty))
          _FeatureIconRow(
            features: shown,
            hasGuide: (feature) => _guidesFor(feature).isNotEmpty,
            hasPhotos: (feature) => _photosFor(feature).isNotEmpty,
            selected: open,
            onTap: _toggle,
            onAddMissing: missing.isEmpty || onAddMissing == null
                ? null
                : () => onAddMissing(missing),
          ),
        if (open == null)
          _ConfirmedFeatures(
            confirmed: _guides == null
                ? null
                : {
                    for (final feature in shown)
                      if (_guidesFor(feature).isNotEmpty ||
                          _photosFor(feature).isNotEmpty)
                        featureKey(feature),
                  },
            child: widget.placeCard,
          )
        else if (_guidesFor(open).isEmpty)
          FeatureGuideEmptyView(
            featureName: open,
            isGuest: widget.isGuest,
            communityReports: _photosFor(open),
            onAdd: () => widget.onAddGuide(open),
            onClose: _close,
          )
        else
          FeatureGuideView(
            key: ValueKey(open),
            featureName: open,
            guides: _guidesFor(open),
            communityReports: _photosFor(open),
            isGuest: widget.isGuest,
            onGuideShown: _showSpot,
            onGoToSpot: widget.onGoToSpot,
            onDirections: widget.onDirections,
            onAddAnother: () => widget.onAddGuide(open),
            onClose: _close,
          ),
      ],
    );
  }
}

/// Which of a [PlaceGuidePanel]'s features visitors confirmed with an
/// approved guide or a verified photo, for the [PlaceFeatureTags] in its
/// place card. Null until the guides load.
class _ConfirmedFeatures extends InheritedWidget {
  const _ConfirmedFeatures({required this.confirmed, required super.child});

  final Set<String>? confirmed;

  static Set<String>? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ConfirmedFeatures>()
      ?.confirmed;

  @override
  bool updateShouldNotify(_ConfirmedFeatures oldWidget) {
    final before = oldWidget.confirmed;
    final now = confirmed;
    if (before == null || now == null) return before != now;
    return before.length != now.length || !before.containsAll(now);
  }
}

/// A place's feature tags. Inside a [PlaceGuidePanel] they show which
/// features visitors confirmed (green, with a check) and which only NavAble
/// listed (dashed); anywhere else, or before guides load, they show plainly.
class PlaceFeatureTags extends StatelessWidget {
  const PlaceFeatureTags({super.key, required this.features});

  final List<String> features;

  @override
  Widget build(BuildContext context) {
    final confirmed = _ConfirmedFeatures.of(context);
    bool isConfirmed(String feature) =>
        confirmed?.contains(featureKey(feature)) ?? false;
    final anyConfirmed = features.any(isConfirmed);
    final anyListed = confirmed != null && !features.every(isConfirmed);
    const legendStyle = TextStyle(color: NavAblePalette.text, fontSize: 11);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final feature in features)
              _FeatureTag(
                label: feature,
                state: confirmed == null
                    ? _TagState.plain
                    : isConfirmed(feature)
                    ? _TagState.confirmed
                    : _TagState.listed,
              ),
          ],
        ),
        if (anyConfirmed || anyListed) ...[
          const SizedBox(height: 5),
          ExcludeSemantics(
            child: Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                if (anyConfirmed)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 12,
                        color: NavAblePalette.greenDark,
                      ),
                      SizedBox(width: 3),
                      Text('Confirmed by visitors', style: legendStyle),
                    ],
                  ),
                if (anyListed)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomPaint(
                        size: Size(14, 9),
                        painter: _DashedBoxPainter(),
                      ),
                      SizedBox(width: 3),
                      Text('Listed by NavAble', style: legendStyle),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

enum _TagState { plain, confirmed, listed }

class _FeatureTag extends StatelessWidget {
  const _FeatureTag({required this.label, required this.state});

  static const _green = Color(0xFF147A39);
  static const _gray = Color(0xFF5A6773);

  final String label;
  final _TagState state;

  @override
  Widget build(BuildContext context) {
    final listed = state == _TagState.listed;
    final text = Text(
      label.toUpperCase(),
      style: TextStyle(
        color: listed ? _gray : _green,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: state == _TagState.confirmed
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_rounded, size: 12, color: _green),
                const SizedBox(width: 3),
                Flexible(child: text),
              ],
            )
          : text,
    );
    return Semantics(
      label: switch (state) {
        _TagState.plain => label,
        _TagState.confirmed => '$label, confirmed by visitors',
        _TagState.listed => '$label, listed by NavAble, not confirmed yet',
      },
      excludeSemantics: true,
      child: listed
          ? CustomPaint(painter: const _DashedBoxPainter(), child: content)
          : DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFDDF8E4),
                borderRadius: BorderRadius.circular(5),
              ),
              child: content,
            ),
    );
  }
}

/// A dashed rounded outline: a feature only NavAble listed.
class _DashedBoxPainter extends CustomPainter {
  const _DashedBoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF7D8B97)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          const Radius.circular(5),
        ),
      );
    for (final metric in outline.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += 6) {
        canvas.drawPath(metric.extractPath(start, start + 3.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBoxPainter oldDelegate) => false;
}

class _FeatureIconRow extends StatefulWidget {
  const _FeatureIconRow({
    required this.features,
    required this.hasGuide,
    required this.hasPhotos,
    required this.selected,
    required this.onTap,
    this.onAddMissing,
  });

  final List<String> features;
  final bool Function(String feature) hasGuide;
  final bool Function(String feature) hasPhotos;
  final String? selected;
  final ValueChanged<String> onTap;

  /// Shows a + icon after the features when set.
  final VoidCallback? onAddMissing;

  @override
  State<_FeatureIconRow> createState() => _FeatureIconRowState();
}

class _FeatureIconRowState extends State<_FeatureIconRow>
    with SingleTickerProviderStateMixin {
  static const _lift = 5.0;

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _float.stop();
      _float.value = 0;
    } else if (!_float.isAnimating) {
      _float.repeat();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget floating(int index, Widget child) => AnimatedBuilder(
      animation: _float,
      builder: (context, child) => Transform.translate(
        offset: Offset(
          0,
          _float.isAnimating
              ? -_lift *
                    (0.5 + 0.5 * math.sin(2 * math.pi * _float.value + index))
              : 0,
        ),
        child: child,
      ),
      child: child,
    );
    final onAddMissing = widget.onAddMissing;
    // Wraps onto a second line, so no icon is ever cut off at the edge.
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, _lift + 2, 2, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8 + _lift,
        children: [
          for (final (index, feature) in widget.features.indexed)
            floating(
              index,
              _FeatureIcon(
                feature: feature,
                hasGuide: widget.hasGuide(feature),
                hasPhotos: widget.hasPhotos(feature),
                selected: widget.selected == feature,
                onTap: () => widget.onTap(feature),
              ),
            ),
          if (onAddMissing != null)
            floating(
              widget.features.length,
              _AddMissingIcon(onTap: onAddMissing),
            ),
        ],
      ),
    );
  }
}

class _FeatureIcon extends StatelessWidget {
  const _FeatureIcon({
    required this.feature,
    required this.hasGuide,
    required this.hasPhotos,
    required this.selected,
    required this.onTap,
  });

  static const _size = 48.0;

  final String feature;
  final bool hasGuide;

  /// Verified photos from visitors show this feature.
  final bool hasPhotos;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasHelp = hasGuide || hasPhotos;
    final Color fill;
    final Color iconColor;
    if (selected) {
      fill = NavAblePalette.greenDark;
      iconColor = Colors.white;
    } else if (hasHelp) {
      fill = Colors.white;
      iconColor = NavAblePalette.greenDark;
    } else {
      fill = const Color(0xFFE6EAE7);
      iconColor = const Color(0xFF5A6773);
    }
    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label: hasGuide
          ? '$feature, where to find it'
          : hasPhotos
          ? '$feature, verified photos'
          : '$feature, no guide yet',
      excludeSemantics: true,
      child: Tooltip(
        message: feature,
        child: SizedBox.square(
          key: ValueKey('guide-icon-${featureKey(feature)}'),
          dimension: _size,
          child: Material(
            color: fill,
            shape: const CircleBorder(),
            elevation: 5,
            shadowColor: Colors.black54,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: CustomPaint(
                painter: _IconRingPainter(
                  color: selected
                      ? Colors.white
                      : hasHelp
                      ? NavAblePalette.green
                      : const Color(0xFF7D8B97),
                  dashed: !hasHelp && !selected,
                ),
                child: Center(
                  child: Icon(iconForFeature(feature), color: iconColor),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A place NavAble does not list yet: the + icon above its card asks
/// visitors to add what it has, for an admin to verify.
class PlaceAddFeaturePanel extends StatelessWidget {
  const PlaceAddFeaturePanel({
    super.key,
    required this.placeCard,
    required this.onAdd,
  });

  final Widget placeCard;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FeatureIconRow(
          features: const [],
          hasGuide: (_) => false,
          hasPhotos: (_) => false,
          selected: null,
          onTap: (_) {},
          onAddMissing: onAdd,
        ),
        placeCard,
      ],
    );
  }
}

/// "+": suggest a feature the place has that NavAble does not list yet.
class _AddMissingIcon extends StatelessWidget {
  const _AddMissingIcon({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      onTap: onTap,
      label: 'Add a feature this place has',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Add a missing feature',
        child: SizedBox.square(
          key: const ValueKey('guide-icon-add-missing'),
          dimension: _FeatureIcon._size,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 5,
            shadowColor: Colors.black54,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: CustomPaint(
                painter: const _IconRingPainter(
                  color: NavAblePalette.greenDark,
                  dashed: false,
                ),
                child: const Center(
                  child: Icon(
                    Icons.add_rounded,
                    color: NavAblePalette.greenDark,
                    size: 30,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ring around a feature icon: solid with a guide or verified photos,
/// dashed without either.
class _IconRingPainter extends CustomPainter {
  const _IconRingPainter({required this.color, required this.dashed});

  static const _dashes = 14;

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final rect = (Offset.zero & size).deflate(1);
    if (!dashed) {
      canvas.drawOval(rect, paint);
      return;
    }
    const step = 2 * math.pi / _dashes;
    for (var dash = 0; dash < _dashes; dash++) {
      canvas.drawArc(rect, dash * step, step * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _IconRingPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.dashed != dashed;
}

/// "Where to find it" on a place's details: one row per feature, opening its
/// guide in a sheet. Stays hidden until the guides have loaded.
class PlaceGuideList extends StatefulWidget {
  const PlaceGuideList({
    super.key,
    required this.locationId,
    required this.features,
    required this.isGuest,
    required this.loadGuides,
    required this.onAddGuide,
    required this.onGoToSpot,
    required this.onDirections,
    this.loadCommunityReports,
  });

  final String locationId;
  final List<String> features;
  final bool isGuest;
  final Future<List<FeatureGuide>> Function(String locationId) loadGuides;
  final ValueChanged<String> onAddGuide;
  final ValueChanged<FeatureGuide> onGoToSpot;
  final VoidCallback onDirections;

  /// The place's verified reports; those about a feature show in its guide.
  final Future<List<CommunityReport>> Function(String locationId)?
  loadCommunityReports;

  @override
  State<PlaceGuideList> createState() => _PlaceGuideListState();
}

class _PlaceGuideListState extends State<PlaceGuideList> {
  Map<String, List<FeatureGuide>>? _guides;
  List<CommunityReport> _reports = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _loadReports();
  }

  Future<void> _loadReports() async {
    final load = widget.loadCommunityReports;
    if (load == null) return;
    try {
      final reports = await load(widget.locationId);
      if (mounted) setState(() => _reports = reports);
    } on Exception {
      // Visitors' photos are extra: guides work the same without them.
    }
  }

  Future<void> _load() async {
    try {
      final guides = await widget.loadGuides(widget.locationId);
      if (mounted) setState(() => _guides = guidesByFeature(guides));
    } on Exception {
      // The rest of the place details work without guides.
    }
  }

  void _open(String feature, List<FeatureGuide> guides) {
    final photos = photosForFeature(_reports, feature);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        void close() => Navigator.of(sheet).pop();
        void add() {
          close();
          widget.onAddGuide(feature);
        }

        return Padding(
          padding: const EdgeInsets.all(NavAbleSpacing.sm),
          child: guides.isEmpty
              ? FeatureGuideEmptyView(
                  featureName: feature,
                  isGuest: widget.isGuest,
                  communityReports: photos,
                  onAdd: add,
                  onClose: close,
                )
              : FeatureGuideView(
                  featureName: feature,
                  guides: guides,
                  communityReports: photos,
                  isGuest: widget.isGuest,
                  onGuideShown: (_) {},
                  onGoToSpot: widget.onGoToSpot,
                  onDirections: widget.onDirections,
                  onAddAnother: add,
                  onClose: close,
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final guides = _guides;
    if (guides == null || widget.features.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 18),
        Semantics(
          header: true,
          child: Text(
            'Where to find it',
            style: TextStyle(
              color: context.navAblePrimaryText,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(height: 4),
        for (final feature in widget.features)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              iconForFeature(feature),
              color: NavAblePalette.greenDark,
            ),
            title: Text(feature),
            subtitle: Text(
              (guides[featureKey(feature)] ?? const []).isNotEmpty
                  ? 'See the guide'
                  : photosForFeature(_reports, feature).isNotEmpty
                  ? 'Verified photos from visitors'
                  : 'No guide yet',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () =>
                _open(feature, guides[featureKey(feature)] ?? const []),
          ),
      ],
    );
  }
}

/// A white card with a title and a close button, used by both guide views.
class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.title,
    required this.closeTooltip,
    required this.onClose,
    required this.children,
  });

  final String title;
  final String closeTooltip;
  final VoidCallback? onClose;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return NavAbleLightTheme(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.55,
        ),
        child: Material(
          color: Colors.white,
          elevation: 6,
          shadowColor: Colors.black54,
          borderRadius: BorderRadius.circular(NavAbleRadius.card),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: NavAblePalette.navy,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (onClose != null)
                      IconButton(
                        tooltip: closeTooltip,
                        onPressed: onClose,
                        icon: const Icon(Icons.close_rounded),
                        color: NavAblePalette.navy,
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where to find a feature: the written location, two photos and, when the
/// spot has a pin, a way to go there. Steps through several spots.
class FeatureGuideView extends StatefulWidget {
  const FeatureGuideView({
    super.key,
    required this.featureName,
    required this.guides,
    required this.onGuideShown,
    required this.onGoToSpot,
    required this.onDirections,
    required this.onAddAnother,
    required this.isGuest,
    this.onClose,
    this.communityReports = const [],
  });

  final String featureName;
  final List<FeatureGuide> guides;

  /// Verified reports about this feature, shown on request under the guide.
  final List<CommunityReport> communityReports;

  /// Called when the user steps to another spot.
  final ValueChanged<FeatureGuide> onGuideShown;
  final ValueChanged<FeatureGuide> onGoToSpot;
  final VoidCallback onDirections;
  final VoidCallback onAddAnother;
  final bool isGuest;
  final VoidCallback? onClose;

  @override
  State<FeatureGuideView> createState() => _FeatureGuideViewState();
}

class _FeatureGuideViewState extends State<FeatureGuideView> {
  int _index = 0;
  bool _showPhotos = false;

  void _step(int by) {
    setState(() => _index += by);
    widget.onGuideShown(widget.guides[_index]);
  }

  @override
  Widget build(BuildContext context) {
    final guide = widget.guides[_index.clamp(0, widget.guides.length - 1)];
    final count = widget.guides.length;
    const detail = TextStyle(color: NavAblePalette.text, fontSize: 13);
    return _GuideCard(
      title: widget.featureName,
      closeTooltip: 'Close guide',
      onClose: widget.onClose,
      children: [
        if (count > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Previous spot',
                onPressed: _index == 0 ? null : () => _step(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(
                  'Spot ${_index + 1} of $count',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: NavAblePalette.navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next spot',
                onPressed: _index == count - 1 ? null : () => _step(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        Text(
          guide.whereText,
          style: const TextStyle(
            color: NavAblePalette.navy,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
        if (guide.floor case final floor?) ...[
          const SizedBox(height: 3),
          Text('Floor: $floor', style: detail),
        ],
        if (guide.landmark case final landmark?) ...[
          const SizedBox(height: 3),
          Text('Near: $landmark', style: detail),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _GuidePhoto(
                url: guide.featurePhotoUrl,
                label: 'Photo of the ${widget.featureName}',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _GuidePhoto(
                url: guide.nearbyPhotoUrl,
                label: 'Photo of what is nearby',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Row(
          children: [
            Icon(
              Icons.verified_rounded,
              color: NavAblePalette.greenDark,
              size: 16,
            ),
            SizedBox(width: 5),
            Flexible(
              child: Text(
                'Verified by NavAble',
                style: TextStyle(
                  color: NavAblePalette.greenDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (guide.hasPin) ...[
          FilledButton.icon(
            onPressed: () => widget.onGoToSpot(guide),
            icon: const Icon(Icons.directions_rounded),
            label: const Text('Go to this spot'),
          ),
          const SizedBox(height: 4),
          const Text(
            'Google Maps may not show an accessible route.',
            textAlign: TextAlign.center,
            style: TextStyle(color: NavAblePalette.text, fontSize: 11),
          ),
        ] else
          FilledButton.icon(
            onPressed: widget.onDirections,
            icon: const Icon(Icons.directions_rounded),
            label: const Text('Directions'),
          ),
        if (!widget.isGuest)
          TextButton(
            onPressed: widget.onAddAnother,
            child: const Text('Add another spot'),
          ),
        if (widget.communityReports case final reports
            when reports.isNotEmpty) ...[
          TextButton.icon(
            onPressed: () => setState(() => _showPhotos = !_showPhotos),
            icon: Icon(
              _showPhotos
                  ? Icons.expand_less_rounded
                  : Icons.photo_library_outlined,
            ),
            label: Text(
              '${reports.length} verified '
              '${reports.length == 1 ? 'photo' : 'photos'} from visitors',
            ),
          ),
          if (_showPhotos)
            for (final report in reports)
              CommunityReportCard(
                report: report,
                placeName: widget.featureName,
              ),
        ],
      ],
    );
  }
}

/// A guide photo; tapping it opens it full screen.
class _GuidePhoto extends StatelessWidget {
  const _GuidePhoto({required this.url, required this.label});

  final String url;
  final String label;

  Widget _unavailable() => const ColoredBox(
    color: Color(0xFFE4EDE6),
    child: Center(
      child: Padding(
        padding: EdgeInsets.all(6),
        child: Text(
          'Photo unavailable',
          textAlign: TextAlign.center,
          style: TextStyle(color: NavAblePalette.text, fontSize: 11),
        ),
      ),
    ),
  );

  void _enlarge(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  semanticLabel: label,
                  errorBuilder: (_, _, _) => _unavailable(),
                ),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  tooltip: 'Close photo',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$label. Opens larger.',
      onTap: () => _enlarge(context),
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(NavAbleRadius.tile),
        child: SizedBox(
          height: 88,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _unavailable(),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(onTap: () => _enlarge(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown for a feature nobody has written a guide for yet.
class FeatureGuideEmptyView extends StatelessWidget {
  const FeatureGuideEmptyView({
    super.key,
    required this.featureName,
    required this.isGuest,
    required this.onAdd,
    this.onClose,
    this.communityReports = const [],
  });

  final String featureName;
  final bool isGuest;
  final VoidCallback onAdd;
  final VoidCallback? onClose;

  /// Verified reports about this feature: no exact spot, but proof it's here.
  final List<CommunityReport> communityReports;

  @override
  Widget build(BuildContext context) {
    const note = TextStyle(color: NavAblePalette.text, fontSize: 13);
    return _GuideCard(
      title: featureName,
      closeTooltip: 'Close guide',
      onClose: onClose,
      children: [
        if (communityReports.isEmpty)
          const Text(
            'Listed by NavAble. No visitor has confirmed it yet.',
            style: note,
          )
        else ...[
          const Text(
            'No exact spot yet, but visitors shared these verified photos.',
            style: note,
          ),
          const SizedBox(height: 10),
          for (final report in communityReports)
            CommunityReportCard(report: report, placeName: featureName),
        ],
        const SizedBox(height: 10),
        if (isGuest)
          Text(
            communityReports.isEmpty
                ? 'Sign in to help confirm it'
                : 'Sign in to add where to find it',
            style: const TextStyle(
              color: NavAblePalette.navy,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          )
        else
          OutlinedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: Text(
              communityReports.isEmpty
                  ? 'Help confirm it'
                  : 'Add where to find it',
            ),
          ),
      ],
    );
  }
}
