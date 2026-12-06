import 'package:supabase_flutter/supabase_flutter.dart';

import 'locations_api.dart';
import 'reports_api.dart';

class CommunityReportsApiException implements Exception {
  const CommunityReportsApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A user's report an admin verified: its published photos and comment,
/// shown on the place like a review.
class CommunityReport {
  const CommunityReport({
    required this.id,
    required this.date,
    required this.category,
    required this.comment,
    required this.contributor,
    required this.photos,
  });

  final String id;
  final DateTime? date;

  /// The feature or issue, such as "Accessible entrance".
  final String category;
  final String comment;

  /// First name and last initial ("June A."), never the full name or email.
  final String contributor;
  final List<PlacePhoto> photos;

  /// Reads a `get_place_community_reports` row; null when it has no id or
  /// no photos.
  static CommunityReport? fromRow(Map<dynamic, dynamic> row) {
    final id = row['report_id']?.toString() ?? '';
    final urls = [
      for (final url in (row['photo_urls'] as List? ?? const []))
        if (url is String && url.trim().isNotEmpty) url.trim(),
    ];
    if (id.isEmpty || urls.isEmpty) return null;
    final parts = parseReportDescription(row['description']?.toString() ?? '');
    final type = row['report_type']?.toString().trim() ?? '';
    final name = row['contributor']?.toString().trim() ?? '';
    final contributor = name.isEmpty ? 'NavAble user' : name;
    return CommunityReport(
      id: id,
      date: DateTime.tryParse(row['created_at']?.toString() ?? '')?.toLocal(),
      category:
          parts.category ?? (type.isEmpty ? 'Accessibility report' : type),
      comment: parts.detail.isEmpty
          ? parts.title
          : '${parts.title}: ${parts.detail}',
      contributor: contributor,
      photos: List.unmodifiable([
        for (final url in urls) PlacePhoto(url: url, contributor: contributor),
      ]),
    );
  }
}

/// The kind of feature a name means, such as "ramp" for "Wheelchair ramp"
/// or "Accessible ramp"; null when it names none.
String? _featureKind(String name) {
  const kinds = [
    (words: ['ramp'], kind: 'ramp'),
    (words: ['elevator', 'lift'], kind: 'elevator'),
    (words: ['restroom', 'toilet', 'comfort room'], kind: 'restroom'),
    (words: ['entrance', 'door'], kind: 'entrance'),
    (words: ['tactile'], kind: 'tactile'),
    (words: ['parking'], kind: 'parking'),
    (words: ['seat'], kind: 'seat'),
  ];
  final label = name.toLowerCase();
  for (final group in kinds) {
    if (group.words.any(label.contains)) return group.kind;
  }
  return null;
}

/// Whether a verified [report] shows [feature]: its category names the same
/// kind ("Accessible ramp" for "Wheelchair ramp"). Problem reports, such as
/// "Broken ramp", never count: they show what is missing, not where it is.
bool reportShowsFeature(CommunityReport report, String feature) {
  final category = report.category.toLowerCase();
  const problems = ['broken', 'blocked', 'construction', 'issue'];
  if (problems.any(category.contains)) return false;
  final kind = _featureKind(category);
  return kind != null && kind == _featureKind(feature);
}

/// The [reports] that show [feature], in their order.
List<CommunityReport> photosForFeature(
  List<CommunityReport> reports,
  String feature,
) => [
  for (final report in reports)
    if (reportShowsFeature(report, feature)) report,
];

/// Loads each place's reports once and keeps the result, failures too, so
/// rebuilding the place card never repeats a request.
class CommunityReportsCache {
  CommunityReportsCache([this._fetch = CommunityReportsApi.forLocation]);

  final Future<List<CommunityReport>> Function(String locationId) _fetch;
  final _reports = <String, Future<List<CommunityReport>>>{};
  final _failed = <String>{};

  Future<List<CommunityReport>> get(String locationId) =>
      _reports[locationId] ??= _fetch(locationId).catchError((Object error) {
        _failed.add(locationId);
        throw error;
      });

  /// Like [get], but asks again when the last attempt failed (Retry).
  Future<List<CommunityReport>> getOrRetry(String locationId) {
    if (_failed.remove(locationId)) _reports.remove(locationId);
    return get(locationId);
  }

  void clear() {
    _reports.clear();
    _failed.clear();
  }
}

abstract final class CommunityReportsApi {
  /// A place's verified community reports, newest first.
  static Future<List<CommunityReport>> forLocation(String locationId) async {
    try {
      final rows = await Supabase.instance.client.rpc(
        'get_place_community_reports',
        params: {'place': locationId},
      );
      return [
        for (final row in (rows as List).whereType<Map>())
          ?CommunityReport.fromRow(row),
      ];
    } on PostgrestException {
      throw const CommunityReportsApiException(
        "Couldn't load community photos.",
      );
    } on Exception {
      throw const CommunityReportsApiException(
        "Couldn't load community photos.",
      );
    }
  }
}
