import 'package:equatable/equatable.dart';

import '../../../core/api/api_result.dart';
import '../../../core/api/paged.dart';
import '../../content/models/content_models.dart';

String _pascal(String name) => '${name[0].toUpperCase()}${name.substring(1)}';

T _byName<T extends Enum>(List<T> values, String? name, T fallback) =>
    values.where((value) => _pascal(value.name) == name).firstOrNull ?? fallback;

DateTime? _utc(Object? value) => switch (value) {
  final String text => DateTime.parse(text.endsWith('Z') ? text : '${text}Z'),
  _ => null,
};

double _number(Object? value) => (value as num? ?? 0).toDouble();

double? _numberOrNull(Object? value) => (value as num?)?.toDouble();

enum QuestionType {
  singleChoice,
  multipleChoice,
  trueFalse;

  static QuestionType fromName(String? name) => _byName(values, name, singleChoice);

  String get apiName => _pascal(name);
}

enum AssessmentKind {
  quiz,
  exam,
  assignment;

  static AssessmentKind fromName(String? name) => _byName(values, name, quiz);

  String get apiName => _pascal(name);
}

enum ReviewPolicy {
  afterSubmit,
  afterDueDate,
  never;

  static ReviewPolicy fromName(String? name) => _byName(values, name, afterSubmit);

  String get apiName => _pascal(name);
}

enum AttemptStatus {
  inProgress,
  submitted,
  autoSubmitted;

  static AttemptStatus fromName(String? name) => _byName(values, name, inProgress);
}

/// "12.5" → "12.5", "3.0" → "3": points without trailing zeros.
String formatPoints(double points) =>
    points == points.roundToDouble() ? points.toStringAsFixed(0) : points.toStringAsFixed(points * 10 % 1 == 0 ? 1 : 2);

// ---- Student

class StudentQuiz extends Equatable {
  const StudentQuiz({
    required this.id,
    required this.kind,
    required this.title,
    required this.instructions,
    required this.questionCount,
    required this.maxPoints,
    required this.attemptsUsed,
    required this.canStart,
    this.timeLimitMinutes,
    this.dueAt,
    this.maxAttempts,
    this.passingPercent,
    this.countedScore,
    this.inProgressAttemptId,
  });

  factory StudentQuiz.fromJson(Map<String, dynamic> json) => StudentQuiz(
    id: json['id'] as String,
    kind: AssessmentKind.fromName(json['kind'] as String?),
    title: json['title'] as String,
    instructions: json['instructions'] as String? ?? '',
    questionCount: json['questionCount'] as int,
    maxPoints: _number(json['maxPoints']),
    attemptsUsed: json['attemptsUsed'] as int,
    canStart: json['canStart'] as bool,
    timeLimitMinutes: json['timeLimitMinutes'] as int?,
    dueAt: _utc(json['dueAtUtc']),
    maxAttempts: json['maxAttempts'] as int?,
    passingPercent: _numberOrNull(json['passingPercent']),
    countedScore: _numberOrNull(json['countedScore']),
    inProgressAttemptId: json['inProgressAttemptId'] as String?,
  );

  final String id;
  final AssessmentKind kind;
  final String title;
  final String instructions;
  final int questionCount;
  final double maxPoints;
  final int attemptsUsed;
  final bool canStart;
  final int? timeLimitMinutes;
  final DateTime? dueAt;
  final int? maxAttempts;
  final double? passingPercent;
  final double? countedScore;
  final String? inProgressAttemptId;

  int? get attemptsLeft => maxAttempts == null ? null : (maxAttempts! - attemptsUsed).clamp(0, maxAttempts!);

  @override
  List<Object?> get props => [id, attemptsUsed, canStart, countedScore, inProgressAttemptId, title];
}

class AttemptOption extends Equatable {
  const AttemptOption({required this.id, required this.text, this.isCorrect});

  factory AttemptOption.fromJson(Map<String, dynamic> json) =>
      AttemptOption(id: json['id'] as String, text: json['text'] as String, isCorrect: json['isCorrect'] as bool?);

  final String id;
  final String text;

  /// Present only when review is allowed.
  final bool? isCorrect;

  @override
  List<Object?> get props => [id, text, isCorrect];
}

