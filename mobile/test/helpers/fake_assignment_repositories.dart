import 'dart:typed_data';

import 'package:etutor_app/core/api/api_failure.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/assignments/data/file_gateway.dart';
import 'package:etutor_app/features/assignments/models/assignment_models.dart';
import 'package:etutor_app/features/content/models/content_models.dart';

const gradedFailure = ApiFailure(kind: ApiFailureKind.businessRule, code: 'assignment.already_graded');

Submission sampleSubmission({
  SubmissionStatus status = SubmissionStatus.draft,
  String? text,
  List<SubmissionFile> files = const [],
  bool isLate = false,
  double? grade,
  String? feedback,
}) => Submission(
  id: 'sub-1',
  assignmentId: 'as-1',
  assignmentTitle: 'Lab report',
  maxPoints: 10,
  studentName: 'Lina Saleh',
  status: status,
  bodyText: text,
  submittedAt: status == SubmissionStatus.draft ? null : DateTime.utc(2026, 12, 5, 10),
  isLate: isLate,
  grade: grade,
  feedback: feedback,
  gradedAt: grade == null ? null : DateTime.utc(2026, 12, 6, 10),
  files: files,
);

StudentAssignment sampleAssignment({Submission? submission, bool acceptsWork = true}) => StudentAssignment(
  id: 'as-1',
  title: 'Lab report',
  instructions: 'Describe the experiment.',
  maxPoints: 10,
  acceptsWork: acceptsWork,
  dueAt: DateTime.utc(2026, 12, 10, 18),
  submission: submission,
);

const pdfFile = SubmissionFile(id: 'f-1', fileName: 'report.pdf', contentType: 'application/pdf', sizeBytes: 250000);

/// In-memory [AssignmentRepository] that behaves like the server for one student and one assignment.
class FakeAssignmentRepository implements AssignmentRepository {
  StudentAssignment assignment = sampleAssignment();
  ApiResult<List<StudentAssignmentSummary>> listResult = const ApiSuccess([]);
  ApiFailure? nextFailure;
  final List<String> savedTexts = [];
  final List<String> uploaded = [];
  int submitCalls = 0;
  int _nextFile = 1;

  Submission _submission() => assignment.submission ?? sampleSubmission();

  ApiResult<StudentAssignment> _update(Submission Function(Submission) change) {
    if (nextFailure case final failure?) {
      nextFailure = null;
      return ApiError(failure);
    }

    assignment = StudentAssignment(
      id: assignment.id,
      title: assignment.title,
      instructions: assignment.instructions,
      maxPoints: assignment.maxPoints,
      acceptsWork: assignment.acceptsWork,
      dueAt: assignment.dueAt,
      submission: change(_submission()),
    );
    return ApiSuccess(assignment);
  }

  static Submission _draft(Submission current, {String? text, List<SubmissionFile>? files}) =>
      sampleSubmission(text: text ?? current.bodyText, files: files ?? current.files);

  @override
  Future<ApiResult<List<StudentAssignmentSummary>>> listForCourse(String courseId) async => listResult;

  @override
  Future<ApiResult<StudentAssignment>> get(String assignmentId) async => ApiSuccess(assignment);

  @override
  Future<ApiResult<StudentAssignment>> saveText(String assignmentId, String text) async {
    savedTexts.add(text);
    return _update((current) => _draft(current, text: text));
  }

  @override
  Future<ApiResult<StudentAssignment>> addFile(
    String assignmentId,
    PickedFile file, {
    void Function(double)? onProgress,
  }) async {
    onProgress?.call(0.5);
    uploaded.add(file.name);
    final added = SubmissionFile(
      id: 'f-${_nextFile++}',
      fileName: file.name,
      contentType: 'application/pdf',
      sizeBytes: file.bytes.length,
    );
    return _update((current) => _draft(current, files: [...current.files, added]));
  }

  @override
  Future<ApiResult<StudentAssignment>> removeFile(String assignmentId, String fileId) async =>
      _update((current) => _draft(current, files: [...current.files.where((file) => file.id != fileId)]));

