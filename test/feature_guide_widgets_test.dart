import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:navable/community_reports_api.dart';
import 'package:navable/guides_api.dart';
import 'package:navable/locations_api.dart';
import 'package:navable/widgets/feature_guide_widgets.dart';

FeatureGuide guide({
  String id = 'g1',
  String feature = 'Elevator',
  String where = 'Beside the supermarket',
  double? latitude = 10.29,
  double? longitude = 123.88,
}) => FeatureGuide(
  id: id,
  featureId: 'f1',
  featureName: feature,
  whereText: where,
  floor: 'Ground floor',
  landmark: 'Across the pharmacy',
  latitude: latitude,
  longitude: longitude,
  featurePhotoUrl: 'https://example.com/feature.jpg',
  nearbyPhotoUrl: 'https://example.com/nearby.jpg',
);

CommunityReport verifiedPhoto({
  String id = 'r1',
  String category = 'Elevator access',
  String comment = 'Lift lobby: beside the escalator',
}) => CommunityReport(
  id: id,
  date: DateTime(2026, 12, 6),
  category: category,
  comment: comment,
  contributor: 'June A.',
  photos: const [
    PlacePhoto(url: 'https://example.com/report.jpg', contributor: 'June A.'),
  ],
);

Finder icon(String feature) =>
    find.byKey(ValueKey('guide-icon-${featureKey(feature)}'));

class Harness {
  final spots = <GuideSpot?>[];
  final added = <String>[];
  final wentTo = <FeatureGuide>[];
  final opened = <bool>[];
  final missing = <List<String>>[];
  var directions = 0;

  Widget panel({
    String locationId = 'place-a',
    List<String> features = const ['Elevator', 'Parking'],
    bool isGuest = false,
    required Future<List<FeatureGuide>> Function(String) load,
    Future<List<CommunityReport>> Function(String)? reports,
    Future<List<GuideFeature>> Function()? allFeatures,
  }) => PlaceGuidePanel(
    locationId: locationId,
    features: features,
    isGuest: isGuest,
    placeCard: const Text('PLACE CARD'),
    loadGuides: load,
    loadCommunityReports: reports,
    onSpotChanged: spots.add,
    onAddGuide: added.add,
    onGoToSpot: wentTo.add,
    onDirections: () => directions++,
    onOpenChanged: opened.add,
    loadAllFeatures: allFeatures,
    onAddMissing: missing.add,
  );
}

Future<List<GuideFeature>> Function() features(List<String> names) =>
    () async => [
      for (final (index, name) in names.indexed)
        GuideFeature(id: 'f$index', name: name),
    ];

final addMissingIcon = find.byKey(const ValueKey('guide-icon-add-missing'));

Widget app(
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool disableAnimations = true,
}) => MediaQuery(
  data: MediaQueryData(
    size: size,
    textScaler: TextScaler.linear(textScale),
    disableAnimations: disableAnimations,
  ),
  child: MaterialApp(
    home: Scaffold(
      body: Align(alignment: Alignment.bottomLeft, child: child),
    ),
  ),
);

Future<List<FeatureGuide>> Function(String) returns(List<FeatureGuide> list) =>
    (_) async => list;