class AttemptQuestion extends Equatable {
  const AttemptQuestion({
    required this.questionId,
    required this.type,
    required this.stem,
    required this.points,
    required this.options,
    required this.selected,
    this.isCorrect,
    this.pointsAwarded,
    this.explanation,
  });

  factory AttemptQuestion.fromJson(Map<String, dynamic> json) => AttemptQuestion(
    questionId: json['questionId'] as String,
    type: QuestionType.fromName(json['type'] as String?),
    stem: json['stem'] as String,
    points: _number(json['points']),
    options: (json['options'] as List<Object?>)
        .cast<Map<String, dynamic>>()
        .map(AttemptOption.fromJson)
        .toList(growable: false),
    selected: (json['selectedOptionIds'] as List<Object?>).cast<String>().toList(growable: false),
    isCorrect: json['isCorrect'] as bool?,
    pointsAwarded: _numberOrNull(json['pointsAwarded']),
    explanation: json['explanation'] as String?,
  );

  final String questionId;
  final QuestionType type;
  final String stem;
  final double points;
  final List<AttemptOption> options;
  final List<String> selected;
  final bool? isCorrect;
  final double? pointsAwarded;
  final String? explanation;

  bool get isAnswered => selected.isNotEmpty;

  AttemptQuestion withSelected(List<String> value) => AttemptQuestion(
    questionId: questionId,
    type: type,
    stem: stem,
    points: points,
    options: options,
    selected: value,
    isCorrect: isCorrect,
    pointsAwarded: pointsAwarded,
    explanation: explanation,
  );

  @override
  List<Object?> get props => [questionId, selected, isCorrect, pointsAwarded, explanation, options];
}

class Attempt extends Equatable {
  const Attempt({
    required this.id,
    required this.assessmentId,
    required this.title,
    required this.attemptNumber,
    required this.status,
    required this.maxScore,
    required this.reviewAvailable,
    required this.questions,
    this.deadline,
    this.score,
    this.percent,
    this.passed,
  });

  factory Attempt.fromJson(Map<String, dynamic> json) => Attempt(
    id: json['id'] as String,
    assessmentId: json['assessmentId'] as String,
    title: json['title'] as String,
    attemptNumber: json['attemptNumber'] as int,
    status: AttemptStatus.fromName(json['status'] as String?),
    deadline: _utc(json['deadlineAtUtc']),
    maxScore: _number(json['maxScore']),
    score: _numberOrNull(json['score']),
    percent: _numberOrNull(json['percent']),
    passed: json['passed'] as bool?,
    reviewAvailable: json['reviewAvailable'] as bool,
    questions: (json['questions'] as List<Object?>)
        .cast<Map<String, dynamic>>()
        .map(AttemptQuestion.fromJson)
        .toList(growable: false),
  );

  final String id;
  final String assessmentId;
  final String title;
  final int attemptNumber;
  final AttemptStatus status;
  final DateTime? deadline;
  final double maxScore;
  final double? score;
  final double? percent;
  final bool? passed;
  final bool reviewAvailable;
  final List<AttemptQuestion> questions;

  bool get isSubmitted => status != AttemptStatus.inProgress;

  int get answeredCount => questions.where((question) => question.isAnswered).length;

  Attempt withQuestion(AttemptQuestion question) => Attempt(
    id: id,
    assessmentId: assessmentId,
    title: title,
    attemptNumber: attemptNumber,
    status: status,
    deadline: deadline,
    maxScore: maxScore,
    score: score,
    percent: percent,
    passed: passed,
    reviewAvailable: reviewAvailable,
    questions: [for (final item in questions) item.questionId == question.questionId ? question : item],
  );

  @override
  List<Object?> get props => [id, status, score, questions, reviewAvailable];
}

/// Model-layer boundary for students taking quizzes.
abstract interface class QuizRepository {
  Future<ApiResult<List<StudentQuiz>>> listForCourse(String courseId);

  /// Starts an attempt or resumes the open one.
  Future<ApiResult<Attempt>> start(String quizId);

  /// Reads an attempt (the server submits it if time ran out).
  Future<ApiResult<Attempt>> getAttempt(String attemptId);

  Future<ApiResult<Attempt>> answer(String attemptId, String questionId, List<String> optionIds);

