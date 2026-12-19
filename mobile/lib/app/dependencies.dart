import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api/api_client.dart';
import '../core/api/api_failure.dart';
import '../core/api/api_result.dart';
import '../core/api/dio_factory.dart';
import '../core/auth/auth_interceptor.dart';
import '../core/auth/token_store.dart';
import '../core/config/app_config.dart';
import '../features/account/controllers/account_cubits.dart';
import '../features/account/controllers/language_sync.dart';
import '../features/account/data/account_api_repository.dart';
import '../features/account/models/account_repository.dart';
import '../features/app_mode/controllers/app_mode_cubit.dart';
import '../features/app_mode/data/app_mode_repositories.dart';
import '../features/assignments/controllers/assignment_cubits.dart';
import '../features/assignments/data/assignment_api_repositories.dart';
import '../features/assignments/data/file_gateway.dart';
import '../features/assignments/models/assignment_models.dart';
import '../features/auth/controllers/session_cubit.dart';
import '../features/auth/controllers/sign_in_cubit.dart';
import '../features/auth/controllers/student_signup_cubit.dart';
import '../features/auth/controllers/study_details_cubit.dart';
import '../features/auth/controllers/teacher_signup_cubit.dart';
import '../features/auth/data/auth_api_repository.dart';
import '../features/auth/models/app_user.dart';
import '../features/auth/models/auth_repository.dart';
import '../features/content/models/content_models.dart';
import '../features/learning/controllers/discover_cubit.dart';
import '../features/learning/controllers/learning_cubits.dart';
import '../features/learning/data/learning_api_repository.dart';
import '../features/learning/models/learning_models.dart';
import '../features/onboarding/controllers/curriculum_selection_cubit.dart';
import '../features/onboarding/data/catalog_api_repository.dart';
import '../features/onboarding/models/catalog_models.dart';
import '../features/onboarding/models/catalog_repository.dart';
import '../features/performance/controllers/performance_cubits.dart';
import '../features/performance/data/performance_api_repositories.dart';
import '../features/performance/models/performance_models.dart';
import '../features/quizzes/controllers/attempt_cubit.dart';
import '../features/quizzes/controllers/teacher_quiz_cubits.dart';
import '../features/quizzes/data/quiz_api_repositories.dart';
import '../features/quizzes/models/quiz_models.dart';
import '../features/scheduling/controllers/scheduling_cubits.dart';
import '../features/scheduling/data/scheduling_api_repositories.dart';
import '../features/scheduling/data/seen_decisions_store.dart';
import '../features/scheduling/models/scheduling_models.dart';
import '../features/settings/controllers/language_cubit.dart';
import '../features/settings/data/language_preferences.dart';
import '../features/teaching/controllers/create_course_cubit.dart';
import '../features/teaching/controllers/enrollment_requests_cubit.dart';
import '../features/teaching/controllers/teacher_courses_cubit.dart';
import '../features/teaching/data/teaching_api_repository.dart';
import '../features/teaching/models/teaching_models.dart';

