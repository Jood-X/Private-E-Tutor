import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../../core/state/loadable_cubit.dart';
import '../../content/models/content_models.dart';
import '../models/quiz_models.dart';

/// The quizzes of one of the teacher's courses.
class CourseQuizListCubit extends LoadableCubit<List<QuizSummary>> {
  CourseQuizListCubit({required TeacherQuizRepository repository, required String courseId})
    : _repository = repository,
      _courseId = courseId,
      super(() => repository.listQuizzes(courseId));

  final TeacherQuizRepository _repository;
  final String _courseId;

  /// Creates a draft quiz; returns it so the screen can open its editor.
  Future<ApiResult<QuizDetail>> create(QuizSettings settings) => _repository.createQuiz(_courseId, settings);
}

/// Builds one quiz: settings, the ordered question list (while it is a draft), and its status.
class QuizEditorCubit extends Cubit<Loadable<QuizDetail>> {
  QuizEditorCubit({required TeacherQuizRepository repository, required String quizId})
    : _repository = repository,
      _quizId = quizId,
      super(const Loadable.idle());

  final TeacherQuizRepository _repository;
  final String _quizId;

  Future<void> load() async {
    emit(Loadable.loading(state.value));
    final result = await _repository.getQuiz(_quizId);
    if (!isClosed) emit(Loadable.from(result));
  }

  Future<ApiFailure?> saveSettings(QuizSettings settings) => _apply(_repository.updateQuiz(_quizId, settings));

  Future<ApiFailure?> setStatus(ContentStatus status) => _apply(_repository.changeStatus(_quizId, status));

  /// Creates the question in the course's bank and adds it at the end.
  Future<ApiFailure?> addNewQuestion(QuestionDraft draft) async {
    final quiz = state.value;
    if (quiz == null) return null;
    final created = await _repository.createQuestion(quiz.courseId, draft);
    return switch (created) {
      ApiSuccess(:final value) => _setQuestions([..._current(quiz), (questionId: value.id, points: null)]),
      ApiError(:final failure) => failure,
    };
  }

  Future<ApiFailure?> addFromBank(List<BankQuestion> questions) async {
    final quiz = state.value;
    if (quiz == null || questions.isEmpty) return null;
    return _setQuestions([
      ..._current(quiz),
      for (final question in questions) (questionId: question.id, points: null),
    ]);
  }

  /// Edits a question. A question already given to students comes back as a copy; the quiz then uses the copy.
  Future<ApiFailure?> editQuestion(String questionId, QuestionDraft draft) async {
    final quiz = state.value;
    if (quiz == null) return null;
    final updated = await _repository.updateQuestion(questionId, draft);
    switch (updated) {
      case ApiError(:final failure):
        return failure;
      case ApiSuccess(:final value):
        // Points follow the edited question's own points.
        return _setQuestions([
          for (final item in quiz.questions)
            item.question.id == questionId
                ? (questionId: value.id, points: null)
                : (questionId: item.question.id, points: item.points),
        ]);
    }
  }

  /// The course's topics, for the question form.
  Future<ApiResult<List<Topic>>> topics() async => switch (state.value) {
    final quiz? => _repository.topics(quiz.courseId),
    null => const ApiSuccess(<Topic>[]),
  };

  Future<ApiResult<Topic>> createTopic(String name) => _repository.createTopic(state.value!.courseId, name);

  /// Overrides a question's points in this quiz (null: back to the question's own points).
  Future<ApiFailure?> setPoints(String questionId, double? points) async {
    final quiz = state.value;
    if (quiz == null) return null;
    return _setQuestions([
      for (final item in _current(quiz))
        item.questionId == questionId ? (questionId: questionId, points: points) : item,
    ]);
  }

  /// Moves a question one place up ([delta] = -1) or down (+1).
  Future<ApiFailure?> shiftQuestion(String questionId, int delta) async {
    final quiz = state.value;
    if (quiz == null) return null;
    final items = _current(quiz);
    final index = items.indexWhere((item) => item.questionId == questionId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= items.length) return null;
    final moved = items.removeAt(index);
    items.insert(target, moved);
    return _setQuestions(items);
  }

  Future<ApiFailure?> removeQuestion(String questionId) async {
    final quiz = state.value;
    if (quiz == null) return null;
    return _setQuestions([..._current(quiz).where((item) => item.questionId != questionId)]);
  }

  Future<ApiFailure?> delete() async => switch (await _repository.deleteQuiz(_quizId)) {
    ApiSuccess() => null,
    ApiError(:final failure) => failure,
  };

  List<({String questionId, double? points})> _current(QuizDetail quiz) => [
    for (final item in quiz.questions) (questionId: item.question.id, points: item.points),
  ];

  Future<ApiFailure?> _setQuestions(List<({String questionId, double? points})> questions) =>
      _apply(_repository.setQuestions(_quizId, questions));

  Future<ApiFailure?> _apply(Future<ApiResult<QuizDetail>> request) async {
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

/// The course's active bank questions, searchable, for "add from bank".
class BankPickerCubit extends Cubit<Loadable<List<BankQuestion>>> {
  BankPickerCubit({required TeacherQuizRepository repository, required String courseId})
    : _repository = repository,
      _courseId = courseId,
      super(const Loadable.idle());

  final TeacherQuizRepository _repository;
  final String _courseId;
  String _search = '';

  Future<void> load([String? search]) async {
    _search = search ?? _search;
    final requested = _search;
    emit(Loadable.loading(state.value));
    final result = await _repository.bank(_courseId, search: requested);
    if (isClosed || requested != _search) return;
    emit(switch (result) {
      ApiSuccess(:final value) => Loadable.loaded(value.items),
      ApiError(:final failure) => Loadable.failed(failure),
    });
  }
}

class QuizResultsCubit extends LoadableCubit<List<QuizResult>> {
  QuizResultsCubit({required TeacherQuizRepository repository, required String quizId})
    : super(() => repository.results(quizId));
}

/// The course's question topics, with rename and delete (known limitation L21).
class TopicsCubit extends LoadableCubit<List<Topic>> {
  TopicsCubit({required TeacherQuizRepository repository, required String courseId})
    : _repository = repository,
      _courseId = courseId,
      super(() => repository.topics(courseId));

  final TeacherQuizRepository _repository;
  final String _courseId;

  Future<ApiFailure?> create(String name) => _after(_repository.createTopic(_courseId, name));

  Future<ApiFailure?> rename(String topicId, String name) => _after(_repository.renameTopic(topicId, name));

  Future<ApiFailure?> delete(String topicId) => _after(_repository.deleteTopic(topicId));

  Future<ApiFailure?> _after<T>(Future<ApiResult<T>> request) async {
    final result = await request;
    if (isClosed) return null;
    if (result case ApiError(:final failure)) return failure;
    await load();
    return null;
  }
}
