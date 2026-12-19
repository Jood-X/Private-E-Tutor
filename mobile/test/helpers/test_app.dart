import 'package:etutor_app/app/app.dart';
import 'package:etutor_app/app/dependencies.dart';
import 'package:etutor_app/app/routes.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/core/auth/auth_tokens.dart';
import 'package:etutor_app/core/auth/token_store.dart';
import 'package:etutor_app/features/account/models/account_repository.dart';
import 'package:etutor_app/features/app_mode/controllers/app_mode_cubit.dart';
import 'package:etutor_app/features/app_mode/models/app_mode.dart';
import 'package:etutor_app/features/auth/controllers/session_cubit.dart';
import 'package:etutor_app/features/auth/controllers/sign_in_cubit.dart';
import 'package:etutor_app/features/auth/controllers/student_signup_cubit.dart';
import 'package:etutor_app/features/auth/controllers/study_details_cubit.dart';
import 'package:etutor_app/features/auth/controllers/teacher_signup_cubit.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:etutor_app/features/onboarding/controllers/curriculum_selection_cubit.dart';
import 'package:etutor_app/features/onboarding/models/catalog_models.dart';
import 'package:etutor_app/features/onboarding/models/catalog_repository.dart';
import 'package:etutor_app/features/scheduling/data/seen_decisions_store.dart';
import 'package:etutor_app/features/settings/controllers/language_cubit.dart';
import 'package:etutor_app/features/settings/data/language_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_account_repository.dart';
import 'fake_assignment_repositories.dart';
import 'fake_auth_repository.dart';
import 'fake_catalog_repository.dart';
import 'fake_content_repositories.dart';
import 'fake_performance_repositories.dart';
import 'fake_quiz_repositories.dart';
import 'fake_scheduling_repositories.dart';

/// The real app (router, redirects, theme, localization) wired to in-memory fakes.
class TestApp {
  TestApp._(
    this.auth,
    this.catalog,
    this.teaching,
    this.learning,
    this.quizzes,
    this.teacherQuizzes,
    this.assignments,
    this.teacherAssignments,
    this.files,
    this.tokens,
    this.session,
    this.account,
    this.router,
  );

  final FakeAuthRepository auth;
  final FakeCatalogRepository catalog;
  final FakeTeachingRepository teaching;
  final FakeLearningRepository learning;
  final FakeQuizRepository quizzes;
  final FakeTeacherQuizRepository teacherQuizzes;
  final FakeAssignmentRepository assignments;
  final FakeTeacherAssignmentRepository teacherAssignments;
  final FakeFileGateway files;
  final InMemoryTokenStore tokens;
  final SessionCubit session;
  final FakeAccountRepository account;
  final GoRouter router;