/// Composition root: the only place that knows concrete implementations.
///
/// Two HTTP clients exist on purpose: `authClient` (no auth interceptor) for sign-in, registration and
/// refresh, and the main `ApiClient` which attaches tokens and refreshes them on 401.
Future<GetIt> configureDependencies(AppConfig config, {GetIt? locator, TokenStore? tokenStore}) async {
  final getIt = locator ?? GetIt.instance;
  final preferences = await SharedPreferences.getInstance();
  String languageCode() => getIt<LanguageCubit>().state.code;

  final authDio = DioFactory.create(config, languageCode: languageCode);
  final authRepository = AuthApiRepository(ApiClient(authDio));
  final store = tokenStore ?? SecureTokenStore();

  final mainDio = DioFactory.create(config, languageCode: languageCode);
  mainDio.interceptors.insert(
    0,
    AuthInterceptor(
      tokenStore: store,
      retryClient: mainDio,
      refresh: (refreshToken) => _refresh(authRepository, refreshToken),
      onSessionExpired: () => getIt<SessionCubit>().sessionExpired(),
    ),
  );

  getIt
    ..registerSingleton(config)
    ..registerSingleton(LanguagePreferences(preferences))
    ..registerSingleton<SeenDecisionsStore>(PreferencesSeenDecisionsStore(preferences))
    ..registerSingleton(LanguageCubit(getIt<LanguagePreferences>()))
    ..registerSingleton<TokenStore>(store)
    ..registerSingleton<AuthRepository>(authRepository)
    ..registerSingleton(SessionCubit(repository: authRepository, tokenStore: store))
    ..registerSingleton(ApiClient(mainDio))
    // Public, so it uses the client without tokens.
    ..registerSingleton(
      AppModeCubit(repository: AppModeApiRepository(ApiClient(authDio)), cache: AppModeCache(preferences)),
    )
    ..registerLazySingleton<CatalogRepository>(() => CatalogApiRepository(getIt<ApiClient>()))
    ..registerLazySingleton<AccountRepository>(() => AccountApiRepository(getIt<ApiClient>()))
    // Screen controllers are created per screen and closed by their BlocProvider.
    ..registerFactory(() => CurriculumSelectionCubit(getIt<CatalogRepository>()))
    ..registerFactory(() => SignInCubit(repository: getIt(), session: getIt()))
    ..registerFactory(() => StudentSignupCubit(repository: getIt(), session: getIt()))
    ..registerFactory(() => TeacherSignupCubit(repository: getIt(), catalog: getIt(), session: getIt()))
    ..registerFactoryParam<StudyDetailsCubit, Curriculum, void>(
      (curriculum, _) => StudyDetailsCubit(
        repository: getIt(),
        curriculum: curriculum,
        fixedSubjectId: getIt<AppModeCubit>().state?.singleTeacher?.subjectId,
      ),
    );
  registerAccountControllers(getIt);
  LanguageSync(languages: getIt(), session: getIt(), account: getIt()).start();
  registerContentControllers(
    getIt,
    teaching: TeachingApiRepository(getIt<ApiClient>()),
    learning: LearningApiRepository(getIt<ApiClient>()),
    quizzes: QuizApiRepository(getIt<ApiClient>()),
    teacherQuizzes: TeacherQuizApiRepository(getIt<ApiClient>()),
    assignments: AssignmentApiRepository(getIt<ApiClient>()),
    teacherAssignments: TeacherAssignmentApiRepository(getIt<ApiClient>()),
    performance: PerformanceApiRepository(getIt<ApiClient>()),
    teacherPerformance: TeacherPerformanceApiRepository(getIt<ApiClient>()),
    scheduling: StudentSchedulingApiRepository(getIt<ApiClient>()),
    teacherScheduling: TeacherSchedulingApiRepository(getIt<ApiClient>()),
    files: const DeviceFileGateway(),
  );

  return getIt;
}

/// Account screens: password reset, email verification and profile edits. Shared with the test harness.
void registerAccountControllers(GetIt getIt) {
  getIt
    ..registerFactoryParam<ForgotPasswordCubit, String, void>(
      (email, _) => ForgotPasswordCubit(repository: getIt(), initialEmail: email),
    )
    ..registerFactory(() => VerifyEmailCubit(repository: getIt(), session: getIt()))
    ..registerFactory(() => ProfileSaveCubit(repository: getIt(), session: getIt()))
    ..registerFactory(() => AccountDataCubit(repository: getIt(), session: getIt()))
    ..registerFactory(() => CountryOptionsCubit(getIt()))
    ..registerFactoryParam<StudyCurriculumCubit, AppUser, void>(
      (user, _) => StudyCurriculumCubit(
        catalog: getIt(),
        countryCode: user.countryCode,
        curriculumId: user.student?.curriculumId ?? 0,
      ),
    );
}

