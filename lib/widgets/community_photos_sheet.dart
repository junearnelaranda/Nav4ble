import 'package:flutter/material.dart';

import '../community_reports_api.dart';
import '../navable_design.dart';
import 'place_photo_carousel.dart';

/// Opens a place's verified community reports in a bottom sheet, styled
/// like the reviews sheet.
Future<void> showCommunityPhotosSheet(
  BuildContext context, {
  required String placeName,
  required Future<List<CommunityReport>> Function() load,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.navAbleSurface,
    barrierColor: NavAblePalette.navy.withValues(alpha: 0.42),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (context) =>
        CommunityPhotosSheet(placeName: placeName, load: load),
  );
}

/// Verified photos and notes from visitors, one card per report.
class CommunityPhotosSheet extends StatefulWidget {
  const CommunityPhotosSheet({
    super.key,
    required this.placeName,
    required this.load,
  });

  final String placeName;
  final Future<List<CommunityReport>> Function() load;

  @override
  State<CommunityPhotosSheet> createState() => _CommunityPhotosSheetState();
}

class _CommunityPhotosSheetState extends State<CommunityPhotosSheet> {
  List<CommunityReport>? _reports;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final reports = await widget.load();
      if (mounted) setState(() => _reports = reports);
    } on CommunityReportsApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Exception {
      if (mounted) setState(() => _error = "Couldn't load community photos.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    final secondary = TextStyle(color: context.navAbleSecondaryText);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFCFD6DC),
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            child: Text(
              'Community photos',
              style: TextStyle(
                color: context.navAblePrimaryText,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          if (reports != null && reports.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '${reports.length} verified '
              '${reports.length == 1 ? 'report' : 'reports'}'
              ' · photos and notes from visitors',
              style: secondary.copyWith(fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          if (_error case final error?)
            Row(
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 20,
                  color: context.navAbleSecondaryText,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(error, style: secondary)),
                TextButton(onPressed: _load, child: const Text('Retry')),
              ],
            )
          else if (reports == null)
            const Center(child: CircularProgressIndicator())
          else if (reports.isEmpty)
            Row(
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: 20,
                  color: context.navAbleSecondaryText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No verified community photos yet.',
                    style: secondary,
                  ),
                ),
              ],
            )
          else
            for (final report in reports)
              CommunityReportCard(report: report, placeName: widget.placeName),
        ],
      ),
    );
  }
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _initials(String name) {
  final words = name
      .replaceAll('.', '')
      .split(' ')
      .where((word) => word.isNotEmpty)
      .take(2);
  final letters = words.map((word) => word[0].toUpperCase()).join();
  return letters.isEmpty ? '?' : letters;
}

/// One verified report: who, when, its photos and comment.
class CommunityReportCard extends StatelessWidget {
  const CommunityReportCard({
    super.key,
    required this.report,
    required this.placeName,
  });

  final CommunityReport report;
  final String placeName;

  @override
  Widget build(BuildContext context) {
    final date = report.date;
    final meta = [
      if (date != null) '${_months[date.month - 1]} ${date.day}',
      report.category,
    ].join(' · ');
    final count = report.photos.length;
    return Semantics(
      container: true,
      label:
          '${report.contributor}, ${report.category}, '
          '$count ${count == 1 ? 'photo' : 'photos'}. ${report.comment}',
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFE3E8EC)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: NavAblePalette.navy,
                    child: Text(
                      _initials(report.contributor),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.contributor,
                          style: TextStyle(
                            color: context.navAblePrimaryText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          meta,
                          style: TextStyle(
                            color: context.navAbleSecondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) => Semantics(
                  button: true,
                  label: 'Photo ${index + 1} of $count. Opens larger.',
                  child: InkWell(
                    key: ValueKey('community-photo-${report.id}-$index'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showPlacePhotoViewer(
                      context,
                      photos: report.photos,
                      initialIndex: index,
                      placeName: placeName,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        report.photos[index].url,
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 64,
                          height: 64,
                          color: const Color(0xFFE4EDE6),
                          child: const Icon(
                            Icons.image_not_supported_outlined,
                            color: Color(0xFF5A6773),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (report.comment.isNotEmpty) ...[
              const SizedBox(height: 10),
              ExcludeSemantics(
                child: Text(
                  report.comment,
                  style: TextStyle(
                    color: context.navAblePrimaryText,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            const ExcludeSemantics(
              child: Text(
                '✓ Verified by NavAble',
                style: TextStyle(
                  color: NavAblePalette.greenDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
