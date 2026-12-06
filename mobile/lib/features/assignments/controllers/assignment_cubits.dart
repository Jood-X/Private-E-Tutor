import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../../core/state/loadable_cubit.dart';
import '../../content/models/content_models.dart';
import '../models/assignment_models.dart';

/// Failures found on the device before uploading; same codes as the server's.
const tooManyFilesFailure = ApiFailure(kind: ApiFailureKind.businessRule, code: 'assignment.too_many_files');
const fileTooLargeFailure = ApiFailure(kind: ApiFailureKind.validation, code: 'assignment.file_too_large');

ApiFailure? _failureOf<T>(ApiResult<T> result) => switch (result) {
  ApiSuccess() => null,
  ApiError(:final failure) => failure,
};

// ---- Student

class CourseAssignmentsCubit extends LoadableCubit<List<StudentAssignmentSummary>> {
  CourseAssignmentsCubit({required AssignmentRepository repository, required String courseId})
    : super(() => repository.listForCourse(courseId));
}

class AssignmentWorkState extends Equatable {
  const AssignmentWorkState({
    this.assignment = const Loadable.idle(),
    this.savingText = false,
    this.uploadName,
    this.uploadProgress = 0,
    this.submitting = false,
  });

  final Loadable<StudentAssignment> assignment;
  final bool savingText;

  /// The file being uploaded, if any.
  final String? uploadName;
  final double uploadProgress;
  final bool submitting;

  AssignmentWorkState copyWith({
    Loadable<StudentAssignment>? assignment,
    bool? savingText,
    String? Function()? uploadName,
    double? uploadProgress,
    bool? submitting,
  }) => AssignmentWorkState(
    assignment: assignment ?? this.assignment,
    savingText: savingText ?? this.savingText,
    uploadName: uploadName == null ? this.uploadName : uploadName(),
    uploadProgress: uploadProgress ?? this.uploadProgress,
    submitting: submitting ?? this.submitting,
  );

  @override
  List<Object?> get props => [assignment, savingText, uploadName, uploadProgress, submitting];
}

/// A student's work on one assignment: the text is saved as a draft, files are uploaded one at a time, then the work is
/// handed in. Any change to handed-in work makes it a draft again (the server decides; the screen shows it).
class AssignmentWorkCubit extends Cubit<AssignmentWorkState> {
  AssignmentWorkCubit({required AssignmentRepository repository, required String assignmentId})
    : _repository = repository,
      _assignmentId = assignmentId,
      super(const AssignmentWorkState());

  final AssignmentRepository _repository;
  final String _assignmentId;

  StudentAssignment? get _current => state.assignment.value;

  Future<void> load() async {
    emit(state.copyWith(assignment: Loadable.loading(_current)));
    final result = await _repository.get(_assignmentId);
    if (!isClosed) emit(state.copyWith(assignment: Loadable.from(result)));
  }

  /// Saves the text unless it is unchanged.
  Future<ApiFailure?> saveText(String text) async {
    final current = _current;
    if (current == null || !current.editable) return null;
    if (text.trim() == (current.submission?.bodyText ?? '').trim()) return null;
    emit(state.copyWith(savingText: true));
    final result = await _repository.saveText(_assignmentId, text);
    return _apply(result, state.copyWith(savingText: false));
  }

  Future<ApiFailure?> addFile(PickedFile file) async {
    final current = _current;
    if (current == null || !current.editable || state.uploadName != null) return null;
    if ((current.submission?.files.length ?? 0) >= AssignmentLimits.maxFiles) return tooManyFilesFailure;
    if (file.bytes.isEmpty || file.bytes.length > AssignmentLimits.maxFileBytes) return fileTooLargeFailure;

    emit(state.copyWith(uploadName: () => file.name, uploadProgress: 0));
    final result = await _repository.addFile(
      _assignmentId,
      file,
      onProgress: (progress) {
        if (!isClosed && state.uploadName != null) emit(state.copyWith(uploadProgress: progress));
      },
    );
    return _apply(result, state.copyWith(uploadName: () => null, uploadProgress: 0));
  }

  Future<ApiFailure?> removeFile(String fileId) async =>
      _apply(await _repository.removeFile(_assignmentId, fileId), state);

  Future<ApiFailure?> submit() async {
    if (state.submitting) return null;
    emit(state.copyWith(submitting: true));
    final result = await _repository.submit(_assignmentId);
    return _apply(result, state.copyWith(submitting: false));
  }

