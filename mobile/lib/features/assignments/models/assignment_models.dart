import 'dart:typed_data';

import 'package:equatable/equatable.dart';

import '../../../core/api/api_result.dart';
import '../../content/models/content_models.dart';

DateTime? _utc(Object? value) => switch (value) {
  final String text => DateTime.parse(text.endsWith('Z') ? text : '${text}Z'),
  _ => null,
};

double _number(Object? value) => (value as num? ?? 0).toDouble();

double? _numberOrNull(Object? value) => (value as num?)?.toDouble();

List<T> _list<T>(Object? value, T Function(Map<String, dynamic>) decode) =>
    (value as List<Object?>? ?? const []).cast<Map<String, dynamic>>().map(decode).toList(growable: false);

/// Limits the server enforces (D30); the app checks them first to give a quick message.
abstract final class AssignmentLimits {
  static const maxFiles = 5;
  static const maxFileBytes = 10 * 1024 * 1024;
  static const bodyMax = 20000;
  static const feedbackMax = 4000;
  static const maxPoints = 1000;
  static const allowedExtensions = ['pdf', 'png', 'jpg', 'jpeg'];
}

enum SubmissionStatus {
  draft,
  submitted,
  graded;

  static SubmissionStatus? fromName(String? name) => switch (name) {
    'Draft' => draft,
    'Submitted' => submitted,
    'Graded' => graded,
    _ => null,
  };
}

class SubmissionFile extends Equatable {
  const SubmissionFile({required this.id, required this.fileName, required this.contentType, required this.sizeBytes});

  factory SubmissionFile.fromJson(Map<String, dynamic> json) => SubmissionFile(
    id: json['id'] as String,
    fileName: json['fileName'] as String,
    contentType: json['contentType'] as String,
    sizeBytes: json['sizeBytes'] as int,
  );

  final String id;
  final String fileName;
  final String contentType;
  final int sizeBytes;

  bool get isImage => contentType.startsWith('image/');

  @override
  List<Object?> get props => [id, fileName, contentType, sizeBytes];
}

/// A student's work on an assignment, as the student or the teacher sees it.
class Submission extends Equatable {
  const Submission({
    required this.id,
    required this.assignmentId,
    required this.assignmentTitle,
    required this.maxPoints,
    required this.studentName,
    required this.status,
    required this.isLate,
    required this.files,
    this.bodyText,
    this.submittedAt,
    this.grade,
    this.feedback,
    this.gradedAt,
  });

  factory Submission.fromJson(Map<String, dynamic> json) => Submission(
    id: json['id'] as String,
    assignmentId: json['assignmentId'] as String,
    assignmentTitle: json['assignmentTitle'] as String,
    maxPoints: _number(json['maxPoints']),
    studentName: json['studentName'] as String? ?? '',
    status: SubmissionStatus.fromName(json['status'] as String?) ?? SubmissionStatus.draft,
    bodyText: json['bodyText'] as String?,
    submittedAt: _utc(json['submittedAtUtc']),
    isLate: json['isLate'] as bool? ?? false,
    grade: _numberOrNull(json['grade']),
    feedback: json['feedback'] as String?,
    gradedAt: _utc(json['gradedAtUtc']),
    files: _list(json['files'], SubmissionFile.fromJson),
  );

  final String id;
  final String assignmentId;
  final String assignmentTitle;
  final double maxPoints;
  final String studentName;
  final SubmissionStatus status;
  final String? bodyText;
  final DateTime? submittedAt;
  final bool isLate;
  final double? grade;
  final String? feedback;
  final DateTime? gradedAt;
  final List<SubmissionFile> files;

  bool get isGraded => status == SubmissionStatus.graded;

  @override
  List<Object?> get props => [id, status, bodyText, submittedAt, isLate, grade, feedback, files];
}

// ---- Student

