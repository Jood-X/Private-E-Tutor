import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../core/api/api_result.dart';
import '../features/account/controllers/account_cubits.dart';
import '../features/account/models/account_repository.dart';
import '../features/account/views/account_data_screen.dart';
import '../features/account/views/edit_profile_screens.dart';
import '../features/account/views/forgot_password_screen.dart';
import '../features/account/views/verify_email_screen.dart';
import '../features/app_mode/controllers/app_mode_cubit.dart';
import '../features/app_mode/views/single_teacher_screens.dart';
import '../features/assignments/controllers/assignment_cubits.dart';
import '../features/assignments/data/file_gateway.dart';
import '../features/assignments/views/assignment_editor_screen.dart';
import '../features/assignments/views/assignment_screen.dart';
import '../features/auth/controllers/session_cubit.dart';
import '../features/auth/controllers/sign_in_cubit.dart';
import '../features/auth/controllers/student_signup_cubit.dart';
import '../features/auth/controllers/study_details_cubit.dart';
import '../features/auth/controllers/teacher_signup_cubit.dart';
import '../features/auth/models/app_user.dart';
import '../features/auth/views/create_account_screen.dart';
import '../features/auth/views/sign_in_screen.dart';
import '../features/auth/views/splash_screen.dart';
import '../features/auth/views/study_details_screen.dart';
import '../features/auth/views/teacher_signup_screen.dart';
import '../features/auth/views/welcome_screen.dart';
import '../features/content/models/content_models.dart';
import '../features/learning/controllers/discover_cubit.dart';
import '../features/learning/controllers/learning_cubits.dart';
import '../features/learning/views/discover_screen.dart';
import '../features/learning/views/my_learning_screen.dart';
import '../features/learning/views/student_course_screen.dart';
import '../features/learning/views/student_lesson_screen.dart';
import '../features/learning/views/teacher_profile_screen.dart';
import '../features/learning/views/video_player_screen.dart';
import '../features/onboarding/controllers/curriculum_selection_cubit.dart';
import '../features/onboarding/models/catalog_models.dart';
import '../features/onboarding/views/curriculum_selection_screen.dart';
import '../features/performance/controllers/performance_cubits.dart';
import '../features/performance/views/performance_screens.dart';
import '../features/profile/views/profile_screen.dart';
import '../features/quizzes/controllers/attempt_cubit.dart';
import '../features/quizzes/controllers/teacher_quiz_cubits.dart';
import '../features/quizzes/models/quiz_models.dart';
import '../features/quizzes/views/attempt_screen.dart';
import '../features/quizzes/views/quiz_editor_screen.dart';
import '../features/quizzes/views/topics_screen.dart';
import '../features/scheduling/controllers/scheduling_cubits.dart';
import '../features/scheduling/data/seen_decisions_store.dart';
import '../features/scheduling/models/scheduling_models.dart'
    show BookingRequest, StudentSchedulingRepository, TeacherSchedulingRepository;
import '../features/scheduling/views/availability_screen.dart';
import '../features/scheduling/views/book_lessons_screen.dart';
import '../features/scheduling/views/student_schedule_screen.dart';
import '../features/scheduling/views/teacher_schedule_screen.dart';
import '../features/settings/views/settings_screen.dart';
import '../features/teaching/controllers/create_course_cubit.dart';
import '../features/teaching/controllers/enrollment_requests_cubit.dart';
import '../features/teaching/controllers/teacher_courses_cubit.dart';
import '../features/teaching/models/teaching_models.dart';
import '../features/teaching/views/course_editor_screen.dart';
import '../features/teaching/views/create_course_screen.dart';
import '../features/teaching/views/enrollment_requests_screen.dart';
import '../features/teaching/views/lesson_editor_screen.dart';
import '../features/teaching/views/teacher_courses_screen.dart';
import '../l10n/generated/app_localizations.dart';
import 'role_shell.dart';

/// Route paths. Every key screen is deep-linkable by path. Student screens live under `/s`, teacher
/// screens under `/t`; each role only reaches its own (see [redirectFor]).
abstract final class AppRoutes {
  static const splash = '/splash';
  static const welcome = '/welcome';
  static const signIn = '/sign-in';
  static const studentSignup = '/signup/student';
  static const studentDetails = '/signup/student/details';
  static const studentAccount = '/signup/student/account';
  static const teacherSignup = '/signup/teacher';
  static const settings = '/settings';
  static const forgotPassword = '/forgot-password';

