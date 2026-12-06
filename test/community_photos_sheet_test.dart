import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navable/community_reports_api.dart';
import 'package:navable/locations_api.dart';
import 'package:navable/widgets/community_photos_sheet.dart';

CommunityReport report(
  String id, {
  String contributor = 'June A.',
  String comment = 'Side door: wide, no steps',
  int photos = 2,
}) => CommunityReport(
  id: id,
  date: DateTime(2026, 11, 20),
  category: 'Accessible entrance',
  comment: comment,
  contributor: contributor,
  photos: [
    for (var i = 0; i < photos; i++)
      PlacePhoto(url: 'https://example.com/$id-$i.jpg', contributor: contributor),
  ],
);

Widget host(Future<List<CommunityReport>> Function() load) => MaterialApp(
  home: Scaffold(
    body: CommunityPhotosSheet(placeName: 'SM Seaside', load: load),
  ),
);

void main() {
  testWidgets('lists each verified report', (tester) async {
    await tester.pumpWidget(
      host(
        () async => [
          report('r1'),
          report('r2', contributor: 'Ana R.', comment: 'Ramp is steep'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Community photos'), findsOneWidget);
    expect(
      find.text('2 verified reports · photos and notes from visitors'),
      findsOneWidget,
    );
    expect(find.text('June A.'), findsOneWidget);
    expect(find.text('Ana R.'), findsOneWidget);
    expect(find.text('Side door: wide, no steps'), findsOneWidget);
    expect(find.text('Ramp is steep'), findsOneWidget);
    expect(find.text('Nov 20 · Accessible entrance'), findsNWidgets(2));
    expect(find.text('✓ Verified by NavAble'), findsNWidgets(2));
  });

  testWidgets('says when there are none', (tester) async {
    await tester.pumpWidget(host(() async => const []));
    await tester.pumpAndSettle();
    expect(find.text('No verified community photos yet.'), findsOneWidget);
  });

  testWidgets('offers retry when loading fails', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      host(() async {
        calls++;
        if (calls == 1) {
          throw const CommunityReportsApiException(
            "Couldn't load community photos.",
          );
        }
        return [report('r1', photos: 1)];
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load community photos."), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('1 verified report · photos and notes from visitors'),
      findsOneWidget,
    );
  });

  testWidgets('opens a photo full screen', (tester) async {
    await tester.pumpWidget(host(() async => [report('r1')]));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('community-photo-r1-0')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close photos'), findsOneWidget);
  });
}