class StudentAssignmentSummary extends Equatable {
  const StudentAssignmentSummary({
    required this.id,
    required this.title,
    required this.maxPoints,
    required this.acceptsWork,
    required this.isLate,
    this.dueAt,
    this.status,
    this.grade,
  });

  factory StudentAssignmentSummary.fromJson(Map<String, dynamic> json) => StudentAssignmentSummary(
    id: json['id'] as String,
    title: json['title'] as String,
    dueAt: _utc(json['dueAtUtc']),
    maxPoints: _number(json['maxPoints']),
    acceptsWork: json['acceptsWork'] as bool,
    status: SubmissionStatus.fromName(json['submissionStatus'] as String?),
    isLate: json['isLate'] as bool? ?? false,
    grade: _numberOrNull(json['grade']),
  );

  final String id;
  final String title;
  final DateTime? dueAt;
  final double maxPoints;
  final bool acceptsWork;

  /// Null until the student starts work.
  final SubmissionStatus? status;
  final bool isLate;
  final double? grade;

  @override
  List<Object?> get props => [id, title, dueAt, maxPoints, acceptsWork, status, isLate, grade];
}

class StudentAssignment extends Equatable {
  const StudentAssignment({
    required this.id,
    required this.title,
    required this.instructions,
    required this.maxPoints,
    required this.acceptsWork,
    this.dueAt,
    this.availableFrom,
    this.submission,
  });

  factory StudentAssignment.fromJson(Map<String, dynamic> json) => StudentAssignment(
    id: json['id'] as String,
    title: json['title'] as String,
    instructions: json['instructions'] as String? ?? '',
    availableFrom: _utc(json['availableFromUtc']),
    dueAt: _utc(json['dueAtUtc']),
    maxPoints: _number(json['maxPoints']),
    acceptsWork: json['acceptsWork'] as bool,
    submission: switch (json['submission']) {
      final Map<String, dynamic> value => Submission.fromJson(value),
      _ => null,
    },
  );

  final String id;
  final String title;
  final String instructions;
  final DateTime? availableFrom;
  final DateTime? dueAt;
  final double maxPoints;
  final bool acceptsWork;
  final Submission? submission;

  /// The student can still change their work.
  bool get editable => acceptsWork && !(submission?.isGraded ?? false);

  @override
  List<Object?> get props => [id, title, instructions, dueAt, maxPoints, acceptsWork, submission];
}

/// A file chosen on the device, read into memory (files are at most 10 MB).
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

abstract interface class AssignmentRepository {
  Future<ApiResult<List<StudentAssignmentSummary>>> listForCourse(String courseId);

  Future<ApiResult<StudentAssignment>> get(String assignmentId);

  Future<ApiResult<StudentAssignment>> saveText(String assignmentId, String text);

  Future<ApiResult<StudentAssignment>> addFile(
    String assignmentId,
    PickedFile file, {
    void Function(double)? onProgress,
  });

  Future<ApiResult<StudentAssignment>> removeFile(String assignmentId, String fileId);

  Future<ApiResult<StudentAssignment>> submit(String assignmentId);

  Future<ApiResult<Uint8List>> downloadFile(String assignmentId, String fileId);
}

// ---- Teacher

class AssignmentSettings extends Equatable {
  const AssignmentSettings({required this.title, required this.maxPoints, this.instructions = '', this.dueAt});

  final String title;
  final String instructions;
  final double maxPoints;
  final DateTime? dueAt;

  Map<String, Object?> toJson() => {
    'title': title.trim(),
    'instructions': instructions.trim(),
    'unitId': null,
    'lessonId': null,
    'availableFromUtc': null,
    'dueAtUtc': dueAt?.toUtc().toIso8601String(),
    'maxPoints': maxPoints,
  };

  @override
  List<Object?> get props => [title, instructions, maxPoints, dueAt];
}

class TeacherAssignmentSummary extends Equatable {
  const TeacherAssignmentSummary({
    required this.id,
    required this.title,
    required this.status,
    required this.maxPoints,
    required this.submittedCount,
    required this.gradedCount,
    this.dueAt,
  });