  // Either role
  static const verifyEmail = '/account/verify-email';
  static const editProfile = '/account/profile';
  static const editTeaching = '/account/teaching';
  static const editStudy = '/account/study';
  static const accountData = '/account/data';

  // Student
  static const learning = '/s/learning';
  static const discover = '/s/discover';
  static const studentProfile = '/s/profile';
  static const studentSchedule = '/s/schedule';
  static String teacherProfile(String teacherId) => '/s/teachers/$teacherId';
  static String studentCourse(String courseId) => '/s/courses/$courseId';
  static String studentLesson(String lessonId) => '/s/lessons/$lessonId';
  static String studentVideo(String resourceId, {int startSeconds = 0}) =>
      startSeconds > 0 ? '/s/videos/$resourceId?start=$startSeconds' : '/s/videos/$resourceId';
  static String studentQuiz(String quizId) => '/s/quizzes/$quizId';
  static String studentAssignment(String assignmentId) => '/s/assignments/$assignmentId';
  static String myPerformance(String courseId) => '/s/courses/$courseId/performance';
  static String bookLessons(String courseId) => '/s/courses/$courseId/book';

  // Teacher
  static const teacherCourses = '/t/courses';
  static const newCourse = '/t/courses/new';
  static const requests = '/t/requests';
  static const teacherAccount = '/t/profile';
  static const teacherSchedule = '/t/schedule';
  static const availability = '/t/availability';
  static String courseEditor(String courseId) => '/t/courses/$courseId';
  static String lessonEditor(String lessonId) => '/t/lessons/$lessonId';
  static String quizEditor(String quizId) => '/t/quizzes/$quizId';
  static String assignmentEditor(String assignmentId) => '/t/assignments/$assignmentId';
  static String classPerformance(String courseId) => '/t/courses/$courseId/performance';
  static String courseTopics(String courseId) => '/t/courses/$courseId/topics';
  static String studentPerformance(String courseId, String studentId) =>
      '/t/courses/$courseId/performance/students/$studentId';

  /// Where a signed-in user starts.
  static String homeFor(UserRole? role) => role == UserRole.teacher ? teacherCourses : learning;

  static bool isSignedOutOnly(String location) =>
      location == welcome || location == signIn || location == forgotPassword || location.startsWith('/signup');
}

/// Decides where a user may be, based only on the session state and role (pure, unit-tested).
String? redirectFor(SessionStatus status, String location, {UserRole? role}) {
  switch (status) {
    case SessionStatus.restoring || SessionStatus.unavailable:
      return location == AppRoutes.splash ? null : AppRoutes.splash;
    case SessionStatus.signedOut:
      return AppRoutes.isSignedOutOnly(location) || location == AppRoutes.settings ? null : AppRoutes.welcome;
    case SessionStatus.signedIn:
      final home = AppRoutes.homeFor(role);
      if (AppRoutes.isSignedOutOnly(location) || location == AppRoutes.splash || location == '/') return home;
      // Each role stays in its own area; a wrong-area deep link goes to the user's home.
      final teacher = role == UserRole.teacher;
      if (location.startsWith('/t/') && !teacher) return home;
      if (location.startsWith('/s/') && teacher) return home;
      return null;
  }
}

