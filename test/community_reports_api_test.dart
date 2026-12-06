import 'package:flutter_test/flutter_test.dart';
import 'package:navable/community_reports_api.dart';
import 'package:navable/reports_api.dart';

void main() {
  test('parses an app-written report', () {
    final report = CommunityReport.fromRow({
      'report_id': 'r1',
      'created_at': '2026-11-20T03:00:00Z',
      'report_type': 'Others',
      'description': '[Accessible entrance] Side door: wide, no steps',
      'contributor': 'June A.',
      'photo_urls': ['https://x/a.jpg', 'https://x/b.jpg'],
    })!;
    expect(report.id, 'r1');
    expect(report.category, 'Accessible entrance');
    expect(report.comment, 'Side door: wide, no steps');
    expect(report.contributor, 'June A.');
    expect(report.date, isNotNull);
    expect(report.photos.map((p) => p.url), [
      'https://x/a.jpg',
      'https://x/b.jpg',
    ]);
    expect(report.photos.every((p) => p.contributor == 'June A.'), isTrue);
  });

  test('falls back for other descriptions', () {
    final report = CommunityReport.fromRow({
      'report_id': 'r2',
      'report_type': 'Others',
      'description': 'Ramp is steep',
      'contributor': '',
      'photo_urls': ['https://x/a.jpg'],
    })!;
    expect(report.category, 'Others');
    expect(report.comment, 'Ramp is steep');
    expect(report.contributor, 'NavAble user');
  });

  test('uses only the title when there is no detail', () {
    final report = CommunityReport.fromRow({
      'report_id': 'r3',
      'description': '[Ramp] Side ramp: ',
      'photo_urls': ['https://x/a.jpg'],
    })!;
    expect(report.category, 'Ramp');
    expect(report.comment, 'Side ramp');
  });

  test('skips rows without photos or id', () {
    expect(
      CommunityReport.fromRow({'report_id': 'r1', 'photo_urls': []}),
      isNull,
    );
    expect(
      CommunityReport.fromRow({
        'photo_urls': ['https://x/a.jpg'],
      }),
      isNull,
    );
  });

  group('CommunityReportsCache', () {
    test('asks once per place, also after a failure', () async {
      var calls = 0;
      final cache = CommunityReportsCache((id) async {
        calls++;
        throw const CommunityReportsApiException('offline');
      });
      for (var i = 0; i < 3; i++) {
        await expectLater(cache.get('p1'), throwsA(isA<Exception>()));
      }
      expect(calls, 1);
    });

    test('getOrRetry asks again only after a failure', () async {
      var calls = 0;
      var fail = true;
      final cache = CommunityReportsCache((id) async {
        calls++;
        if (fail) throw const CommunityReportsApiException('offline');
        return const <CommunityReport>[];
      });
      await expectLater(cache.get('p1'), throwsA(isA<Exception>()));
      fail = false;
      expect(await cache.getOrRetry('p1'), isEmpty);
      expect(await cache.getOrRetry('p1'), isEmpty);
      expect(calls, 2);
    });

    test('clear forgets every place', () async {
      var calls = 0;
      final cache = CommunityReportsCache((id) async {
        calls++;
        return const <CommunityReport>[];
      });
      await cache.get('p1');
      cache.clear();
      await cache.get('p1');
      expect(calls, 2);
    });
  });

  group('reportShowsFeature', () {
    CommunityReport report(String category) => CommunityReport(
      id: 'r1',
      date: null,
      category: category,
      comment: 'Main door',
      contributor: 'June A.',
      photos: const [],
    );

    test('matches the same kind of feature under another name', () {
      expect(
        reportShowsFeature(report('Accessible ramp'), 'Wheelchair ramp'),
        isTrue,
      );
      expect(reportShowsFeature(report('Elevator access'), 'Elevator'), isTrue);
      expect(
        reportShowsFeature(report('Accessible toilet'), 'Accessible restroom'),
        isTrue,
      );
      expect(
        reportShowsFeature(report('Step-free entrance'), 'Accessible entrance'),
        isTrue,
      );
      expect(
        reportShowsFeature(report('Wheelchair parking'), 'PWD parking'),
        isTrue,
      );
    });

    test('never matches another feature', () {
      expect(
        reportShowsFeature(report('Accessible ramp'), 'Elevator'),
        isFalse,
      );
      expect(
        reportShowsFeature(report('Tactile paving'), 'Wheelchair ramp'),
        isFalse,
      );
    });

    test('problem reports and unknown categories never count', () {
      expect(
        reportShowsFeature(report('Broken ramp'), 'Wheelchair ramp'),
        isFalse,
      );
      expect(
        reportShowsFeature(report('Broken elevator'), 'Elevator'),
        isFalse,
      );
      expect(
        reportShowsFeature(report('Blocked entrance'), 'Accessible entrance'),
        isFalse,
      );
      expect(reportShowsFeature(report('Others'), 'Wheelchair ramp'), isFalse);
    });
  });

  test('parseReportDescription splits app descriptions', () {
    final parts = parseReportDescription('[Ramp] Main door: no steps');
    expect(parts.category, 'Ramp');
    expect(parts.title, 'Main door');
    expect(parts.detail, 'no steps');

    final plain = parseReportDescription('Just text');
    expect(plain.category, isNull);
    expect(plain.title, 'Just text');
    expect(plain.detail, '');
  });
}