  Future<ApiResult<Attempt>> submit(String attemptId);
}

// ---- Teacher

class BankOption extends Equatable {
  const BankOption({required this.text, required this.isCorrect, this.id});

  factory BankOption.fromJson(Map<String, dynamic> json) =>
      BankOption(id: json['id'] as String?, text: json['text'] as String, isCorrect: json['isCorrect'] as bool);

  final String? id;
  final String text;
  final bool isCorrect;

  Map<String, Object> toJson() => {'text': text.trim(), 'isCorrect': isCorrect};

  @override
  List<Object?> get props => [id, text, isCorrect];
}

/// A question in the course's bank (with the answer key; teacher only).
class BankQuestion extends Equatable {
  const BankQuestion({
    required this.id,
    required this.type,
    required this.stem,
    required this.defaultPoints,
    required this.options,
    required this.isLocked,
    this.explanation,
    this.topicId,
    this.topicName,
    this.unitId,
    this.lessonId,
    this.difficulty = 'Medium',
  });

  factory BankQuestion.fromJson(Map<String, dynamic> json) => BankQuestion(
    id: json['id'] as String,
    type: QuestionType.fromName(json['type'] as String?),
    stem: json['stem'] as String,
    explanation: json['explanation'] as String?,
    defaultPoints: _number(json['defaultPoints']),
    isLocked: json['isLocked'] as bool,
    topicId: json['topicId'] as String?,
    topicName: json['topicName'] as String?,
    unitId: json['unitId'] as String?,
    lessonId: json['lessonId'] as String?,
    difficulty: json['difficulty'] as String? ?? 'Medium',
    options: (json['options'] as List<Object?>)
        .cast<Map<String, dynamic>>()
        .map(BankOption.fromJson)
        .toList(growable: false),
  );

  final String id;
  final QuestionType type;
  final String stem;
  final String? explanation;
  final double defaultPoints;
  final List<BankOption> options;
  final bool isLocked;
  final String? topicId;
  final String? topicName;

  /// Kept as they are when the question is edited (the app doesn't edit them yet).
  final String? unitId;
  final String? lessonId;
  final String difficulty;

  @override
  List<Object?> get props => [
    id,
    type,
    stem,
    explanation,
    defaultPoints,
    options,
    isLocked,
    topicId,
    topicName,
    unitId,
    lessonId,
    difficulty,
  ];
}

/// A teacher-defined tag for questions in one course; results are grouped by it (performance by topic).
class Topic extends Equatable {
  const Topic({required this.id, required this.name, this.questionCount = 0});

  factory Topic.fromJson(Map<String, dynamic> json) =>
      Topic(id: json['id'] as String, name: json['name'] as String, questionCount: json['questionCount'] as int? ?? 0);

  final String id;
  final String name;

  /// Active questions in the bank with this topic.
  final int questionCount;

  @override
  List<Object?> get props => [id, name, questionCount];
}

/// Which attempt counts when several are allowed.
enum AttemptScoring {
  highest('Highest'),
  latest('Latest');

  const AttemptScoring(this.apiName);

  final String apiName;

  static AttemptScoring fromName(String? name) => name == 'Latest' ? latest : highest;
}

/// A lesson a quiz can belong to (shown as "Unit · Lesson").
class LessonOption extends Equatable {
  const LessonOption({required this.id, required this.unitId, required this.title, required this.unitTitle});

  final String id;
  final String unitId;
  final String title;
  final String unitTitle;

  @override
  List<Object?> get props => [id, unitId, title, unitTitle];
}

/// What the teacher fills in to create or edit a question.
class QuestionDraft {
  const QuestionDraft({
    required this.type,
    required this.stem,
    required this.points,
    required this.options,
    this.explanation,
    this.topicId,
    this.unitId,
    this.lessonId,
    this.difficulty = 'Medium',
  });

  final QuestionType type;
  final String stem;
  final String? explanation;
  final double points;
  final List<BankOption> options;
  final String? topicId;
  final String? unitId;
  final String? lessonId;
  final String difficulty;

