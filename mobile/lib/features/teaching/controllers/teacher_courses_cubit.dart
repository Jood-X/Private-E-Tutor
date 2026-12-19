import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../assignments/models/assignment_models.dart' show PickedFile;
import '../../content/models/content_models.dart';
import '../models/teaching_models.dart';

/// "My courses" list.
class TeacherCoursesCubit extends Cubit<Loadable<List<TeacherCourseSummary>>> {
  TeacherCoursesCubit(this._repository) : super(const Loadable.idle());

  final TeachingRepository _repository;

  Future<void> load() async {
    emit(Loadable.loading(state.value));
    final result = await _repository.listCourses();
    if (!isClosed) emit(Loadable.from(result));
  }
}

/// Editor for one course's outline. Every change returns the refreshed outline from the server.
/// Actions return the failure (or null) so the view can show it without losing the current outline.
class CourseEditorCubit extends Cubit<Loadable<TeacherCourse>> {
  CourseEditorCubit({required TeachingRepository repository, required String courseId})
    : _repository = repository,
      _courseId = courseId,
      super(const Loadable.idle());

  final TeachingRepository _repository;
  final String _courseId;

  Future<void> load() async {
    emit(Loadable.loading(state.value));
    final result = await _repository.getCourse(_courseId);
    if (!isClosed) emit(Loadable.from(result));
  }

  Future<ApiFailure?> setCourseStatus(ContentStatus status) =>
      _apply(_repository.changeCourseStatus(_courseId, status));

  Future<ApiFailure?> addUnit(String title) => _apply(_repository.addUnit(_courseId, title));

  Future<ApiFailure?> setUnitStatus(String unitId, ContentStatus status) =>
      _apply(_repository.changeUnitStatus(unitId, status));

  Future<ApiFailure?> deleteUnit(String unitId) => _apply(_repository.deleteUnit(unitId));

  Future<ApiFailure?> addLesson(String unitId, String title) => _apply(_repository.addLesson(unitId, title));

  Future<ApiFailure?> setLessonStatus(String lessonId, ContentStatus status) =>
      _apply(_repository.changeLessonStatus(lessonId, status));

  Future<ApiFailure?> deleteLesson(String lessonId) => _apply(_repository.deleteLesson(lessonId));

  Future<ApiFailure?> updateDetails(CourseDetailsEdit edit) => _apply(_repository.updateCourse(_courseId, edit));

  Future<ApiFailure?> updateUnit(String unitId, {required String title, required String description}) =>
      _apply(_repository.updateUnit(unitId, title: title, description: description));

  /// Moves a unit one place up ([delta] = -1) or down (+1).
  Future<ApiFailure?> shiftUnit(String unitId, int delta) {
    final units = state.value?.units ?? const <TeacherUnit>[];
    final index = units.indexWhere((unit) => unit.id == unitId);
    return _apply(_repository.moveUnit(unitId, index + delta));
  }

  /// Moves a lesson one place up or down within its unit.
  Future<ApiFailure?> shiftLesson(String lessonId, int delta) {
    for (final unit in state.value?.units ?? const <TeacherUnit>[]) {
      final index = unit.lessons.indexWhere((lesson) => lesson.id == lessonId);
      if (index >= 0) return _apply(_repository.moveLesson(lessonId, index + delta));
    }
    return Future.value();
  }

  Future<ApiFailure?> _apply(Future<ApiResult<TeacherCourse>> request) async {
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

/// Editor for one lesson: text fields and resources.
class LessonEditorCubit extends Cubit<Loadable<LessonDetail>> {
  LessonEditorCubit({required TeachingRepository repository, required String lessonId})
    : _repository = repository,
      _lessonId = lessonId,
      super(const Loadable.idle());

  final TeachingRepository _repository;
  final String _lessonId;

  Future<void> load() async {
    emit(Loadable.loading(state.value));
    final result = await _repository.getLesson(_lessonId);
    if (!isClosed) emit(Loadable.from(result));
  }

  Future<ApiFailure?> save(LessonEdit edit) => _apply(_repository.updateLesson(_lessonId, edit));

  Future<ApiFailure?> addLink({required String title, required String url}) =>
      _apply(_repository.addLink(_lessonId, title: title, url: url));

  Future<ApiFailure?> addVideo({required String url, String? title}) =>
      _apply(_repository.addVideo(_lessonId, url: url, title: title));

  Future<ApiFailure?> deleteResource(String resourceId) => _apply(_repository.deleteResource(resourceId));

  Future<ApiFailure?> addDocument({
    required String title,
    required bool isRequired,
    required PickedFile file,
    void Function(double progress)? onProgress,
  }) => _apply(
    _repository.addDocument(_lessonId, title: title, isRequired: isRequired, file: file, onProgress: onProgress),
  );

  /// Moves a resource one place up ([delta] = -1) or down (+1).
  Future<ApiFailure?> shiftResource(String resourceId, int delta) {
    final resources = state.value?.resources ?? const <LessonResource>[];
    final index = resources.indexWhere((resource) => resource.id == resourceId);
    return _apply(_repository.moveResource(resourceId, index + delta));
  }

  Future<ApiResult<Uint8List>> download(String resourceId) => _repository.downloadDocument(resourceId);

  Future<ApiFailure?> _apply(Future<ApiResult<LessonDetail>> request) async {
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
