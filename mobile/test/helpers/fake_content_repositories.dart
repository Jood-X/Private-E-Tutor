import 'dart:typed_data';

import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/core/api/paged.dart';
import 'package:etutor_app/features/assignments/models/assignment_models.dart' show PickedFile;
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/learning/models/learning_models.dart';
import 'package:etutor_app/features/teaching/models/teaching_models.dart';

const draftCourse = TeacherCourse(
  id: 'c-1',
  title: 'Physics 12',
  description: '',
  status: ContentStatus.draft,
  subjectName: 'Physics',
  gradeLevelName: 'Grade 12',
  units: [],
);

TeacherEnrollment pendingRequest(String id, {String student = 'Lina'}) => TeacherEnrollment(
  id: id,
  courseTitle: 'Physics 12',
  studentName: student,
  studentGradeName: 'Grade 12',
  status: EnrollmentStatus.pending,
  requestMessage: 'Please accept me',
);

/// In-memory [TeachingRepository]; tests set the answers they need and read what was sent.
class FakeTeachingRepository implements TeachingRepository {
  ApiResult<List<TeacherCourseSummary>> coursesResult = const ApiSuccess([]);
  ApiResult<TeacherCourse> courseResult = const ApiSuccess(draftCourse);

  /// Pages of enrollments by status; page N is `pages[N - 1]`.
  final Map<EnrollmentStatus, List<List<TeacherEnrollment>>> enrollmentPages = {};
  ApiResult<TeacherEnrollment>? decideResult;
  final List<(String, EnrollmentDecision, String?)> decisions = [];
  final List<int> requestedPages = [];

  @override
  Future<ApiResult<List<TeacherCourseSummary>>> listCourses() async => coursesResult;

  @override
  Future<ApiResult<TeacherCourse>> createCourse(NewCourse course) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> getCourse(String courseId) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> changeCourseStatus(String courseId, ContentStatus status) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> addUnit(String courseId, String title) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> changeUnitStatus(String unitId, ContentStatus status) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> deleteUnit(String unitId) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> addLesson(String unitId, String title) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> changeLessonStatus(String lessonId, ContentStatus status) async => courseResult;

  @override
  Future<ApiResult<TeacherCourse>> deleteLesson(String lessonId) async => courseResult;

  @override
  Future<ApiResult<LessonDetail>> getLesson(String lessonId) async => const ApiSuccess(sampleLesson);

  @override
  Future<ApiResult<LessonDetail>> updateLesson(String lessonId, LessonEdit edit) async =>
      const ApiSuccess(sampleLesson);

  @override
  Future<ApiResult<LessonDetail>> addLink(String lessonId, {required String title, required String url}) async =>
      const ApiSuccess(sampleLesson);

  /// Answers for "Add video"; the default adds [sampleVideo] to [sampleLesson].
  ApiResult<LessonDetail> addVideoResult = const ApiSuccess(lessonWithVideo);
  final List<(String, String?)> addedVideos = [];

  @override
  Future<ApiResult<LessonDetail>> addVideo(String lessonId, {required String url, String? title}) async {
    addedVideos.add((url, title));
    return addVideoResult;
  }

  @override
  Future<ApiResult<LessonDetail>> deleteResource(String resourceId) async => const ApiSuccess(sampleLesson);

  final List<CourseDetailsEdit> courseEdits = [];
  final List<(String, String, String)> unitEdits = [];
  final List<(String, int)> moves = [];
  final List<(String, bool, String)> documents = [];
  final List<String> downloads = [];

  @override
  Future<ApiResult<TeacherCourse>> updateCourse(String courseId, CourseDetailsEdit edit) async {
    courseEdits.add(edit);
    return courseResult;
  }

  @override
  Future<ApiResult<TeacherCourse>> updateUnit(
    String unitId, {
    required String title,
    required String description,
  }) async {
    unitEdits.add((unitId, title, description));
    return courseResult;
  }

  @override
  Future<ApiResult<TeacherCourse>> moveUnit(String unitId, int position) async {
    moves.add((unitId, position));
    return courseResult;
  }