  Map<String, Object?> toJson() => {
    'type': type.apiName,
    'stem': stem.trim(),
    'explanation': (explanation?.trim().isEmpty ?? true) ? null : explanation!.trim(),
    'defaultPoints': points,
    'difficulty': difficulty,
    'topicId': topicId,
    'unitId': unitId,
    'lessonId': lessonId,
    'options': [for (final option in options) option.toJson()],
  };
}

class QuizSummary extends Equatable {
  const QuizSummary({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    required this.questionCount,
    required this.maxPoints,
    required this.attemptCount,
  });

  factory QuizSummary.fromJson(Map<String, dynamic> json) => QuizSummary(
    id: json['id'] as String,
    kind: AssessmentKind.fromName(json['kind'] as String?),
    title: json['title'] as String,
    status: ContentStatus.fromName(json['status'] as String),
    questionCount: json['questionCount'] as int,
    maxPoints: _number(json['maxPoints']),
    attemptCount: json['attemptCount'] as int,
  );

  final String id;
  final AssessmentKind kind;
  final String title;
  final ContentStatus status;
  final int questionCount;
  final double maxPoints;
  final int attemptCount;

  @override
  List<Object?> get props => [id, kind, title, status, questionCount, maxPoints, attemptCount];
}

/// Quiz settings as the teacher edits them.
class QuizSettings extends Equatable {
  const QuizSettings({
    required this.kind,
    required this.title,
    this.instructions = '',
    this.timeLimitMinutes,
    this.maxAttempts,
    this.passingPercent,
    this.reviewPolicy = ReviewPolicy.afterSubmit,
    this.shuffleQuestions = false,
    this.shuffleOptions = true,
    this.unitId,
    this.lessonId,
    this.availableFrom,
    this.dueAt,
    this.attemptScoring = AttemptScoring.highest,
  });

  factory QuizSettings.fromJson(Map<String, dynamic> json) => QuizSettings(
    kind: AssessmentKind.fromName(json['kind'] as String?),
    title: json['title'] as String,
    instructions: json['instructions'] as String? ?? '',
    timeLimitMinutes: json['timeLimitMinutes'] as int?,
    maxAttempts: json['maxAttempts'] as int?,
    passingPercent: _numberOrNull(json['passingPercent']),
    reviewPolicy: ReviewPolicy.fromName(json['reviewPolicy'] as String?),
    shuffleQuestions: json['shuffleQuestions'] as bool? ?? false,
    shuffleOptions: json['shuffleOptions'] as bool? ?? true,
    unitId: json['unitId'] as String?,
    lessonId: json['lessonId'] as String?,
    availableFrom: _utc(json['availableFromUtc']),
    dueAt: _utc(json['dueAtUtc']),
    attemptScoring: AttemptScoring.fromName(json['attemptScoring'] as String?),
  );

  final AssessmentKind kind;
  final String title;
  final String instructions;
  final int? timeLimitMinutes;
  final int? maxAttempts;
  final double? passingPercent;
  final ReviewPolicy reviewPolicy;
  final bool shuffleQuestions;
  final bool shuffleOptions;

  /// The lesson (and its unit) this quiz belongs to; it then counts toward finishing the lesson (D36).
  final String? unitId;
  final String? lessonId;

  /// When students can start (UTC); null means as soon as it is published.
  final DateTime? availableFrom;

  /// After this (UTC) no new attempts can start.
  final DateTime? dueAt;
  final AttemptScoring attemptScoring;

  Map<String, Object?> toJson() => {
    'kind': kind.apiName,
    'title': title.trim(),
    'instructions': instructions.trim(),
    'unitId': unitId,
    'lessonId': lessonId,
    'timeLimitMinutes': timeLimitMinutes,
    'availableFromUtc': availableFrom?.toUtc().toIso8601String(),
    'dueAtUtc': dueAt?.toUtc().toIso8601String(),
    'maxAttempts': maxAttempts,
    'shuffleQuestions': shuffleQuestions,
    'shuffleOptions': shuffleOptions,
    'reviewPolicy': reviewPolicy.apiName,
    'attemptScoring': attemptScoring.apiName,
    'passingPercent': passingPercent,
  };

  @override
  List<Object?> get props => [
    kind,
    title,
    instructions,
    timeLimitMinutes,
    maxAttempts,
    passingPercent,
    reviewPolicy,
    shuffleQuestions,
    shuffleOptions,
    unitId,
    lessonId,
    availableFrom,
    dueAt,
    attemptScoring,
  ];
}

