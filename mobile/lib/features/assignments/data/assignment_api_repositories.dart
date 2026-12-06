import 'dart:typed_data';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../../content/models/content_models.dart';
import '../models/assignment_models.dart';

List<T> _list<T>(Object? data, T Function(Map<String, dynamic>) decode) =>
    (data! as List<Object?>).cast<Map<String, dynamic>>().map(decode).toList(growable: false);

/// [AssignmentRepository] backed by `/api/v1/learning/*`.
class AssignmentApiRepository implements AssignmentRepository {
  AssignmentApiRepository(this._client);

  static const _base = '/api/v1/learning';

  final ApiClient _client;

  static StudentAssignment _assignment(Object? data) => StudentAssignment.fromJson(data! as Map<String, dynamic>);

  @override
  Future<ApiResult<List<StudentAssignmentSummary>>> listForCourse(String courseId) =>
      _client.get('$_base/courses/$courseId/assignments', (data) => _list(data, StudentAssignmentSummary.fromJson));

  @override
  Future<ApiResult<StudentAssignment>> get(String assignmentId) =>
      _client.get('$_base/assignments/$assignmentId', _assignment);

  @override
  Future<ApiResult<StudentAssignment>> saveText(String assignmentId, String text) =>
      _client.put('$_base/assignments/$assignmentId/submission', {'bodyText': text}, _assignment);

  @override
  Future<ApiResult<StudentAssignment>> addFile(
    String assignmentId,
    PickedFile file, {
    void Function(double)? onProgress,
  }) => _client.upload(
    '$_base/assignments/$assignmentId/submission/files',
    bytes: file.bytes,
    fileName: file.name,
    decode: _assignment,
    onProgress: onProgress,
  );

  @override
  Future<ApiResult<StudentAssignment>> removeFile(String assignmentId, String fileId) =>
      _client.delete('$_base/assignments/$assignmentId/submission/files/$fileId', _assignment);

  @override
  Future<ApiResult<StudentAssignment>> submit(String assignmentId) =>
      _client.post('$_base/assignments/$assignmentId/submission/submit', null, _assignment);

  @override
  Future<ApiResult<Uint8List>> downloadFile(String assignmentId, String fileId) =>
      _client.download('$_base/assignments/$assignmentId/submission/files/$fileId');
}

/// [TeacherAssignmentRepository] backed by `/api/v1/teacher/*`.
class TeacherAssignmentApiRepository implements TeacherAssignmentRepository {
  TeacherAssignmentApiRepository(this._client);

  static const _base = '/api/v1/teacher';

  final ApiClient _client;

  static TeacherAssignment _assignment(Object? data) => TeacherAssignment.fromJson(data! as Map<String, dynamic>);

  static Submission _submission(Object? data) => Submission.fromJson(data! as Map<String, dynamic>);

  @override
  Future<ApiResult<List<TeacherAssignmentSummary>>> list(String courseId) =>
      _client.get('$_base/courses/$courseId/assignments', (data) => _list(data, TeacherAssignmentSummary.fromJson));

  @override
  Future<ApiResult<TeacherAssignment>> create(String courseId, AssignmentSettings settings) =>
      _client.post('$_base/courses/$courseId/assignments', settings.toJson(), _assignment);

  @override
  Future<ApiResult<TeacherAssignment>> get(String assignmentId) =>
      _client.get('$_base/assignments/$assignmentId', _assignment);

  @override
  Future<ApiResult<TeacherAssignment>> update(String assignmentId, AssignmentSettings settings) =>
      _client.put('$_base/assignments/$assignmentId', settings.toJson(), _assignment);

  @override
  Future<ApiResult<TeacherAssignment>> changeStatus(String assignmentId, ContentStatus status) =>
      _client.put('$_base/assignments/$assignmentId/status', {'status': status.apiName}, _assignment);

  @override
  Future<ApiResult<void>> delete(String assignmentId) => _client.delete('$_base/assignments/$assignmentId', (_) {});

  @override
  Future<ApiResult<List<SubmissionSummary>>> submissions(String assignmentId) =>
      _client.get('$_base/assignments/$assignmentId/submissions', (data) => _list(data, SubmissionSummary.fromJson));

  @override
  Future<ApiResult<Submission>> submission(String submissionId) =>
      _client.get('$_base/submissions/$submissionId', _submission);

  @override
  Future<ApiResult<Submission>> grade(String submissionId, double grade, String feedback) =>
      _client.put('$_base/submissions/$submissionId/grade', {'grade': grade, 'feedback': feedback}, _submission);

  @override
  Future<ApiResult<Uint8List>> downloadFile(String submissionId, String fileId) =>
      _client.download('$_base/submissions/$submissionId/files/$fileId');
}