  @override
  Future<ApiResult<StudentAssignment>> submit(String assignmentId) async {
    submitCalls++;
    return _update(
      (current) => sampleSubmission(status: SubmissionStatus.submitted, text: current.bodyText, files: current.files),
    );
  }

  @override
  Future<ApiResult<Uint8List>> downloadFile(String assignmentId, String fileId) async =>
      ApiSuccess(Uint8List.fromList([1, 2, 3]));
}

/// In-memory [TeacherAssignmentRepository].
class FakeTeacherAssignmentRepository implements TeacherAssignmentRepository {
  TeacherAssignment assignment = const TeacherAssignment(
    id: 'as-1',
    courseId: 'c-1',
    settings: AssignmentSettings(title: 'Lab report', maxPoints: 10, instructions: 'Describe the experiment.'),
    status: ContentStatus.published,
    hasSubmissions: true,
    submittedCount: 1,
    gradedCount: 0,
  );
  ApiResult<List<TeacherAssignmentSummary>> listResult = const ApiSuccess([]);
  List<SubmissionSummary> submissionList = [
    SubmissionSummary(
      id: 'sub-1',
      studentName: 'Lina Saleh',
      status: SubmissionStatus.submitted,
      isLate: true,
      fileCount: 1,
      submittedAt: DateTime.utc(2026, 12, 5, 10),
    ),
  ];
  Submission submissionResult = sampleSubmission(
    status: SubmissionStatus.submitted,
    text: 'My report',
    files: [pdfFile],
    isLate: true,
  );
  AssignmentSettings? created;
  final List<(double, String)> grades = [];

  @override
  Future<ApiResult<List<TeacherAssignmentSummary>>> list(String courseId) async => listResult;

  @override
  Future<ApiResult<TeacherAssignment>> create(String courseId, AssignmentSettings settings) async {
    created = settings;
    return ApiSuccess(assignment);
  }

  @override
  Future<ApiResult<TeacherAssignment>> get(String assignmentId) async => ApiSuccess(assignment);

  @override
  Future<ApiResult<TeacherAssignment>> update(String assignmentId, AssignmentSettings settings) async =>
      ApiSuccess(assignment);

  @override
  Future<ApiResult<TeacherAssignment>> changeStatus(String assignmentId, ContentStatus status) async {
    assignment = TeacherAssignment(
      id: assignment.id,
      courseId: assignment.courseId,
      settings: assignment.settings,
      status: status,
      hasSubmissions: assignment.hasSubmissions,
      submittedCount: assignment.submittedCount,
      gradedCount: assignment.gradedCount,
    );
    return ApiSuccess(assignment);
  }

  @override
  Future<ApiResult<void>> delete(String assignmentId) async => const ApiSuccess(null);

  @override
  Future<ApiResult<List<SubmissionSummary>>> submissions(String assignmentId) async => ApiSuccess(submissionList);

  @override
  Future<ApiResult<Submission>> submission(String submissionId) async => ApiSuccess(submissionResult);

  @override
  Future<ApiResult<Submission>> grade(String submissionId, double grade, String feedback) async {
    grades.add((grade, feedback));
    submissionResult = sampleSubmission(
      status: SubmissionStatus.graded,
      text: submissionResult.bodyText,
      files: submissionResult.files,
      isLate: submissionResult.isLate,
      grade: grade,
      feedback: feedback,
    );
    return ApiSuccess(submissionResult);
  }

  @override
  Future<ApiResult<Uint8List>> downloadFile(String submissionId, String fileId) async =>
      ApiSuccess(Uint8List.fromList([1]));
}

/// Picks whatever the test queued; records what was opened.
class FakeFileGateway implements FileGateway {
  PickedFile? nextPick;
  final List<String> opened = [];
  List<String>? lastExtensions;

  @override
  Future<PickedFile?> pick({List<String> extensions = AssignmentLimits.allowedExtensions}) async {
    lastExtensions = extensions;
    return nextPick;
  }

  @override
  Future<bool> open(String fileName, Uint8List bytes) async {
    opened.add(fileName);
    return true;
  }

  final List<(String, Uint8List)> saved = [];

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    saved.add((fileName, bytes));
    return true;
  }
}
