import 'package:etutor_app/core/api/api_failure.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/core/api/paged.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/quizzes/models/quiz_models.dart';

const timeUpFailure = ApiFailure(kind: ApiFailureKind.businessRule, code: 'assessment.time_up');
const serverFailure = ApiFailure(kind: ApiFailureKind.server, code: 'server_error');

AttemptQuestion attemptQuestion(
  String id, {
  QuestionType type = QuestionType.singleChoice,
  List<String> selected = const [],
  bool? isCorrect,
  String? explanation,
  bool withKey = false,
}) => AttemptQuestion(
  questionId: id,
  type: type,
  stem: 'Question $id',
  points: 1,
  options: [
    AttemptOption(id: '$id-a', text: 'Option A', isCorrect: withKey ? true : null),
    AttemptOption(id: '$id-b', text: 'Option B', isCorrect: withKey ? false : null),
    AttemptOption(id: '$id-c', text: 'Option C', isCorrect: withKey ? false : null),
  ],
  selected: selected,
  isCorrect: isCorrect,
  explanation: explanation,
);

Attempt sampleAttempt({
  List<AttemptQuestion>? questions,
  AttemptStatus status = AttemptStatus.inProgress,
  DateTime? deadline,
  double? score,
  bool reviewAvailable = false,
  bool? passed,
}) => Attempt(
  id: 'att-1',
  assessmentId: 'quiz-1',
  title: 'Forces quiz',
  attemptNumber: 1,
  status: status,
  deadline: deadline,
  maxScore: 2,
  score: score,
  percent: score == null ? null : score / 2 * 100,
  passed: passed,
  reviewAvailable: reviewAvailable,
  questions: questions ?? [attemptQuestion('q1'), attemptQuestion('q2')],
);

const studentQuiz = StudentQuiz(
  id: 'quiz-1',
  kind: AssessmentKind.quiz,
  title: 'Forces quiz',
  instructions: '',
  questionCount: 2,
  maxPoints: 2,
  attemptsUsed: 0,
  canStart: true,
  maxAttempts: 2,
);

BankQuestion bankQuestion(String id, {bool isLocked = false}) => BankQuestion(
  id: id,
  type: QuestionType.singleChoice,
  stem: 'Bank question $id',
  defaultPoints: 1,
  isLocked: isLocked,
  options: const [
    BankOption(id: 'o1', text: 'Yes', isCorrect: true),
    BankOption(id: 'o2', text: 'No', isCorrect: false),
  ],
);

QuizDetail quizDetail({
  ContentStatus status = ContentStatus.draft,
  List<BankQuestion> questions = const [],
  bool hasAttempts = false,
}) => QuizDetail(
  id: 'quiz-1',
  courseId: 'c-1',
  settings: const QuizSettings(kind: AssessmentKind.quiz, title: 'Forces quiz'),
  status: status,
  maxPoints: questions.length.toDouble(),
  hasAttempts: hasAttempts,
  questions: [for (final question in questions) QuizQuestion(points: question.defaultPoints, question: question)],
);

/// In-memory [QuizRepository]; tests set the answers they need and read what was sent.
class FakeQuizRepository implements QuizRepository {
  ApiResult<List<StudentQuiz>> quizzesResult = const ApiSuccess([]);
  ApiResult<Attempt> startResult = ApiSuccess(sampleAttempt());
  ApiResult<Attempt>? attemptResult;
  ApiResult<Attempt> Function(String questionId, List<String> optionIds)? onAnswer;
  ApiResult<Attempt>? submitResult;
  final List<(String, List<String>)> answers = [];
  int submitCalls = 0;

  @override
  Future<ApiResult<List<StudentQuiz>>> listForCourse(String courseId) async => quizzesResult;

  @override
  Future<ApiResult<Attempt>> start(String quizId) async => startResult;

  @override
  Future<ApiResult<Attempt>> getAttempt(String attemptId) async => attemptResult ?? startResult;

  @override
  Future<ApiResult<Attempt>> answer(String attemptId, String questionId, List<String> optionIds) async {
    answers.add((questionId, optionIds));
    final custom = onAnswer;
    if (custom != null) return custom(questionId, optionIds);
    final current = (startResult as ApiSuccess<Attempt>).value;
    final question = current.questions.firstWhere((item) => item.questionId == questionId);
    return ApiSuccess(current.withQuestion(question.withSelected(optionIds)));
  }

  @override
  Future<ApiResult<Attempt>> submit(String attemptId) async {
    submitCalls++;
    return submitResult ??
        ApiSuccess(sampleAttempt(status: AttemptStatus.submitted, score: 1, reviewAvailable: true, passed: true));
  }
}

/// In-memory [TeacherQuizRepository].
class FakeTeacherQuizRepository implements TeacherQuizRepository {
  ApiResult<List<QuizSummary>> quizzesResult = const ApiSuccess([]);
  QuizDetail quiz = quizDetail();
  List<BankQuestion> bankQuestions = [bankQuestion('b1'), bankQuestion('b2')];
  ApiResult<List<QuizResult>> resultsResult = const ApiSuccess([]);
  ApiFailure? statusFailure;
  QuizSettings? createdSettings;
  final List<List<({String questionId, double? points})>> setCalls = [];
  final List<String> searches = [];
  final List<(String, QuestionDraft)> updatedQuestions = [];
  int _nextQuestion = 1;
  List<Topic> topicList = const [Topic(id: 'topic-forces', name: 'Forces')];
  final List<String> createdTopics = [];