void main() {
  testWidgets('shows only the place card while guides load', (tester) async {
    final pending = Completer<List<FeatureGuide>>();
    await tester.pumpWidget(app(Harness().panel(load: (_) => pending.future)));
    await tester.pump();
    expect(find.text('PLACE CARD'), findsOneWidget);
    expect(icon('Elevator'), findsNothing);
    pending.complete(const []);
    await tester.pumpAndSettle();
  });

  testWidgets('hides the row when loading fails', (tester) async {
    await tester.pumpWidget(
      app(
        Harness().panel(
          load: (_) async => throw const GuidesApiException('offline'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('PLACE CARD'), findsOneWidget);
    expect(icon('Elevator'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('labels icons with and without guides', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Elevator, where to find it'), findsOneWidget);
    expect(find.bySemanticsLabel('Parking, no guide yet'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('finds guides when capitals differ', (tester) async {
    await tester.pumpWidget(
      app(
        Harness().panel(features: const ['ELEVATOR'], load: returns([guide()])),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('ELEVATOR'));
    await tester.pumpAndSettle();
    expect(find.text('Beside the supermarket'), findsOneWidget);
  });

  testWidgets('icons are at least 48 px', (tester) async {
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    final size = tester.getSize(icon('Elevator'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('icons stay still with animations off', (tester) async {
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('icons float gently with animations on', (tester) async {
    await tester.pumpWidget(
      app(Harness().panel(load: returns([guide()])), disableAnimations: false),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a guide with a pin moves the map', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(harness.spots.last?.point, const LatLng(10.29, 123.88));
    expect(find.text('Go to this spot'), findsOneWidget);
    expect(find.text('PLACE CARD'), findsNothing);
    expect(find.text('Floor: Ground floor'), findsOneWidget);
    expect(find.text('Near: Across the pharmacy'), findsOneWidget);
    expect(find.text('Verified by NavAble'), findsOneWidget);
    expect(
      find.text('Google Maps may not show an accessible route.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Go to this spot'));
    expect(harness.wentTo.single.id, 'g1');
  });

  testWidgets('closing a guide restores the card', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close guide'));
    await tester.pumpAndSettle();
    expect(harness.spots.last, isNull);
    expect(find.text('PLACE CARD'), findsOneWidget);
  });

  testWidgets('tells the screen while a guide is open', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(harness.opened.last, isTrue);
    await tester.tap(find.byTooltip('Close guide'));
    await tester.pumpAndSettle();
    expect(harness.opened.last, isFalse);
  });

  testWidgets('a new panel clears a spot left on the map', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns(const []))));
    await tester.pumpAndSettle();
    expect(harness.spots, [null]);
    expect(harness.opened, [false]);
  });

  testWidgets('a guide without a pin offers Directions', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(
      app(
        harness.panel(load: returns([guide(latitude: null, longitude: null)])),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(harness.spots.last, isNull);
    expect(find.text('Go to this spot'), findsNothing);
    await tester.tap(find.text('Directions'));
    expect(harness.directions, 1);
  });

  testWidgets('several spots can be stepped through', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(
      app(
        harness.panel(
          load: returns([
            guide(id: 'a'),
            guide(
              id: 'b',
              where: 'Near the food court',
              latitude: 10.2901,
              longitude: 123.8801,
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(find.text('Spot 1 of 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Next spot'));
    await tester.pumpAndSettle();
    expect(find.text('Spot 2 of 2'), findsOneWidget);
    expect(find.text('Near the food court'), findsOneWidget);
    expect(harness.spots.last?.point, const LatLng(10.2901, 123.8801));
  });

  testWidgets('guests are asked to sign in', (tester) async {
    await tester.pumpWidget(
      app(Harness().panel(isGuest: true, load: returns(const []))),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('Parking'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to help confirm it'), findsOneWidget);
    expect(find.text('Help confirm it'), findsNothing);
  });

  testWidgets('signed-in users can add a guide', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns(const []))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Parking'));
    await tester.pumpAndSettle();
    expect(
      find.text('Listed by NavAble. No visitor has confirmed it yet.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Help confirm it'));
    expect(harness.added, ['Parking']);
  });

  testWidgets('signed-in users can add another spot', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add another spot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add another spot'));
    expect(harness.added, ['Elevator']);
  });

  testWidgets('a late answer for the previous place is ignored', (
    tester,
  ) async {
    final placeA = Completer<List<FeatureGuide>>();
    final harness = Harness();
    Future<List<FeatureGuide>> load(String id) =>
        id == 'place-a' ? placeA.future : Future.value(const []);
    await tester.pumpWidget(
      app(harness.panel(features: const ['Elevator'], load: load)),
    );
    await tester.pump();
    await tester.pumpWidget(
      app(
        harness.panel(
          locationId: 'place-b',
          features: const ['Elevator'],
          load: load,
        ),
      ),
    );
    await tester.pumpAndSettle();
    placeA.complete([guide()]);
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(find.text('Beside the supermarket'), findsNothing);
    expect(
      find.text('Listed by NavAble. No visitor has confirmed it yet.'),
      findsOneWidget,
    );
  });

  testWidgets('changing place closes an open guide', (tester) async {
    final harness = Harness();
    await tester.pumpWidget(app(harness.panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(harness.spots.last, isNotNull);
    await tester.pumpWidget(
      app(harness.panel(locationId: 'place-b', load: returns(const []))),
    );
    await tester.pumpAndSettle();
    expect(harness.spots.last, isNull);
    expect(find.text('PLACE CARD'), findsOneWidget);
  });

  testWidgets('a broken photo shows a placeholder', (tester) async {
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Photo unavailable'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the guide fits a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Harness().panel(
          load: returns([guide(where: 'Beside the supermarket ' * 8)]),
        ),
        size: const Size(320, 568),
        textScale: 1.3,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final width in const [320.0, 390.0]) {
    testWidgets('all eight icons show in full at $width px wide', (
      tester,
    ) async {
      const features = [
        'Accessible entrance',
        'Accessible parking',
        'Accessible restroom',
        'Braille signage',
        'Elevator',
        'Tactile paving',
        'Wheelchair ramp',
        'Wheelchair seating',
      ];
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          Harness().panel(features: features, load: returns(const [])),
          size: Size(width, 844),
        ),
      );
      await tester.pumpAndSettle();
      for (final feature in features) {
        final rect = tester.getRect(icon(feature));
        expect(rect.left, greaterThanOrEqualTo(0), reason: feature);
        expect(rect.right, lessThanOrEqualTo(width), reason: feature);
      }
    });
  }

  testWidgets('screen readers can activate a feature icon', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(icon('Elevator')),
      isSemantics(label: 'Elevator, where to find it', hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('screen readers can open a guide photo', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(Harness().panel(load: returns([guide()]))));
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Photo of what is nearby. Opens larger.'),
      ),
      isSemantics(hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('several spots fit a narrow phone at the largest text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Harness().panel(
          load: returns([guide(id: 'a'), guide(id: 'b')]),
        ),
        size: const Size(320, 568),
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('verified photos from visitors', () {
    Future<List<CommunityReport>> Function(String) photos(
      List<CommunityReport> list,
    ) =>
        (_) async => list;

    testWidgets('a feature without a guide shows matching photos', (
      tester,
    ) async {
      final harness = Harness();
      await tester.pumpWidget(
        app(
          harness.panel(
            load: returns(const []),
            reports: photos([
              verifiedPhoto(),
              verifiedPhoto(
                id: 'r2',
                category: 'Wheelchair parking',
                comment: 'Basement parking',
              ),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(icon('Elevator'));
      await tester.pumpAndSettle();
      expect(find.text('Lift lobby: beside the escalator'), findsOneWidget);
      expect(find.text('Basement parking'), findsNothing);
      expect(find.textContaining('June A.'), findsOneWidget);
      expect(
        find.text('Listed by NavAble. No visitor has confirmed it yet.'),
        findsNothing,
      );
      await tester.tap(find.text('Add where to find it'));
      expect(harness.added, ['Elevator']);
    });

    testWidgets('icons with photos read as having help', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            reports: photos([verifiedPhoto()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Elevator, verified photos'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Parking, no guide yet'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a guide links to the photos under it', (tester) async {
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns([guide()]),
            reports: photos([verifiedPhoto()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(icon('Elevator'));
      await tester.pumpAndSettle();
      expect(find.text('Beside the supermarket'), findsOneWidget);
      expect(find.text('Lift lobby: beside the escalator'), findsNothing);
      await tester.tap(find.text('1 verified photo from visitors'));
      await tester.pumpAndSettle();
      expect(find.text('Lift lobby: beside the escalator'), findsOneWidget);
    });

    testWidgets('photos that fail to load leave guides as they were', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            reports: (_) async =>
                throw const CommunityReportsApiException('offline'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(icon('Elevator'));
      await tester.pumpAndSettle();
      expect(
        find.text('Listed by NavAble. No visitor has confirmed it yet.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the place list shows photos for a feature', (tester) async {
      await tester.pumpWidget(
        app(
          PlaceGuideList(
            locationId: 'place-a',
            features: const ['Elevator', 'Parking'],
            isGuest: false,
            loadGuides: returns(const []),
            loadCommunityReports: photos([verifiedPhoto()]),
            onAddGuide: (_) {},
            onGoToSpot: (_) {},
            onDirections: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Verified photos from visitors'), findsOneWidget);
      await tester.tap(find.text('Elevator'));
      await tester.pumpAndSettle();
      expect(find.text('Lift lobby: beside the escalator'), findsOneWidget);
    });

    testWidgets('photos fit a narrow phone with large text', (tester) async {
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            reports: photos([verifiedPhoto(), verifiedPhoto(id: 'r2')]),
          ),
          size: const Size(320, 568),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(icon('Elevator'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('adding a missing feature', () {
    testWidgets('offers a + icon for features the place does not list', (
      tester,
    ) async {
      final harness = Harness();
      await tester.pumpWidget(
        app(
          harness.panel(
            load: returns(const []),
            allFeatures: features(['Elevator', 'Parking', 'Wheelchair ramp']),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(addMissingIcon);
      expect(harness.missing, [
        ['Wheelchair ramp'],
      ]);
    });

    testWidgets('screen readers hear what the + icon does', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            allFeatures: features(['Elevator', 'Parking', 'Wheelchair ramp']),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Add a feature this place has'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('no + icon once every feature is listed', (tester) async {
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            allFeatures: features(['elevator', 'Parking']),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(icon('Elevator'), findsOneWidget);
      expect(addMissingIcon, findsNothing);
    });

    testWidgets('an approved guide adds its feature to the row', (
      tester,
    ) async {
      final harness = Harness();
      await tester.pumpWidget(
        app(
          harness.panel(
            features: const ['Parking'],
            load: returns([guide(feature: 'Elevator')]),
            allFeatures: features(['Elevator', 'Parking']),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(icon('Elevator'), findsOneWidget);
      expect(addMissingIcon, findsNothing);
      await tester.tap(icon('Elevator'));
      await tester.pumpAndSettle();
      expect(find.text('Beside the supermarket'), findsOneWidget);
    });

    testWidgets('a place with nothing listed still offers the + icon', (
      tester,
    ) async {
      final harness = Harness();
      await tester.pumpWidget(
        app(
          harness.panel(
            features: const [],
            load: returns(const []),
            allFeatures: features(['Elevator', 'Parking']),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PLACE CARD'), findsOneWidget);
      await tester.tap(addMissingIcon);
      expect(harness.missing, [
        ['Elevator', 'Parking'],
      ]);
    });

    testWidgets('no + icon when the feature list cannot load', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Harness().panel(
            load: returns(const []),
            allFeatures: () async =>
                throw const GuidesApiException('offline'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(icon('Elevator'), findsOneWidget);
      expect(addMissingIcon, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the + icon fits beside eight icons at 320 px wide', (
      tester,
    ) async {
      const all = [
        'Accessible entrance',
        'Accessible parking',
        'Accessible restroom',
        'Braille signage',
        'Elevator',
        'Tactile paving',
        'Wheelchair ramp',
        'Wheelchair seating',
      ];
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          Harness().panel(
            features: all,
            load: returns(const []),
            allFeatures: features([...all, 'Ramp to stage']),
          ),
          size: const Size(320, 844),
        ),
      );
      await tester.pumpAndSettle();
      final rect = tester.getRect(addMissingIcon);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rect.width, greaterThanOrEqualTo(48));
    });
  });

  group('a place NavAble does not list yet', () {
    testWidgets('shows the + icon above its card', (tester) async {
      var added = 0;
      await tester.pumpWidget(
        app(
          PlaceAddFeaturePanel(
            placeCard: const Text('PLACE CARD'),
            onAdd: () => added++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PLACE CARD'), findsOneWidget);
      expect(
        tester.getRect(addMissingIcon).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('PLACE CARD')).top),
      );
      await tester.tap(addMissingIcon);
      expect(added, 1);
    });
  });

  group('place feature tags', () {
    Widget tagsInPanel({
      required List<FeatureGuide> guides,
      List<CommunityReport> reports = const [],
    }) => app(
      PlaceGuidePanel(
        locationId: 'place-a',
        features: const ['Accessible entrance', 'Elevator', 'Parking'],
        isGuest: false,
        placeCard: const PlaceFeatureTags(
          features: ['Accessible entrance', 'Elevator', 'Parking'],
        ),
        loadGuides: returns(guides),
        loadCommunityReports: (_) async => reports,
        onSpotChanged: (_) {},
        onAddGuide: (_) {},
        onGoToSpot: (_) {},
        onDirections: () {},
      ),
    );

    testWidgets('marks features visitors confirmed', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        tagsInPanel(
          guides: [guide()],
          reports: [
            verifiedPhoto(category: 'Step-free entrance', comment: 'Door'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Elevator, confirmed by visitors'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Accessible entrance, confirmed by visitors'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Parking, listed by NavAble, not confirmed yet'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
      semantics.dispose();
    });

    testWidgets('explains the two looks', (tester) async {
      await tester.pumpWidget(tagsInPanel(guides: [guide()]));
      await tester.pumpAndSettle();
      expect(find.text('Confirmed by visitors'), findsOneWidget);
      expect(find.text('Listed by NavAble'), findsOneWidget);
    });

    testWidgets('outside a guide panel tags show plainly', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        app(const PlaceFeatureTags(features: ['Elevator'])),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Elevator'), findsOneWidget);
      expect(find.text('Listed by NavAble'), findsNothing);
      semantics.dispose();
    });

    testWidgets('tags fit a narrow phone with large text', (tester) async {
      await tester.pumpWidget(
        app(
          const SizedBox(
            width: 280,
            child: PlaceFeatureTags(
              features: [
                'Accessible entrance',
                'Accessible parking',
                'Accessible restroom',
                'Elevator',
              ],
            ),
          ),
          size: const Size(320, 568),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('PlaceGuideList', () {
    Widget list(
      Harness harness, {
      required Future<List<FeatureGuide>> Function(String) load,
      bool isGuest = false,
    }) => app(
      PlaceGuideList(
        locationId: 'place-a',
        features: const ['Elevator', 'Parking'],
        isGuest: isGuest,
        loadGuides: load,
        onAddGuide: harness.added.add,
        onGoToSpot: harness.wentTo.add,
        onDirections: () => harness.directions++,
      ),
    );

    testWidgets('lists each feature once guides load', (tester) async {
      await tester.pumpWidget(list(Harness(), load: returns([guide()])));
      await tester.pumpAndSettle();
      expect(find.text('Where to find it'), findsOneWidget);
      expect(find.text('Elevator'), findsOneWidget);
      expect(find.text('See the guide'), findsOneWidget);
      expect(find.text('No guide yet'), findsOneWidget);
    });

    testWidgets('stays hidden when guides cannot load', (tester) async {
      await tester.pumpWidget(
        list(
          Harness(),
          load: (_) async => throw const GuidesApiException('offline'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Where to find it'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens a feature guide', (tester) async {
      final harness = Harness();
      await tester.pumpWidget(list(harness, load: returns([guide()])));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elevator'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to this spot'));
      expect(harness.wentTo.single.id, 'g1');
    });

    testWidgets('offers to add a missing guide', (tester) async {
      final harness = Harness();
      await tester.pumpWidget(list(harness, load: returns(const [])));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Parking'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Help confirm it'));
      await tester.pumpAndSettle();
      expect(harness.added, ['Parking']);
      expect(find.text('Help confirm it'), findsNothing);
    });
  });

  // Mirrors the Home tab on a phone: the map buttons sit above the card in
  // the same Column and step aside while a guide is open. The card keeps its
  // key so the panel (and its open guide) survives the buttons leaving.
  testWidgets('a guide stays open when the buttons above it hide', (
    tester,
  ) async {
    final harness = Harness();
    var guideOpen = false;
    late StateSetter setOuter;
    final load = returns([guide()]);
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!guideOpen) ...[
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('BUTTONS'),
                  ),
                  const SizedBox(height: 12),
                ],
                Align(
                  key: const ValueKey('place-card'),
                  alignment: Alignment.centerLeft,
                  child: PlaceGuidePanel(
                    locationId: 'place-a',
                    features: const ['Elevator', 'Parking'],
                    isGuest: false,
                    placeCard: const Text('PLACE CARD'),
                    loadGuides: load,
                    onSpotChanged: harness.spots.add,
                    onAddGuide: harness.added.add,
                    onGoToSpot: harness.wentTo.add,
                    onDirections: () {},
                    onOpenChanged: (open) {
                      harness.opened.add(open);
                      setOuter(() => guideOpen = open);
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('BUTTONS'), findsOneWidget);

    await tester.tap(icon('Elevator'));
    await tester.pumpAndSettle();

    expect(find.text('BUTTONS'), findsNothing);
    expect(find.text('Beside the supermarket'), findsOneWidget);
    expect(harness.opened.last, isTrue);
  });

  test('every feature has its own icon', () {
    expect(iconForFeature('Wheelchair ramp'), Icons.accessible_forward_rounded);
    expect(iconForFeature('Elevator'), Icons.elevator_outlined);
    expect(iconForFeature('Accessible entrance'), Icons.meeting_room_outlined);
    expect(iconForFeature('Accessible restroom'), Icons.wc_rounded);
    expect(iconForFeature('Tactile paving'), Icons.blind_rounded);
    expect(iconForFeature('Accessible parking'), Icons.local_parking_rounded);
    expect(iconForFeature('Wheelchair seating'), Icons.event_seat_outlined);
    expect(iconForFeature('Something new'), Icons.accessible_rounded);
  });
}