/// Teacher and student screen controllers. Shared with the widget-test harness, which passes fakes.
void registerContentControllers(
  GetIt getIt, {
  required TeachingRepository teaching,
  required LearningRepository learning,
  required QuizRepository quizzes,
  required TeacherQuizRepository teacherQuizzes,
  required AssignmentRepository assignments,
  required TeacherAssignmentRepository teacherAssignments,
  required PerformanceRepository performance,
  required TeacherPerformanceRepository teacherPerformance,
  required StudentSchedulingRepository scheduling,
  required TeacherSchedulingRepository teacherScheduling,
  required FileGateway files,
}) {
  getIt
    ..registerSingleton<StudentSchedulingRepository>(scheduling)
    ..registerSingleton<TeacherSchedulingRepository>(teacherScheduling)
    ..registerFactory(() => StudentSessionsCubit(scheduling))
    ..registerFactory(() => MyBookingRequestsCubit(scheduling))
    ..registerFactoryParam<BookLessonsCubit, String, BookingRequest?>(
      (courseId, previous) =>
          BookLessonsCubit(learning: learning, scheduling: scheduling, courseId: courseId, previous: previous),
    )
    ..registerFactory(() => TeacherSessionsCubit(teacherScheduling))
    ..registerFactory(() => BookingInboxCubit(teacherScheduling))
    ..registerFactory(() => AvailabilityEditorCubit(teacherScheduling))
    ..registerFactoryParam<MyPerformanceCubit, String, void>(
      (courseId, _) => MyPerformanceCubit(repository: performance, courseId: courseId),
    )
    ..registerFactoryParam<ClassPerformanceCubit, String, void>(
      (courseId, _) => ClassPerformanceCubit(repository: teacherPerformance, courseId: courseId),
    )
    ..registerFactoryParam<StudentPerformanceCubit, String, String>(
      (courseId, studentId) =>
          StudentPerformanceCubit(repository: teacherPerformance, courseId: courseId, studentId: studentId),
    )
    ..registerSingleton<FileGateway>(files)
    ..registerFactoryParam<CourseAssignmentsCubit, String, void>(
      (courseId, _) => CourseAssignmentsCubit(repository: assignments, courseId: courseId),
    )
    ..registerFactoryParam<AssignmentWorkCubit, String, void>(
      (assignmentId, _) => AssignmentWorkCubit(repository: assignments, assignmentId: assignmentId),
    )
    ..registerFactoryParam<CourseAssignmentListCubit, String, void>(
      (courseId, _) => CourseAssignmentListCubit(repository: teacherAssignments, courseId: courseId),
    )
    ..registerFactoryParam<AssignmentEditorCubit, String, void>(
      (assignmentId, _) => AssignmentEditorCubit(repository: teacherAssignments, assignmentId: assignmentId),
    )
    ..registerFactoryParam<SubmissionReviewCubit, String, void>(
      (submissionId, _) => SubmissionReviewCubit(repository: teacherAssignments, submissionId: submissionId),
    )
    ..registerSingleton<TeachingRepository>(teaching)
    ..registerSingleton<LearningRepository>(learning)
    ..registerSingleton<QuizRepository>(quizzes)
    ..registerSingleton<TeacherQuizRepository>(teacherQuizzes)
    ..registerFactoryParam<CourseQuizzesCubit, String, void>(
      (courseId, _) => CourseQuizzesCubit(repository: quizzes, courseId: courseId),
    )
    ..registerFactoryParam<AttemptCubit, String, void>((quizId, _) => AttemptCubit(repository: quizzes, quizId: quizId))
    ..registerFactoryParam<CourseQuizListCubit, String, void>(
      (courseId, _) => CourseQuizListCubit(repository: teacherQuizzes, courseId: courseId),
    )
    ..registerFactoryParam<QuizEditorCubit, String, void>(
      (quizId, _) => QuizEditorCubit(repository: teacherQuizzes, quizId: quizId),
    )
    ..registerFactoryParam<BankPickerCubit, String, void>(
      (courseId, _) => BankPickerCubit(repository: teacherQuizzes, courseId: courseId),
    )
    ..registerFactoryParam<TopicsCubit, String, void>(
      (courseId, _) => TopicsCubit(repository: teacherQuizzes, courseId: courseId),
    )
    ..registerFactoryParam<QuizResultsCubit, String, void>(
      (quizId, _) => QuizResultsCubit(repository: teacherQuizzes, quizId: quizId),
    )
    ..registerFactory(() => TeacherCoursesCubit(teaching))
    ..registerFactoryParam<CreateCourseCubit, String, void>(
      (countryCode, _) => CreateCourseCubit(catalog: getIt(), teaching: teaching, countryCode: countryCode),
    )
    ..registerFactoryParam<CourseEditorCubit, String, void>(
      (courseId, _) => CourseEditorCubit(repository: teaching, courseId: courseId),
    )
    ..registerFactoryParam<LessonEditorCubit, String, void>(
      (lessonId, _) => LessonEditorCubit(repository: teaching, lessonId: lessonId),
    )
    ..registerFactoryParam<EnrollmentListCubit, EnrollmentStatus, void>(
      (status, _) => EnrollmentListCubit(repository: teaching, status: status),
    )
    ..registerFactory(() => MyLearningCubit(learning))
    ..registerFactoryParam<DiscoverCubit, int?, void>(
      (gradeLevelId, _) => DiscoverCubit(learning: learning, catalog: getIt(), gradeLevelId: gradeLevelId),
    )
    ..registerFactoryParam<TeacherProfileCubit, String, void>(
      (teacherId, _) => TeacherProfileCubit(repository: learning, teacherId: teacherId),
    )
    ..registerFactoryParam<StudentCourseCubit, String, void>(
      (courseId, _) => StudentCourseCubit(repository: learning, courseId: courseId),
    )
    ..registerFactoryParam<StudentLessonCubit, String, void>(
      (lessonId, _) => StudentLessonCubit(repository: learning, lessonId: lessonId),
    )
    ..registerFactoryParam<LessonProgressCubit, String, void>(
      (lessonId, _) => LessonProgressCubit(repository: learning, lessonId: lessonId),
    )
    ..registerFactoryParam<VideoPlaybackCubit, String, void>(
      (resourceId, _) => VideoPlaybackCubit(repository: learning, resourceId: resourceId),
    );
}

Future<RefreshOutcome> _refresh(AuthRepository repository, String refreshToken) async {
  final result = await repository.refresh(refreshToken);
  return switch (result) {
    ApiSuccess(:final value) => Refreshed(value.tokens),
    ApiError(:final failure) when failure.kind == ApiFailureKind.unauthorized => const RefreshRejected(),
    ApiError() => const RefreshUnavailable(),
  };
}