  BankQuestion _fromDraft(String id, QuestionDraft draft) => BankQuestion(
    id: id,
    type: draft.type,
    stem: draft.stem,
    explanation: draft.explanation,
    defaultPoints: draft.points,
    isLocked: false,
    options: draft.options,
    topicId: draft.topicId,
    topicName: topicList.where((topic) => topic.id == draft.topicId).firstOrNull?.name,
    unitId: draft.unitId,
    lessonId: draft.lessonId,
    difficulty: draft.difficulty,
  );

  @override
  Future<ApiResult<List<QuizSummary>>> listQuizzes(String courseId) async => quizzesResult;

  @override
  Future<ApiResult<QuizDetail>> createQuiz(String courseId, QuizSettings settings) async {
    createdSettings = settings;
    return ApiSuccess(quiz);
  }

  @override
  Future<ApiResult<QuizDetail>> getQuiz(String quizId) async => ApiSuccess(quiz);

  @override
  Future<ApiResult<QuizDetail>> updateQuiz(String quizId, QuizSettings settings) async {
    quiz = QuizDetail(
      id: quiz.id,
      courseId: quiz.courseId,
      settings: settings,
      status: quiz.status,
      maxPoints: quiz.maxPoints,
      hasAttempts: quiz.hasAttempts,
      questions: quiz.questions,
    );
    return ApiSuccess(quiz);
  }

  @override
  Future<ApiResult<QuizDetail>> setQuestions(
    String quizId,
    List<({String questionId, double? points})> questions,
  ) async {
    setCalls.add(questions);
    final known = {for (final question in bankQuestions) question.id: question};
    final items = [
      for (final item in questions)
        QuizQuestion(points: item.points ?? known[item.questionId]!.defaultPoints, question: known[item.questionId]!),
    ];
    quiz = QuizDetail(
      id: quiz.id,
      courseId: quiz.courseId,
      settings: quiz.settings,
      status: quiz.status,
      maxPoints: items.fold(0, (sum, item) => sum + item.points),
      hasAttempts: quiz.hasAttempts,
      questions: items,
    );
    return ApiSuccess(quiz);
  }

  @override
  Future<ApiResult<QuizDetail>> changeStatus(String quizId, ContentStatus status) async {
    if (statusFailure case final failure?) return ApiError(failure);
    quiz = QuizDetail(
      id: quiz.id,
      courseId: quiz.courseId,
      settings: quiz.settings,
      status: status,
      maxPoints: quiz.maxPoints,
      hasAttempts: quiz.hasAttempts,
      questions: quiz.questions,
    );
    return ApiSuccess(quiz);
  }

  @override
  Future<ApiResult<void>> deleteQuiz(String quizId) async => const ApiSuccess(null);

  @override
  Future<ApiResult<List<QuizResult>>> results(String quizId) async => resultsResult;

  @override
  Future<ApiResult<Paged<BankQuestion>>> bank(String courseId, {String search = '', int page = 1}) async {
    searches.add(search);
    final items = bankQuestions.where((question) => question.stem.contains(search)).toList();
    return ApiSuccess(Paged(items: items, page: 1, totalPages: 1, totalCount: items.length));
  }

  @override
  Future<ApiResult<BankQuestion>> createQuestion(String courseId, QuestionDraft draft) async {
    final question = _fromDraft('new-${_nextQuestion++}', draft);
    bankQuestions = [...bankQuestions, question];
    return ApiSuccess(question);
  }

  @override
  Future<ApiResult<BankQuestion>> updateQuestion(String questionId, QuestionDraft draft) async {
    updatedQuestions.add((questionId, draft));
    final original = bankQuestions.firstWhere((question) => question.id == questionId);
    // A locked question comes back as a copy.
    final question = _fromDraft(original.isLocked ? '$questionId-copy' : questionId, draft);
    bankQuestions = [...bankQuestions.where((item) => item.id != question.id), question];
    return ApiSuccess(question);
  }

  @override
  Future<ApiResult<List<Topic>>> topics(String courseId) async => ApiSuccess(topicList);

  @override
  Future<ApiResult<Topic>> createTopic(String courseId, String name) async {
    createdTopics.add(name);
    final topic = Topic(id: 'topic-${createdTopics.length}', name: name);
    topicList = [...topicList, topic];
    return ApiSuccess(topic);
  }

  @override
  Future<ApiResult<Topic>> renameTopic(String topicId, String name) async {
    final topic = Topic(id: topicId, name: name);
    topicList = [for (final item in topicList) item.id == topicId ? topic : item];
    return ApiSuccess(topic);
  }

  final List<String> deletedTopics = [];

  @override
  Future<ApiResult<void>> deleteTopic(String topicId) async {
    deletedTopics.add(topicId);
    topicList = [...topicList.where((item) => item.id != topicId)];
    return const ApiSuccess(null);
  }
}
