import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/performance/models/performance_models.dart';

const forcesGroup = PerformanceGroup(
  kind: PerformanceGroupKind.topic,
  id: 'topic-forces',
  name: 'Forces',
  questionCount: 6,
  correctCount: 6,
  percent: 100,
  level: PerformanceLevel.strong,
);

const energyGroup = PerformanceGroup(
  kind: PerformanceGroupKind.topic,
  id: 'topic-energy',
  name: 'Energy',
  questionCount: 4,
  correctCount: 1,
  percent: 25,
  level: PerformanceLevel.needsWork,
);

const unitGroup = PerformanceGroup(
  kind: PerformanceGroupKind.unit,
  id: 'unit-1',
  name: 'Motion',
  questionCount: 1,
  correctCount: 1,
  percent: 100,
  level: PerformanceLevel.notEnoughData,
);

const samplePerformance = CoursePerformance(
  questionCount: 11,
  percent: 62.5,
  level: PerformanceLevel.developing,
  groups: [energyGroup, forcesGroup, unitGroup],
);

const sampleClass = ClassPerformance(
  studentCount: 2,
  studentsWithResults: 1,
  questionCount: 11,
  percent: 62.5,
  level: PerformanceLevel.developing,
  groups: [
    ClassGroup(
      kind: PerformanceGroupKind.topic,
      id: 'topic-energy',
      name: 'Energy',
      questionCount: 4,
      percent: 25,
      level: PerformanceLevel.needsWork,
      studentCount: 1,
      studentsNeedingWork: 1,
    ),
  ],
  students: [
    StudentPerformanceSummary(
      studentId: 'student-lina',
      name: 'Lina Saleh',
      questionCount: 11,
      percent: 62.5,
      level: PerformanceLevel.developing,
      weakest: energyGroup,
    ),
    StudentPerformanceSummary(
      studentId: 'student-omar',
      name: 'Omar Haddad',
      questionCount: 0,
      level: PerformanceLevel.notEnoughData,
    ),
  ],
);

class FakePerformanceRepository implements PerformanceRepository {
  ApiResult<CoursePerformance> result = const ApiSuccess(samplePerformance);
  final List<String> requested = [];

  @override
  Future<ApiResult<CoursePerformance>> mine(String courseId) async {
    requested.add(courseId);
    return result;
  }
}

class FakeTeacherPerformanceRepository implements TeacherPerformanceRepository {
  ApiResult<ClassPerformance> classResult = const ApiSuccess(sampleClass);
  final List<String> studentsRequested = [];

  @override
  Future<ApiResult<ClassPerformance>> forClass(String courseId) async => classResult;

  @override
  Future<ApiResult<StudentCoursePerformance>> forStudent(String courseId, String studentId) async {
    studentsRequested.add(studentId);
    return ApiSuccess(
      StudentCoursePerformance(studentId: studentId, studentName: 'Lina Saleh', performance: samplePerformance),
    );
  }
}