class QuizQuestion extends Equatable {
  const QuizQuestion({required this.points, required this.question});

  final double points;
  final BankQuestion question;

  @override
  List<Object?> get props => [points, question];
}

class QuizDetail extends Equatable {
  const QuizDetail({
    required this.id,
    required this.courseId,
    required this.settings,
    required this.status,
    required this.maxPoints,
    required this.hasAttempts,
    required this.questions,
  });

  factory QuizDetail.fromJson(Map<String, dynamic> json) => QuizDetail(
    id: json['id'] as String,
    courseId: json['courseId'] as String,
    settings: QuizSettings.fromJson(json),
    status: ContentStatus.fromName(json['status'] as String),
    maxPoints: _number(json['maxPoints']),
    hasAttempts: json['hasAttempts'] as bool,
    questions: (json['questions'] as List<Object?>)
        .cast<Map<String, dynamic>>()
        .map(
          (item) => QuizQuestion(
            points: _number(item['points']),
            question: BankQuestion.fromJson(item['question'] as Map<String, dynamic>),
          ),
        )
        .toList(growable: false),
  );

  final String id;
  final String courseId;
  final QuizSettings settings;
  final ContentStatus status;
  final double maxPoints;
  final bool hasAttempts;
  final List<QuizQuestion> questions;

  bool get isDraft => status == ContentStatus.draft;

  @override
  List<Object?> get props => [id, settings, status, maxPoints, hasAttempts, questions];
}

class QuizResult extends Equatable {
  const QuizResult({
    required this.studentName,
    required this.submittedAttempts,
    required this.maxPoints,
    this.countedScore,
    this.percent,
    this.passed,
  });

  factory QuizResult.fromJson(Map<String, dynamic> json) => QuizResult(
    studentName: json['studentName'] as String,
    submittedAttempts: json['submittedAttempts'] as int,
    maxPoints: _number(json['maxPoints']),
    countedScore: _numberOrNull(json['countedScore']),
    percent: _numberOrNull(json['percent']),
    passed: json['passed'] as bool?,
  );

  final String studentName;
  final int submittedAttempts;
  final double maxPoints;
  final double? countedScore;
  final double? percent;
  final bool? passed;

  @override
  List<Object?> get props => [studentName, submittedAttempts, maxPoints, countedScore, percent, passed];
}

/// Model-layer boundary for teachers building quizzes.
abstract interface class TeacherQuizRepository {
  Future<ApiResult<List<QuizSummary>>> listQuizzes(String courseId);

  Future<ApiResult<QuizDetail>> createQuiz(String courseId, QuizSettings settings);

  Future<ApiResult<QuizDetail>> getQuiz(String quizId);

  Future<ApiResult<QuizDetail>> updateQuiz(String quizId, QuizSettings settings);

  /// Replaces the ordered question list (drafts only); points default to each question's own.
  Future<ApiResult<QuizDetail>> setQuestions(String quizId, List<({String questionId, double? points})> questions);

  Future<ApiResult<QuizDetail>> changeStatus(String quizId, ContentStatus status);

  Future<ApiResult<void>> deleteQuiz(String quizId);

  Future<ApiResult<List<QuizResult>>> results(String quizId);

  Future<ApiResult<Paged<BankQuestion>>> bank(String courseId, {String search = '', int page = 1});

  Future<ApiResult<BankQuestion>> createQuestion(String courseId, QuestionDraft draft);

  /// Edits a question; a locked one comes back as a new copy (different ID).
  Future<ApiResult<BankQuestion>> updateQuestion(String questionId, QuestionDraft draft);

  Future<ApiResult<List<Topic>>> topics(String courseId);

  /// Adds a topic; 409 `assessment.topic_exists` when the name is taken.
  Future<ApiResult<Topic>> createTopic(String courseId, String name);

  /// 409 `assessment.topic_exists` when the course already has a topic with that name.
  Future<ApiResult<Topic>> renameTopic(String topicId, String name);

  /// The topic's questions stay in the bank without a topic.
  Future<ApiResult<void>> deleteTopic(String topicId);
}
