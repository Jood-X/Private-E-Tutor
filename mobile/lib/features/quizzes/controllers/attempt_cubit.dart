import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../../core/state/loadable_cubit.dart';
import '../models/quiz_models.dart';

/// The quizzes of one course, with the student's attempts and scores.
class CourseQuizzesCubit extends LoadableCubit<List<StudentQuiz>> {
  CourseQuizzesCubit({required QuizRepository repository, required String courseId})
    : super(() => repository.listForCourse(courseId));
}

class AttemptState extends Equatable {
  const AttemptState({
    this.attempt = const Loadable.idle(),
    this.current = 0,
    this.saving = const {},
    this.submitting = false,
  });

  final Loadable<Attempt> attempt;

  /// Index of the question on screen.
  final int current;

  /// Questions whose answer is being saved.
  final Set<String> saving;
  final bool submitting;

  AttemptState copyWith({Loadable<Attempt>? attempt, int? current, Set<String>? saving, bool? submitting}) =>
      AttemptState(
        attempt: attempt ?? this.attempt,
        current: current ?? this.current,
        saving: saving ?? this.saving,
        submitting: submitting ?? this.submitting,
      );

  @override
  List<Object?> get props => [attempt, current, saving, submitting];
}

/// One attempt at a quiz. Choices show immediately and are saved in the background; a failed save restores the previous
/// choice. When time runs out the server has already submitted the attempt, so the cubit reloads it to show the result.
class AttemptCubit extends Cubit<AttemptState> {
  AttemptCubit({required QuizRepository repository, required String quizId})
    : _repository = repository,
      _quizId = quizId,
      super(const AttemptState());

  final QuizRepository _repository;
  final String _quizId;

  /// Starts the attempt, or resumes the open one.
  Future<void> start() async {
    emit(state.copyWith(attempt: Loadable.loading(state.attempt.value)));
    final result = await _repository.start(_quizId);
    if (!isClosed) emit(state.copyWith(attempt: Loadable.from(result)));
  }

  /// Re-reads the attempt (e.g. when the timer reaches zero, the server submits it).
  Future<void> refresh() async {
    final attempt = state.attempt.value;
    if (attempt == null) return;
    final result = await _repository.getAttempt(attempt.id);
    if (!isClosed && result is ApiSuccess<Attempt>) emit(state.copyWith(attempt: Loadable.loaded(result.value)));
  }

  void goTo(int index) {
    final count = state.attempt.value?.questions.length ?? 0;
    if (index >= 0 && index < count) emit(state.copyWith(current: index));
  }

  /// Single choice and true/false replace the choice; multiple choice toggles it.
  Future<ApiFailure?> choose(String questionId, String optionId) async {
    final attempt = state.attempt.value;
    if (attempt == null || attempt.isSubmitted) return null;
    final question = attempt.questions.firstWhere((item) => item.questionId == questionId);
    final selected =
        question.type == QuestionType.multipleChoice
            ? (question.selected.contains(optionId)
                ? [...question.selected.where((id) => id != optionId)]
                : [...question.selected, optionId])
            : [optionId];

    emit(
      state.copyWith(
        attempt: Loadable.loaded(attempt.withQuestion(question.withSelected(selected))),
        saving: {...state.saving, questionId},
      ),
    );
    final result = await _repository.answer(attempt.id, questionId, selected);
    if (isClosed) return null;
    final saving = {...state.saving}..remove(questionId);
    switch (result) {
      case ApiSuccess(:final value):
        // Keep choices made meanwhile on other questions; take this question from the server.
        final current = state.attempt.value ?? attempt;
        final saved = value.questions.firstWhere((item) => item.questionId == questionId);
        emit(state.copyWith(attempt: Loadable.loaded(current.withQuestion(saved)), saving: saving));
        return null;
      case ApiError(:final failure):
        if (failure.code == 'assessment.time_up') {
          emit(state.copyWith(saving: saving));
          await refresh();
          return failure;
        }

        final current = state.attempt.value ?? attempt;
        emit(state.copyWith(attempt: Loadable.loaded(current.withQuestion(question)), saving: saving));
        return failure;
    }
  }

  Future<ApiFailure?> submit() async {
    final attempt = state.attempt.value;
    if (attempt == null || state.submitting) return null;
    emit(state.copyWith(submitting: true));
    final result = await _repository.submit(attempt.id);
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess(:final value):
        emit(state.copyWith(attempt: Loadable.loaded(value), submitting: false, current: 0));
        return null;
      case ApiError(:final failure):
        emit(state.copyWith(submitting: false));
        return failure;
    }
  }
}