  factory TeacherAssignmentSummary.fromJson(Map<String, dynamic> json) => TeacherAssignmentSummary(
    id: json['id'] as String,
    title: json['title'] as String,
    status: ContentStatus.fromName(json['status'] as String),
    maxPoints: _number(json['maxPoints']),
    dueAt: _utc(json['dueAtUtc']),
    submittedCount: json['submittedCount'] as int,
    gradedCount: json['gradedCount'] as int,
  );

  final String id;
  final String title;
  final ContentStatus status;
  final double maxPoints;
  final DateTime? dueAt;
  final int submittedCount;
  final int gradedCount;

  int get toGrade => submittedCount - gradedCount;

  @override
  List<Object?> get props => [id, title, status, maxPoints, dueAt, submittedCount, gradedCount];
}

class TeacherAssignment extends Equatable {
  const TeacherAssignment({
    required this.id,
    required this.courseId,
    required this.settings,
    required this.status,
    required this.hasSubmissions,
    required this.submittedCount,
    required this.gradedCount,
  });

  factory TeacherAssignment.fromJson(Map<String, dynamic> json) => TeacherAssignment(
    id: json['id'] as String,
    courseId: json['courseId'] as String,
    settings: AssignmentSettings(
      title: json['title'] as String,
      instructions: json['instructions'] as String? ?? '',
      maxPoints: _number(json['maxPoints']),
      dueAt: _utc(json['dueAtUtc']),
    ),
    status: ContentStatus.fromName(json['status'] as String),
    hasSubmissions: json['hasSubmissions'] as bool,
    submittedCount: json['submittedCount'] as int,
    gradedCount: json['gradedCount'] as int,
  );

  final String id;
  final String courseId;
  final AssignmentSettings settings;
  final ContentStatus status;
  final bool hasSubmissions;
  final int submittedCount;
  final int gradedCount;

  @override
  List<Object?> get props => [id, settings, status, hasSubmissions, submittedCount, gradedCount];
}

class SubmissionSummary extends Equatable {
  const SubmissionSummary({
    required this.id,
    required this.studentName,
    required this.status,
    required this.isLate,
    required this.fileCount,
    this.submittedAt,
    this.grade,
  });

  factory SubmissionSummary.fromJson(Map<String, dynamic> json) => SubmissionSummary(
    id: json['id'] as String,
    studentName: json['studentName'] as String,
    status: SubmissionStatus.fromName(json['status'] as String?) ?? SubmissionStatus.submitted,
    submittedAt: _utc(json['submittedAtUtc']),
    isLate: json['isLate'] as bool? ?? false,
    grade: _numberOrNull(json['grade']),
    fileCount: json['fileCount'] as int,
  );

  final String id;
  final String studentName;
  final SubmissionStatus status;
  final DateTime? submittedAt;
  final bool isLate;
  final double? grade;
  final int fileCount;

  @override
  List<Object?> get props => [id, studentName, status, submittedAt, isLate, grade, fileCount];
}

abstract interface class TeacherAssignmentRepository {
  Future<ApiResult<List<TeacherAssignmentSummary>>> list(String courseId);

  Future<ApiResult<TeacherAssignment>> create(String courseId, AssignmentSettings settings);

  Future<ApiResult<TeacherAssignment>> get(String assignmentId);

  Future<ApiResult<TeacherAssignment>> update(String assignmentId, AssignmentSettings settings);

  Future<ApiResult<TeacherAssignment>> changeStatus(String assignmentId, ContentStatus status);

  Future<ApiResult<void>> delete(String assignmentId);

  Future<ApiResult<List<SubmissionSummary>>> submissions(String assignmentId);

  Future<ApiResult<Submission>> submission(String submissionId);

  Future<ApiResult<Submission>> grade(String submissionId, double grade, String feedback);

  Future<ApiResult<Uint8List>> downloadFile(String submissionId, String fileId);
}
