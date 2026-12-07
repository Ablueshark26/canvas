import 'package:canvassing/group_editor_screen.dart';
import 'package:canvassing/group_view.dart';
import 'package:canvassing/models.dart';
import 'package:canvassing/survey_form.dart';
import 'package:canvassing/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

final houses = [
  for (var i = 0; i < 12; i++)
    House(
      id: 'h$i',
      point: LatLng(40.0 + i * 0.0002, -74.0 + (i % 2) * 0.0003),
      address: '${100 + i} Maple Ave',
    ),
];

final group = HouseGroup(
  id: 'g',
  name: 'Maple Ave north',
  houses: houses,
  instructions: 'Skip the gated buildings.',
  assigneeIds: const ['a', 'b'],
  assigneeNames: const {'a': 'Ann', 'b': 'Bo'},
);

HouseResult result(String house, Outcome o) => HouseResult(
  groupId: 'g',
  houseId: house,
  outcome: o,
  canvasserId: 'a',
  canvasserEmail: 'ann@example.com',
  name: o == Outcome.surveyed ? 'Jo' : null,
);

Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

Future<void> phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => WidgetController.hitTestWarningShouldBeFatal = true);

  testWidgets('progress bar segments are actually drawn', (tester) async {
    final stats = GroupStats.of(houses, {
      'h0': result('h0', Outcome.surveyed),
      'h1': result('h1', Outcome.notHome),
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 300, child: OutcomeProgressBar(stats: stats)),
        ),
      ),
    );
    final boxes = find.descendant(
      of: find.byType(OutcomeProgressBar),
      matching: find.byType(ColoredBox),
    );
    expect(boxes, findsWidgets);
    for (final e in boxes.evaluate()) {
      expect(tester.getSize(find.byWidget(e.widget)).height, 10);
    }
  });

  testWidgets('group view lists houses and filters them', (tester) async {
    await phone(tester);
    House? tapped;
    await tester.pumpWidget(
      app(
        GroupHousesView(
          group: group,
          results: {
            'h0': result('h0', Outcome.surveyed),
            'h1': result('h1', Outcome.notHome),
            'h2': result('h2', Outcome.declined),
          },
          onHouseTap: (h) => tapped = h,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('3 of 12 doors knocked'), findsOneWidget);
    expect(find.text('To knock 9'), findsOneWidget);
    expect(find.text('Revisit 1'), findsOneWidget);
    expect(find.text('Done 2'), findsOneWidget);

    await tester.tap(find.text('Revisit 1'), warnIfMissed: false);
    await tester.pump();
    // Only the not-home door is left.
    expect(find.textContaining('Maple Ave'), findsOneWidget);
    expect(find.text('Not home'), findsWidgets);
    expect(find.text('101 Maple Ave'), findsOneWidget);
    expect(find.text('100 Maple Ave'), findsNothing);

    await tester.tap(find.text('101 Maple Ave'));
    expect(tapped?.id, 'h1');
  });

  testWidgets('group editor renders in both modes', (tester) async {
    await phone(tester);
    await tester.pumpWidget(MaterialApp(home: GroupEditorScreen(group: group)));
    await tester.pump();
    expect(find.text('Edit group'), findsOneWidget);
    expect(find.text('12 houses in this group'), findsOneWidget);
    expect(find.text('Ann, Bo'), findsOneWidget);

    await tester.tap(find.text('Draw area'));
    await tester.pump();
    expect(find.text('Find houses'), findsOneWidget);
    expect(find.textContaining('Drop points around'), findsOneWidget);
  });

  testWidgets('new group editor starts in draw mode', (tester) async {
    await phone(tester);
    await tester.pumpWidget(const MaterialApp(home: GroupEditorScreen()));
    await tester.pump();
    expect(find.text('New group'), findsOneWidget);
    expect(find.text('No houses yet'), findsOneWidget);
    expect(find.text('Find houses'), findsOneWidget);
  });

  testWidgets('survey requires a vote answer; age optional', (tester) async {
    await phone(tester);
    SurveyAnswers? answers;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  answers = await showModalBottomSheet<SurveyAnswers>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => SurveyForm(house: houses.first),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Jo');
    await tester.tap(find.text('Save survey'));
    await tester.pump();
    expect(find.text('Please choose an answer'), findsOneWidget);

    await tester.tap(find.text('Undecided'));
    await tester.tap(find.text('Save survey'));
    await tester.pumpAndSettle();
    expect(answers?.name, 'Jo');
    expect(answers?.age, isNull);
    expect(answers?.plansToVote, 'Undecided');
  });

  testWidgets('survey pre-fills when editing', (tester) async {
    await phone(tester);
    await tester.pumpWidget(
      app(
        SurveyForm(
          house: houses.first,
          existing: const HouseResult(
            groupId: 'g',
            houseId: 'h0',
            outcome: Outcome.surveyed,
            canvasserId: 'a',
            canvasserEmail: 'a@x',
            name: 'Jo',
            age: 40,
            plansToVote: 'Yes',
          ),
        ),
      ),
    );
    expect(find.text('Edit survey'), findsOneWidget);
    expect(find.text('Jo'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
  });
}
