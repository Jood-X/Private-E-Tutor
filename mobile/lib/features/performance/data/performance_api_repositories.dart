import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../models/performance_models.dart';

/// [PerformanceRepository] backed by `/api/v1/learning/courses/{id}/performance`.
class PerformanceApiRepository implements PerformanceRepository {
  PerformanceApiRepository(this._client);

  final ApiClient _client;

  @override
  Future<ApiResult<CoursePerformance>> mine(String courseId) => _client.get(
    '/api/v1/learning/courses/$courseId/performance',
    (data) => CoursePerformance.fromJson(data! as Map<String, dynamic>),
  );
}

/// [TeacherPerformanceRepository] backed by `/api/v1/teacher/courses/{id}/performance`.
class TeacherPerformanceApiRepository implements TeacherPerformanceRepository {
  TeacherPerformanceApiRepository(this._client);

  static const _base = '/api/v1/teacher/courses';

  final ApiClient _client;

  @override
  Future<ApiResult<ClassPerformance>> forClass(String courseId) =>
      _client.get('$_base/$courseId/performance', (data) => ClassPerformance.fromJson(data! as Map<String, dynamic>));

  @override
  Future<ApiResult<StudentCoursePerformance>> forStudent(String courseId, String studentId) => _client.get(
    '$_base/$courseId/performance/students/$studentId',
    (data) => StudentCoursePerformance.fromJson(data! as Map<String, dynamic>),
  );
}