GoRouter buildRouter(GetIt locator) {
  final session = locator<SessionCubit>();
  return GoRouter(
    initialLocation: AppRoutes.splash,
    // Redirects depend only on status and role. Profile edits must not re-run them: that would restore a
    // screen the user just closed.
    refreshListenable: _StreamListenable(session.stream.map((state) => (state.status, state.user?.role)).distinct()),
    redirect: (_, state) => redirectFor(session.state.status, state.matchedLocation, role: session.state.user?.role),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: AppRoutes.welcome, builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: AppRoutes.signIn, builder: (_, _) => SignInScreen(createController: locator.call<SignInCubit>)),
      GoRoute(
        path: AppRoutes.teacherSignup,
        builder: (_, _) => TeacherSignupScreen(createController: locator.call<TeacherSignupCubit>),
      ),
      // The three student sign-up steps share one flow controller for as long as any of them is open.
      ShellRoute(
        builder: (_, _, child) => BlocProvider(create: (_) => locator<StudentSignupCubit>(), child: child),
        routes: [
          GoRoute(
            path: AppRoutes.studentSignup,
            builder: (_, _) {
              // Single-teacher mode (D43): country and curriculum are fixed, so sign-up starts at the grade.
              final plan = locator<AppModeCubit>().state?.singleTeacher;
              if (plan == null) {
                return CurriculumSelectionScreen(createController: locator.call<CurriculumSelectionCubit>);
              }
              return SingleTeacherSignupStart(
                plan: plan,
                child: StudyDetailsScreen(
                  createController: (Curriculum curriculum) => locator<StudyDetailsCubit>(param1: curriculum),
                ),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.studentDetails,
            builder:
                (_, _) => StudyDetailsScreen(
                  createController: (Curriculum curriculum) => locator<StudyDetailsCubit>(param1: curriculum),
                ),
          ),
          GoRoute(path: AppRoutes.studentAccount, builder: (_, _) => const CreateAccountScreen()),
        ],
      ),
      GoRoute(path: AppRoutes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder:
            (_, state) => ForgotPasswordScreen(
              createController: () => locator<ForgotPasswordCubit>(param1: state.uri.queryParameters['email'] ?? ''),
            ),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (_, _) => VerifyEmailScreen(createController: locator.call<VerifyEmailCubit>),
      ),
      GoRoute(
        path: AppRoutes.editProfile,
        builder:
            (_, _) => EditProfileScreen(
              createSave: locator.call<ProfileSaveCubit>,
              createCountries: locator.call<CountryOptionsCubit>,
            ),
      ),
      GoRoute(
        path: AppRoutes.editTeaching,
        builder: (_, _) => EditTeachingScreen(createSave: locator.call<ProfileSaveCubit>),
      ),
      GoRoute(
        path: AppRoutes.accountData,
        builder:
            (_, _) =>
                AccountDataScreen(createController: locator.call<AccountDataCubit>, files: locator<FileGateway>()),
      ),
      GoRoute(
        path: AppRoutes.editStudy,
        builder:
            (_, _) => EditStudyScreen(
              createSave: locator.call<ProfileSaveCubit>,
              createCurriculum: (user) => locator<StudyCurriculumCubit>(param1: user),
              createChoices: (curriculum) => locator<StudyDetailsCubit>(param1: curriculum),
            ),
      ),
      ..._studentRoutes(locator, session),
      ..._teacherRoutes(locator, session),
    ],
  );
}

