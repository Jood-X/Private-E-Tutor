import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../../../core/api/paged.dart';
import '../../content/models/content_models.dart';
import '../models/quiz_models.dart';

/// [QuizRepository] backed by `/api/v1/learning/*`.
class QuizApiRepository implements QuizRepository {
  QuizApiRepository(this._client);

  static const _base = '/api/v1/learning';

  final ApiClient _client;

  static Attempt _attempt(Object? data) => Attempt.fromJson(data! as Map<String, dynamic>);

  @override
  Future<ApiResult<List<StudentQuiz>>> listForCourse(String courseId) => _client.get(
    '$_base/courses/$courseId/assessments',
    (data) => (data! as List<Object?>).cast<Map<String, dynamic>>().map(StudentQuiz.fromJson).toList(growable: false),
  );

  @override
  Future<ApiResult<Attempt>> start(String quizId) =>
      _client.post('$_base/assessments/$quizId/attempts', null, _attempt);

  @override
  Future<ApiResult<Attempt>> getAttempt(String attemptId) => _client.get('$_base/attempts/$attemptId', _attempt);

  @override
  Future<ApiResult<Attempt>> answer(String attemptId, String questionId, List<String> optionIds) =>
      _client.put('$_base/attempts/$attemptId/answers/$questionId', {'optionIds': optionIds}, _attempt);

  @override
  Future<ApiResult<Attempt>> submit(String attemptId) =>
      _client.post('$_base/attempts/$attemptId/submit', null, _attempt);
}

/// [TeacherQuizRepository] backed by `/api/v1/teacher/*`.
class TeacherQuizApiRepository implements TeacherQuizRepository {
  TeacherQuizApiRepository(this._client);

  static const _base = '/api/v1/teacher';

  final ApiClient _client;

  static QuizDetail _quiz(Object? data) => QuizDetail.fromJson(data! as Map<String, dynamic>);

  static BankQuestion _question(Object? data) => BankQuestion.fromJson(data! as Map<String, dynamic>);

  @override
  Future<ApiResult<List<QuizSummary>>> listQuizzes(String courseId) => _client.get(
    '$_base/courses/$courseId/assessments',
    (data) => (data! as List<Object?>).cast<Map<String, dynamic>>().map(QuizSummary.fromJson).toList(growable: false),
  );

  @override
  Future<ApiResult<QuizDetail>> createQuiz(String courseId, QuizSettings settings) =>
      _client.post('$_base/courses/$courseId/assessments', settings.toJson(), _quiz);

  @override
  Future<ApiResult<QuizDetail>> getQuiz(String quizId) => _client.get('$_base/assessments/$quizId', _quiz);

  @override
  Future<ApiResult<QuizDetail>> updateQuiz(String quizId, QuizSettings settings) =>
      _client.put('$_base/assessments/$quizId', settings.toJson(), _quiz);

  @override
  Future<ApiResult<QuizDetail>> setQuestions(String quizId, List<({String questionId, double? points})> questions) =>
      _client.put('$_base/assessments/$quizId/questions', {
        'questions': [
          for (final item in questions) {'questionId': item.questionId, 'points': item.points},
        ],
      }, _quiz);

  @override
  Future<ApiResult<QuizDetail>> changeStatus(String quizId, ContentStatus status) =>
      _client.put('$_base/assessments/$quizId/status', {'status': status.apiName}, _quiz);

  @override
  Future<ApiResult<void>> deleteQuiz(String quizId) => _client.delete('$_base/assessments/$quizId', (_) {});

  @override
  Future<ApiResult<List<QuizResult>>> results(String quizId) => _client.get(
    '$_base/assessments/$quizId/results',
    (data) => (data! as List<Object?>).cast<Map<String, dynamic>>().map(QuizResult.fromJson).toList(growable: false),
  );

  @override
  Future<ApiResult<Paged<BankQuestion>>> bank(String courseId, {String search = '', int page = 1}) => _client.get(
    '$_base/courses/$courseId/questions',
    (data) => Paged.decode(data, BankQuestion.fromJson),
    query: {if (search.trim().isNotEmpty) 'search': search.trim(), 'page': page},
  );

  @override
  Future<ApiResult<BankQuestion>> createQuestion(String courseId, QuestionDraft draft) =>
      _client.post('$_base/courses/$courseId/questions', draft.toJson(), _question);

  @override
  Future<ApiResult<BankQuestion>> updateQuestion(String questionId, QuestionDraft draft) =>
      _client.put('$_base/questions/$questionId', draft.toJson(), _question);

  @override
  Future<ApiResult<List<Topic>>> topics(String courseId) => _client.get(
    '$_base/courses/$courseId/topics',
    (data) => (data! as List<Object?>).cast<Map<String, dynamic>>().map(Topic.fromJson).toList(growable: false),
  );

  @override
  Future<ApiResult<Topic>> createTopic(String courseId, String name) => _client.post(
    '$_base/courses/$courseId/topics',
    {'name': name.trim()},
    (data) => Topic.fromJson(data! as Map<String, dynamic>),
  );

  @override
  Future<ApiResult<Topic>> renameTopic(String topicId, String name) => _client.put('$_base/topics/$topicId', {
    'name': name.trim(),
  }, (data) => Topic.fromJson(data! as Map<String, dynamic>));

  @override
  Future<ApiResult<void>> deleteTopic(String topicId) async => switch (await _client.delete(
    '$_base/topics/$topicId',
    (_) => true,
  )) {
    ApiSuccess() => const ApiSuccess(null),
    ApiError(:final failure) => ApiError(failure),
  };
}
