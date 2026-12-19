import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/learning/models/learning_models.dart';
import 'package:etutor_app/features/performance/models/performance_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/fake_auth_repository.dart';
import '../test/helpers/fake_content_repositories.dart';
import '../test/helpers/fake_performance_repositories.dart';
import '../test/helpers/test_app.dart';

/// Phase 7b.3: frame times while scrolling the app's longest lists, on a device in profile mode.
///
///     flutter drive --profile --driver=test_driver/perf_driver.dart --target=integration_test/scrolling_benchmark_test.dart
///
/// The real screens run against in-memory data (no API), so only the app's own drawing is measured.
/// The driver writes `build/<name>.timeline_summary.json` for each list.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> flingThrough(WidgetTester tester) async {
    final list = find.byType(Scrollable).first;
    for (var round = 0; round < 6; round++) {
      await tester.fling(list, const Offset(0, -900), 2500);
      await tester.pumpAndSettle();
    }

    for (var round = 0; round < 6; round++) {
      await tester.fling(list, const Offset(0, 900), 2500);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('My learning with 80 courses', (tester) async {
    final learning =
        FakeLearningRepository()
          ..enrollmentsResult = ApiSuccess([
            for (var index = 0; index < 80; index++)
              MyEnrollment(
                id: 'e-$index',
                courseId: 'c-$index',
                courseTitle: 'Course ${index + 1}: Mechanics and energy',
                subjectName: index.isEven ? 'Physics' : 'Chemistry',
                teacherName: 'Teacher ${index % 9 + 1}',
                status: EnrollmentStatus.approved,
                completedLessons: index % 12,
                totalLessons: 12,
              ),
          ]);
    final auth =
        FakeAuthRepository()..refreshResult = const ApiSuccess(AuthSession(tokens: tokensB, user: studentUser));
    await TestApp.pump(tester, auth: auth, learning: learning, savedTokens: tokensA);
    expect(find.text('Course 1: Mechanics and energy'), findsOneWidget);

    await binding.traceAction(() => flingThrough(tester), reportKey: 'my_learning');
  });

  testWidgets('Class performance with 240 students', (tester) async {
    final performance =
        FakeTeacherPerformanceRepository()
          ..classResult = ApiSuccess(
            ClassPerformance(
              studentCount: 240,
              studentsWithResults: 240,
              questionCount: 7200,
              percent: 61,
              level: PerformanceLevel.developing,
              groups: sampleClass.groups,
              students: [
                for (var index = 0; index < 240; index++)
                  StudentPerformanceSummary(
                    studentId: 'student-$index',
                    name: 'Student ${index + 1}',
                    questionCount: 30,
                    percent: (index * 7 % 100).toDouble(),
                    level: PerformanceLevel.values[index % PerformanceLevel.values.length],
                    weakest: energyGroup,
                  ),
              ],
            ),
          );
    final auth =
        FakeAuthRepository()..refreshResult = const ApiSuccess(AuthSession(tokens: tokensB, user: teacherUser));
    final app = await TestApp.pump(tester, auth: auth, teacherPerformance: performance, savedTokens: tokensA);
    app.router.go('/t/courses/${draftCourse.id}/performance');
    await tester.pumpAndSettle();
    expect(find.byType(Scrollable), findsWidgets);

    await binding.traceAction(() => flingThrough(tester), reportKey: 'class_performance');
  });
}