  @override
  Future<ApiResult<TeacherCourse>> moveLesson(String lessonId, int position) async {
    moves.add((lessonId, position));
    return courseResult;
  }

  @override
  Future<ApiResult<LessonDetail>> addDocument(
    String lessonId, {
    required String title,
    required bool isRequired,
    required PickedFile file,
    void Function(double progress)? onProgress,
  }) async {
    documents.add((title, isRequired, file.name));
    onProgress?.call(1);
    return const ApiSuccess(sampleLesson);
  }

  @override
  Future<ApiResult<LessonDetail>> moveResource(String resourceId, int position) async {
    moves.add((resourceId, position));
    return const ApiSuccess(sampleLesson);
  }

  @override
  Future<ApiResult<Uint8List>> downloadDocument(String resourceId) async {
    downloads.add(resourceId);
    return ApiSuccess(Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));
  }

  @override
  Future<ApiResult<Paged<TeacherEnrollment>>> listEnrollments({required EnrollmentStatus status, int page = 1}) async {
    requestedPages.add(page);
    final pages = enrollmentPages[status] ?? const [<TeacherEnrollment>[]];
    return ApiSuccess(
      Paged(items: pages[page - 1], page: page, totalPages: pages.length, totalCount: pages.expand((p) => p).length),
    );
  }

  @override
  Future<ApiResult<TeacherEnrollment>> decide(String enrollmentId, EnrollmentDecision decision, {String? note}) async {
    decisions.add((enrollmentId, decision, note));
    return decideResult ?? ApiSuccess(pendingRequest(enrollmentId));
  }
}

const sampleLesson = LessonDetail(
  id: 'l-1',
  courseId: 'c-1',
  title: 'Newton\'s laws',
  summary: 'Forces and motion',
  notes: 'F = ma',
  status: ContentStatus.published,
  estimatedMinutes: 20,
  resources: [
    LessonResource(
      id: 'r-1',
      type: ResourceType.link,
      title: 'Simulation',
      isRequired: true,
      url: 'https://phet.colorado.edu/sim',
    ),
    LessonResource(
      id: 'r-2',
      type: ResourceType.document,
      title: 'Worksheet',
      isRequired: false,
      fileName: 'sheet.pdf',
    ),
  ],
);

const sampleVideo = LessonResource(
  id: 'r-3',
  type: ResourceType.video,
  title: 'Forces explained',
  isRequired: true,
  video: VideoInfo(isAvailable: true, durationSeconds: 725, thumbnailUrl: 'https://i.ytimg.com/vi/abc/mqdefault.jpg'),
);

const lessonWithVideo = LessonDetail(
  id: 'l-1',
  courseId: 'c-1',
  title: 'Newton laws',
  summary: '',
  notes: '',
  status: ContentStatus.published,
  resources: [sampleVideo],
);

TeacherCard teacherCard(String id, String name) =>
    TeacherCard(id: id, displayName: name, headline: 'Physics teacher', subjects: const ['Physics'], courseCount: 1);

const physicsCourse = PublicCourse(
  id: 'c-1',
  title: 'Physics 12',
  description: 'Mechanics and waves',
  subjectName: 'Physics',
  gradeLevelName: 'Grade 12',
  unitCount: 2,
  lessonCount: 6,
);

const khaled = TeacherDetail(
  id: 't-1',
  displayName: 'Khaled',
  headline: 'Physics teacher',
  bio: 'Ten years of Tawjihi physics.',
  isAcceptingStudents: true,
  courses: [physicsCourse],
);