  static Future<TestApp> pump(
    WidgetTester tester, {
    String? savedLanguage,
    FakeAuthRepository? auth,
    FakeCatalogRepository? catalog,
    FakeTeachingRepository? teaching,
    FakeLearningRepository? learning,
    FakeQuizRepository? quizzes,
    FakeTeacherQuizRepository? teacherQuizzes,
    FakeAssignmentRepository? assignments,
    FakeTeacherAssignmentRepository? teacherAssignments,
    FakePerformanceRepository? performance,
    FakeTeacherPerformanceRepository? teacherPerformance,
    FakeStudentSchedulingRepository? scheduling,
    FakeTeacherSchedulingRepository? teacherScheduling,
    FakeFileGateway? files,
    FakeAccountRepository? account,
    SeenDecisionsStore? seenDecisions,
    bool restoreSession = true,
    AppMode appMode = AppMode.multiTeacher,
    AuthTokens? savedTokens,
  }) async {
    SharedPreferences.setMockInitialValues({if (savedLanguage != null) 'settings.language': savedLanguage});
    final preferences = LanguagePreferences(await SharedPreferences.getInstance());
    final authRepository = auth ?? FakeAuthRepository();
    final catalogRepository = catalog ?? FakeCatalogRepository();
    final teachingRepository = teaching ?? FakeTeachingRepository();
    final learningRepository = learning ?? FakeLearningRepository();
    final quizRepository = quizzes ?? FakeQuizRepository();
    final teacherQuizRepository = teacherQuizzes ?? FakeTeacherQuizRepository();
    final assignmentRepository = assignments ?? FakeAssignmentRepository();
    final teacherAssignmentRepository = teacherAssignments ?? FakeTeacherAssignmentRepository();
    final performanceRepository = performance ?? FakePerformanceRepository();
    final teacherPerformanceRepository = teacherPerformance ?? FakeTeacherPerformanceRepository();
    final fileGateway = files ?? FakeFileGateway();
    final tokens = InMemoryTokenStore();
    if (savedTokens != null) await tokens.save(savedTokens);
    final session = SessionCubit(repository: authRepository, tokenStore: tokens);
    final appModeCubit = AppModeCubit(repository: FakeAppModeRepository(appMode));
    await appModeCubit.refresh();
    final accountRepository = account ?? FakeAccountRepository();

    final locator =
        GetIt.asNewInstance()
          ..registerSingleton(session)
          ..registerSingleton(appModeCubit)
          ..registerSingleton<AuthRepository>(authRepository)
          ..registerSingleton<AccountRepository>(accountRepository)
          ..registerSingleton<SeenDecisionsStore>(seenDecisions ?? MemorySeenDecisionsStore())
          ..registerSingleton<CatalogRepository>(catalogRepository)
          ..registerFactory(() => CurriculumSelectionCubit(catalogRepository))
          ..registerFactory(() => SignInCubit(repository: authRepository, session: session))
          ..registerFactory(() => StudentSignupCubit(repository: authRepository, session: session))
          ..registerFactory(
            () => TeacherSignupCubit(repository: authRepository, catalog: catalogRepository, session: session),
          )
          ..registerFactoryParam<StudyDetailsCubit, Curriculum, void>(
            (curriculum, _) => StudyDetailsCubit(
              repository: catalogRepository,
              curriculum: curriculum,
              fixedSubjectId: appMode.singleTeacher?.subjectId,
            ),
          );
    registerAccountControllers(locator);
    registerContentControllers(
      locator,
      teaching: teachingRepository,
      learning: learningRepository,
      quizzes: quizRepository,
      teacherQuizzes: teacherQuizRepository,
      assignments: assignmentRepository,
      teacherAssignments: teacherAssignmentRepository,
      performance: performanceRepository,
      teacherPerformance: teacherPerformanceRepository,
      scheduling: scheduling ?? FakeStudentSchedulingRepository(),
      teacherScheduling: teacherScheduling ?? FakeTeacherSchedulingRepository(),
      files: fileGateway,
    );

    final router = buildRouter(locator);
    await tester.pumpWidget(
      EtutorApp(
        languageCubit: LanguageCubit(preferences),
        sessionCubit: session,
        appModeCubit: appModeCubit,
        router: router,
      ),
    );
    if (restoreSession) {
      await session.restore();
      await tester.pumpAndSettle();
    } else {
      // The splash spinner animates until the session is restored, so the app never "settles".
      await tester.pump();
    }
    return TestApp._(
      authRepository,
      catalogRepository,
      teachingRepository,
      learningRepository,
      quizRepository,
      teacherQuizRepository,
      assignmentRepository,
      teacherAssignmentRepository,
      fileGateway,
      tokens,
      session,
      accountRepository,
      router,
    );
  }
}

/// Answers `app-config` with a fixed mode (multi-teacher unless a test says otherwise).
class FakeAppModeRepository implements AppModeRepository {
  FakeAppModeRepository(this.mode);

  final AppMode mode;

  @override
  Future<ApiResult<AppMode>> load() async => ApiSuccess(mode);
}