List<RouteBase> _studentRoutes(GetIt locator, SessionCubit session) => [
  StatefulShellRoute.indexedStack(
    builder: (context, _, shell) {
      final l10n = AppLocalizations.of(context);
      return RoleShell(
        shell: shell,
        badgeTab: 2,
        onResumed: () => _reloadProfile(locator, session),
        createBadge:
            () => ScheduleBadgeCubit.student(
              repository: locator<StudentSchedulingRepository>(),
              seen: locator<SeenDecisionsStore>(),
              userId: session.state.user?.id ?? '',
            ),
        tabs: [
          ShellTab(label: l10n.navLearning, icon: Icons.school_outlined, selectedIcon: Icons.school_rounded),
          if (context.watch<AppModeCubit>().isSingleTeacher)
            ShellTab(label: l10n.navCourses, icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded)
          else
            ShellTab(label: l10n.navDiscover, icon: Icons.search_rounded, selectedIcon: Icons.manage_search_rounded),
          ShellTab(label: l10n.navSchedule, icon: Icons.event_note_outlined, selectedIcon: Icons.event_note_rounded),
          ShellTab(label: l10n.navProfile, icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded),
        ],
      );
    },
    branches: [
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.learning,
            builder: (_, _) => MyLearningScreen(createController: locator.call<MyLearningCubit>),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.discover,
            builder: (_, _) {
              // Single-teacher mode (D43): the teacher's courses instead of a teacher search.
              final plan = locator<AppModeCubit>().state?.singleTeacher;
              if (plan == null) {
                return DiscoverScreen(
                  createController: () => locator<DiscoverCubit>(param1: session.state.user?.student?.gradeLevelId),
                );
              }
              final teacherId = plan.teacherId;
              if (teacherId == null) return const CoursesComingSoonScreen();
              return TeacherProfileScreen(createController: () => locator<TeacherProfileCubit>(param1: teacherId));
            },
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.studentSchedule,
            builder:
                (_, _) => StudentScheduleScreen(
                  createSessions: locator.call<StudentSessionsCubit>,
                  createRequests: locator.call<MyBookingRequestsCubit>,
                ),
          ),
        ],
      ),
      StatefulShellBranch(routes: [GoRoute(path: AppRoutes.studentProfile, builder: (_, _) => const ProfileScreen())]),
    ],
  ),
  GoRoute(
    path: '/s/teachers/:id',
    builder:
        (_, state) => TeacherProfileScreen(
          createController: () => locator<TeacherProfileCubit>(param1: state.pathParameters['id']),
        ),
  ),
  GoRoute(
    path: '/s/courses/:id',
    builder:
        (_, state) => StudentCourseScreen(
          createController: () => locator<StudentCourseCubit>(param1: state.pathParameters['id']),
          createQuizzesController: () => locator<CourseQuizzesCubit>(param1: state.pathParameters['id']),
          createAssignmentsController: () => locator<CourseAssignmentsCubit>(param1: state.pathParameters['id']),
        ),
  ),
  GoRoute(
    path: '/s/courses/:id/performance',
    builder:
        (_, state) => MyPerformanceScreen(
          createController: () => locator<MyPerformanceCubit>(param1: state.pathParameters['id']),
        ),
  ),
  GoRoute(
    path: '/s/courses/:id/book',
    builder:
        (_, state) => BookLessonsScreen(
          // "Request again" passes the earlier request to fill the form.
          createController:
              () =>
                  locator<BookLessonsCubit>(param1: state.pathParameters['id'], param2: state.extra as BookingRequest?),
          onBooked: (context) => context.go(AppRoutes.studentSchedule),
        ),
  ),
  GoRoute(
    path: '/s/assignments/:id',
    builder:
        (_, state) => AssignmentScreen(
          createController: () => locator<AssignmentWorkCubit>(param1: state.pathParameters['id']),
          files: locator(),
        ),
  ),
  GoRoute(
    path: '/s/quizzes/:id',
    builder:
        (_, state) => AttemptScreen(createController: () => locator<AttemptCubit>(param1: state.pathParameters['id'])),
  ),
  GoRoute(
    path: '/s/videos/:id',
    builder:
        (_, state) => VideoPlayerScreen(
          createController: () => locator<VideoPlaybackCubit>(param1: state.pathParameters['id']),
          startSeconds: int.tryParse(state.uri.queryParameters['start'] ?? '') ?? 0,
        ),
  ),
  GoRoute(
    path: '/s/lessons/:id',
    builder:
        (_, state) => StudentLessonScreen(
          createController: () => locator<StudentLessonCubit>(param1: state.pathParameters['id']),
          createProgressController: () => locator<LessonProgressCubit>(param1: state.pathParameters['id']),
          files: locator<FileGateway>(),
        ),
  ),
];

