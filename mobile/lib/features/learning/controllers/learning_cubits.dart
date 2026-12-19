import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../../core/state/loadable_cubit.dart';
import '../../content/models/content_models.dart';
import '../models/learning_models.dart';

/// A teacher's public profile and courses; lets the student ask to join a course.
class TeacherProfileCubit extends LoadableCubit<TeacherDetail> {
  TeacherProfileCubit({required LearningRepository repository, required String teacherId})
    : _repository = repository,
      super(() => repository.getTeacher(teacherId));

  final LearningRepository _repository;

  /// On success the course shows as pending without a reload.
  Future<ApiFailure?> requestToJoin(String courseId, {String? message}) async {
    final result = await _repository.requestEnrollment(courseId, message: message);
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess(:final value):
        final teacher = state.value;
        if (teacher != null) {
          final course = teacher.courses.firstWhere((course) => course.id == courseId);
          emit(Loadable.loaded(teacher.withCourse(course.withStatus(value.status))));
        }
        return null;
      case ApiError(:final failure):
        return failure;
    }
  }
}

/// The student's enrollments ("My learning"). Withdrawing happens on the course screen.
class MyLearningCubit extends LoadableCubit<List<MyEnrollment>> {
  MyLearningCubit(LearningRepository repository) : super(repository.myEnrollments);
}

/// One course: summary for everyone, outline once approved. The student can withdraw from here.
class StudentCourseCubit extends LoadableCubit<StudentCourse> {
  StudentCourseCubit({required LearningRepository repository, required String courseId})
    : _repository = repository,
      super(() => repository.getCourse(courseId));

  final LearningRepository _repository;

  Future<ApiFailure?> withdraw() async {
    final enrollmentId = state.value?.enrollmentId;
    if (enrollmentId == null) return null;
    final result = await _repository.withdraw(enrollmentId);
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess():
        await load();
        return null;
      case ApiError(:final failure):
        return failure;
    }
  }
}

/// A lesson the student can open (its course must be approved for them).
class StudentLessonCubit extends LoadableCubit<LessonDetail> {
  StudentLessonCubit({required LearningRepository repository, required String lessonId})
    : _repository = repository,
      super(() => repository.getLesson(lessonId));

  final LearningRepository _repository;

  /// A document resource's bytes, for the device's viewer.
  Future<ApiResult<Uint8List>> download(String resourceId) => _repository.downloadDocument(resourceId);
}

/// Playback details for one video (only returned to approved students and the course's teacher).
class VideoPlaybackCubit extends LoadableCubit<VideoPlayback> {
  VideoPlaybackCubit({required LearningRepository repository, required String resourceId})
    : _repository = repository,
      _resourceId = resourceId,
      super(() => repository.getPlayback(resourceId));

  final LearningRepository _repository;
  final String _resourceId;

  /// This video's progress as of the last successful report.
  final ValueNotifier<ResourceProgress?> watched = ValueNotifier(null);

  /// Sends watched segments. Returns false when the report failed, so the caller can keep them for the next one.
  Future<bool> report({
    required List<WatchedSegment> segments,
    required int positionSeconds,
    int? durationSeconds,
  }) async {
    final result = await _repository.reportVideo(
      _resourceId,
      segments: segments,
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
    );
    switch (result) {
      case ApiSuccess(:final value):
        if (!isClosed) watched.value = value.forResource(_resourceId);
        return true;
      case ApiError():
        return false;
    }
  }

  @override
  Future<void> close() {
    watched.dispose();
    return super.close();
  }
}

/// The student's progress in one lesson. Opening the lesson starts it (never completes it); marking resources or a
/// notes-only lesson done updates it from the server's answer.
class LessonProgressCubit extends Cubit<Loadable<LessonProgress>> {
  LessonProgressCubit({required LearningRepository repository, required String lessonId})
    : _repository = repository,
      _lessonId = lessonId,
      super(const Loadable.idle());

  final LearningRepository _repository;
  final String _lessonId;

  /// Records the visit and loads the progress; also used to refresh after watching a video.
  Future<void> open() async {
    emit(Loadable.loading(state.value));
    final result = await _repository.openLesson(_lessonId);
    if (!isClosed) emit(Loadable.from(result));
  }

  Future<ApiFailure?> completeResource(String resourceId) => _apply(_repository.completeResource(resourceId));

  Future<ApiFailure?> completeLesson() => _apply(_repository.completeLesson(_lessonId));

  Future<ApiFailure?> _apply(Future<ApiResult<LessonProgress>> request) async {
    final result = await request;
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess(:final value):
        emit(Loadable.loaded(value));
        return null;
      case ApiError(:final failure):
        return failure;
    }
  }
}