/// In-memory [LearningRepository]; tests set the answers they need and read what was sent.
class FakeLearningRepository implements LearningRepository {
  /// Answers searches; receives the query and page.
  Future<ApiResult<Paged<TeacherCard>>> Function(TeacherQuery query, int page) onSearch =
      (_, page) async => ApiSuccess(Paged(items: const [], page: page, totalPages: 1, totalCount: 0));
  final List<(TeacherQuery, int)> searches = [];
  ApiResult<TeacherDetail> teacherResult = const ApiSuccess(khaled);
  ApiResult<MyEnrollment>? requestResult;
  final List<(String, String?)> requests = [];
  ApiResult<List<MyEnrollment>> enrollmentsResult = const ApiSuccess([]);
  ApiResult<StudentCourse>? courseResult;
  ApiResult<LessonDetail> lessonResult = const ApiSuccess(sampleLesson);
  ApiResult<VideoPlayback> playbackResult = const ApiSuccess(
    VideoPlayback(
      resourceId: 'r-3',
      provider: 'youtube',
      assetId: 'dQw4w9WgXcQ',
      title: 'Forces explained',
      durationSeconds: 725,
    ),
  );

  @override
  Future<ApiResult<VideoPlayback>> getPlayback(String resourceId) async => playbackResult;

  final List<String> downloads = [];

  @override
  Future<ApiResult<Uint8List>> downloadDocument(String resourceId) async {
    downloads.add(resourceId);
    return ApiSuccess(Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));
  }

  /// Progress returned by every progress call; tests change it to simulate the server.
  LessonProgress progress = const LessonProgress(
    lessonId: 'l-1',
    status: LessonProgressStatus.inProgress,
    resources: [],
  );
  ApiResult<LessonProgress>? progressError;
  final List<String> openedLessons = [];
  final List<String> completedLessons = [];
  final List<String> completedResources = [];
  final List<(String, List<WatchedSegment>, int, int?)> videoReports = [];

  Future<ApiResult<LessonProgress>> _progress() async => progressError ?? ApiSuccess(progress);

  @override
  Future<ApiResult<LessonProgress>> openLesson(String lessonId) {
    openedLessons.add(lessonId);
    return _progress();
  }

  @override
  Future<ApiResult<LessonProgress>> completeLesson(String lessonId) {
    completedLessons.add(lessonId);
    return _progress();
  }

  @override
  Future<ApiResult<LessonProgress>> completeResource(String resourceId) {
    completedResources.add(resourceId);
    return _progress();
  }

  @override
  Future<ApiResult<LessonProgress>> reportVideo(
    String resourceId, {
    required List<WatchedSegment> segments,
    required int positionSeconds,
    int? durationSeconds,
  }) {
    videoReports.add((resourceId, segments, positionSeconds, durationSeconds));
    return _progress();
  }

  @override
  Future<ApiResult<Paged<TeacherCard>>> searchTeachers(TeacherQuery query, {int page = 1}) {
    searches.add((query, page));
    return onSearch(query, page);
  }

  @override
  Future<ApiResult<TeacherDetail>> getTeacher(String teacherId) async => teacherResult;

  @override
  Future<ApiResult<MyEnrollment>> requestEnrollment(String courseId, {String? message}) async {
    requests.add((courseId, message));
    return requestResult ??
        ApiSuccess(
          MyEnrollment(
            id: 'e-1',
            courseId: courseId,
            courseTitle: 'Physics 12',
            subjectName: 'Physics',
            teacherName: 'Khaled',
            status: EnrollmentStatus.pending,
          ),
        );
  }

  @override
  Future<ApiResult<List<MyEnrollment>>> myEnrollments() async => enrollmentsResult;

  @override
  Future<ApiResult<MyEnrollment>> withdraw(String enrollmentId) async => ApiSuccess(
    MyEnrollment(
      id: enrollmentId,
      courseId: 'c-1',
      courseTitle: 'Physics 12',
      subjectName: 'Physics',
      teacherName: 'Khaled',
      status: EnrollmentStatus.withdrawn,
    ),
  );

  @override
  Future<ApiResult<StudentCourse>> getCourse(String courseId) async =>
      courseResult ??
      const ApiSuccess(
        StudentCourse(
          id: 'c-1',
          title: 'Physics 12',
          description: '',
          subjectName: 'Physics',
          gradeLevelName: 'Grade 12',
          teacherId: 't-1',
          teacherName: 'Khaled',
        ),
      );

  @override
  Future<ApiResult<LessonDetail>> getLesson(String lessonId) async => lessonResult;
}