List<RouteBase> _teacherRoutes(GetIt locator, SessionCubit session) => [
  StatefulShellRoute.indexedStack(
    builder: (context, _, shell) {
      final l10n = AppLocalizations.of(context);
      return RoleShell(
        shell: shell,
        badgeTab: 2,
        onResumed: () => _reloadProfile(locator, session),
        createBadge: () => ScheduleBadgeCubit.teacher(locator<TeacherSchedulingRepository>()),
        tabs: [
          ShellTab(label: l10n.navCourses, icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book_rounded),
          ShellTab(label: l10n.navRequests, icon: Icons.inbox_outlined, selectedIcon: Icons.inbox_rounded),
          ShellTab(label: l10n.navSchedule, icon: Icons.event_note_outlined, selectedIcon: Icons.event_note_rounded),
          ShellTab(label: l10n.navProfile, icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded),
        ],
      );
    },
    branches: [
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.teacherCourses,
            builder: (_, _) => TeacherCoursesScreen(createController: locator.call<TeacherCoursesCubit>),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.requests,
            builder:
                (_, _) => EnrollmentRequestsScreen(
                  createController: (EnrollmentStatus status) => locator<EnrollmentListCubit>(param1: status),
                ),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: AppRoutes.teacherSchedule,
            builder:
                (_, _) => TeacherScheduleScreen(
                  createSessions: locator.call<TeacherSessionsCubit>,
                  createInbox: locator.call<BookingInboxCubit>,
                  onOpenAvailability: (context) => context.push(AppRoutes.availability),
                ),
          ),
        ],
      ),
      StatefulShellBranch(routes: [GoRoute(path: AppRoutes.teacherAccount, builder: (_, _) => const ProfileScreen())]),
    ],
  ),
  // Declared before '/t/courses/:id' so "new" is never read as a course ID.
  GoRoute(
    path: AppRoutes.newCourse,
    builder:
        (_, _) => CreateCourseScreen(
          createController: () => locator<CreateCourseCubit>(param1: session.state.user?.countryCode ?? ''),
        ),
  ),
  GoRoute(
    path: '/t/courses/:id',
    builder:
        (_, state) => CourseEditorScreen(
          createController: () => locator<CourseEditorCubit>(param1: state.pathParameters['id']),
          createQuizzesController: () => locator<CourseQuizListCubit>(param1: state.pathParameters['id']),
          createAssignmentsController: () => locator<CourseAssignmentListCubit>(param1: state.pathParameters['id']),
        ),
  ),
  GoRoute(
    path: '/t/courses/:id/performance',
    builder:
        (_, state) => ClassPerformanceScreen(
          createController: () => locator<ClassPerformanceCubit>(param1: state.pathParameters['id']),
          onOpenStudent:
              (context, student) =>
                  context.push(AppRoutes.studentPerformance(state.pathParameters['id']!, student.studentId)),
        ),
  ),
  GoRoute(
    path: '/t/courses/:id/performance/students/:studentId',
    builder:
        (_, state) => StudentPerformanceScreen(
          createController:
              () => locator<StudentPerformanceCubit>(
                param1: state.pathParameters['id'],
                param2: state.pathParameters['studentId'],
              ),
        ),
  ),
  GoRoute(
    path: AppRoutes.availability,
    builder: (_, _) => AvailabilityScreen(createController: locator.call<AvailabilityEditorCubit>),
  ),
  GoRoute(
    path: '/t/assignments/:id',
    builder:
        (_, state) => AssignmentEditorScreen(
          createController: () => locator<AssignmentEditorCubit>(param1: state.pathParameters['id']),
          createReviewController: (submissionId) => locator<SubmissionReviewCubit>(param1: submissionId),
          files: locator(),
        ),
  ),
  GoRoute(
    path: '/t/quizzes/:id',
    builder:
        (_, state) => QuizEditorScreen(
          createController: () => locator<QuizEditorCubit>(param1: state.pathParameters['id']),
          createBankController: (courseId) => locator<BankPickerCubit>(param1: courseId),
          createResultsController: () => locator<QuizResultsCubit>(param1: state.pathParameters['id']),
          loadLessons:
              (courseId) async => switch (await locator<TeachingRepository>().getCourse(courseId)) {
                ApiSuccess(:final value) => lessonOptions(value),
                ApiError() => const <LessonOption>[],
              },
        ),
  ),
  GoRoute(
    path: '/t/courses/:id/topics',
    builder:
        (_, state) => TopicsScreen(createController: () => locator<TopicsCubit>(param1: state.pathParameters['id'])),
  ),
  GoRoute(
    path: '/t/lessons/:id',
    builder:
        (_, state) => LessonEditorScreen(
          createController: () => locator<LessonEditorCubit>(param1: state.pathParameters['id']),
          files: locator<FileGateway>(),
        ),
  ),
];

/// Picks up profile changes made elsewhere while the app was away (guardian consent, teacher verification).
Future<void> _reloadProfile(GetIt locator, SessionCubit session) async {
  if (session.state.status != SessionStatus.signedIn) return;
  final result = await locator<AccountRepository>().me();
  if (result case ApiSuccess(:final value)) session.updateUser(value);
}

/// Lets the router re-run its redirect whenever the session changes.
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
