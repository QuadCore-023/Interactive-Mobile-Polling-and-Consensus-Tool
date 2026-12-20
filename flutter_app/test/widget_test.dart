import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:impact/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('FormModel JSON round-trip preserves questions and responses', () {
    final original = FormModel(
      id: 'f1',
      title: 'Team Consensus Poll',
      description: 'Vote on next sprint priorities',
      createdAt: DateTime(2026, 12, 21, 1, 0),
      headerColor: const Color(0xFF673AB7),
      questions: [
        FormQuestion(
          id: 'q1',
          title: 'Pick a feature',
          type: QuestionType.multipleChoice,
          options: ['Offline Sync', 'CSV Export'],
        ),
      ],
      responses: [
        FormResponse(
          id: 'r1',
          submittedAt: DateTime(2026, 12, 21, 1, 5),
          respondentName: 'Alex',
          answers: {'q1': 'Offline Sync'},
        ),
      ],
    );

    final restored = FormModel.fromJson(original.toJson());
    expect(restored.id, original.id);
    expect(restored.title, original.title);
    expect(restored.questions.length, 1);
    expect(restored.questions.first.options, ['Offline Sync', 'CSV Export']);
    expect(restored.responses.length, 1);
    expect(restored.responses.first.respondentName, 'Alex');
    expect(restored.responses.first.answers['q1'], 'Offline Sync');
  });

  testWidgets('IMPACT app renders header, subtitle, and starter forms', (WidgetTester tester) async {
    await tester.pumpWidget(const ImpactApp());
    await tester.pumpAndSettle();

    expect(find.text('IMPACT'), findsOneWidget);
    expect(find.text('Interactive Mobile Polling & Consensus Tool'), findsOneWidget);
    expect(find.text('Create Form'), findsOneWidget);
  });
}