  Future<ApiResult<Uint8List>> download(String fileId) => _repository.downloadFile(_assignmentId, fileId);

  /// Takes the server's copy on success; on failure keeps what is shown (nothing was changed optimistically).
  ApiFailure? _apply(ApiResult<StudentAssignment> result, AssignmentWorkState base) {
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess(:final value):
        emit(base.copyWith(assignment: Loadable.loaded(value)));
        return null;
      case ApiError(:final failure):
        emit(base);
        return failure;
    }
  }
}

// ---- Teacher

class CourseAssignmentListCubit extends LoadableCubit<List<TeacherAssignmentSummary>> {
  CourseAssignmentListCubit({required TeacherAssignmentRepository repository, required String courseId})
    : _repository = repository,
      _courseId = courseId,
      super(() => repository.list(courseId));

  final TeacherAssignmentRepository _repository;
  final String _courseId;

  Future<ApiResult<TeacherAssignment>> create(AssignmentSettings settings) => _repository.create(_courseId, settings);
}

class AssignmentEditorState extends Equatable {
  const AssignmentEditorState({this.assignment = const Loadable.idle(), this.submissions = const Loadable.idle()});

  final Loadable<TeacherAssignment> assignment;
  final Loadable<List<SubmissionSummary>> submissions;

  @override
  List<Object?> get props => [assignment, submissions];
}

/// One assignment for its teacher: settings, status, and the work handed in.
class AssignmentEditorCubit extends Cubit<AssignmentEditorState> {
  AssignmentEditorCubit({required TeacherAssignmentRepository repository, required String assignmentId})
    : _repository = repository,
      _assignmentId = assignmentId,
      super(const AssignmentEditorState());

  final TeacherAssignmentRepository _repository;
  final String _assignmentId;

  Future<void> load() async {
    emit(
      AssignmentEditorState(
        assignment: Loadable.loading(state.assignment.value),
        submissions: Loadable.loading(state.submissions.value),
      ),
    );
    final (assignment, submissions) =
        await (_repository.get(_assignmentId), _repository.submissions(_assignmentId)).wait;
    if (!isClosed) {
      emit(AssignmentEditorState(assignment: Loadable.from(assignment), submissions: Loadable.from(submissions)));
    }
  }

  Future<ApiFailure?> saveSettings(AssignmentSettings settings) => _apply(_repository.update(_assignmentId, settings));

  Future<ApiFailure?> setStatus(ContentStatus status) => _apply(_repository.changeStatus(_assignmentId, status));

  Future<ApiFailure?> delete() async => _failureOf(await _repository.delete(_assignmentId));

  Future<ApiFailure?> _apply(Future<ApiResult<TeacherAssignment>> request) async {
    final result = await request;
    if (isClosed) return null;
    if (result case ApiSuccess(:final value)) {
      emit(AssignmentEditorState(assignment: Loadable.loaded(value), submissions: state.submissions));
    }

    return _failureOf(result);
  }
}

class SubmissionReviewState extends Equatable {
  const SubmissionReviewState({this.submission = const Loadable.idle(), this.saving = false});

  final Loadable<Submission> submission;
  final bool saving;

  @override
  List<Object?> get props => [submission, saving];
}

/// One handed-in submission for the teacher to read and grade.
class SubmissionReviewCubit extends Cubit<SubmissionReviewState> {
  SubmissionReviewCubit({required TeacherAssignmentRepository repository, required String submissionId})
    : _repository = repository,
      _submissionId = submissionId,
      super(const SubmissionReviewState());

  final TeacherAssignmentRepository _repository;
  final String _submissionId;

  Future<void> load() async {
    emit(SubmissionReviewState(submission: Loadable.loading(state.submission.value)));
    final result = await _repository.submission(_submissionId);
    if (!isClosed) emit(SubmissionReviewState(submission: Loadable.from(result)));
  }

  Future<ApiFailure?> grade(double grade, String feedback) async {
    if (state.saving) return null;
    emit(SubmissionReviewState(submission: state.submission, saving: true));
    final result = await _repository.grade(_submissionId, grade, feedback);
    if (isClosed) return null;
    emit(
      SubmissionReviewState(
        submission: switch (result) {
          ApiSuccess(:final value) => Loadable.loaded(value),
          ApiError() => state.submission,
        },
      ),
    );
    return _failureOf(result);
  }

  Future<ApiResult<Uint8List>> download(String fileId) => _repository.downloadFile(_submissionId, fileId);
}
