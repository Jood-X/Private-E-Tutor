using ETutor.Domain.Assessments;
using ETutor.Domain.Content;

namespace ETutor.Application.Assessments;

// ---- Teacher: topics and the question bank

public sealed record TopicRequest(string Name);

public sealed record TopicDto(Guid Id, string Name, int QuestionCount);

public sealed record OptionRequest(string Text, bool IsCorrect);

public sealed record QuestionRequest(
    QuestionType Type,
    string Stem,
    string? Explanation,
    decimal DefaultPoints,
    Difficulty Difficulty,
    Guid? TopicId,
    Guid? UnitId,
    Guid? LessonId,
    IReadOnlyList<OptionRequest> Options);

/// <summary>Bank filter. By default only active questions are listed.</summary>
public sealed record QuestionQuery(Guid? TopicId = null, Guid? LessonId = null, QuestionStatus? Status = QuestionStatus.Active, string? Search = null);

public sealed record OptionDto(Guid Id, string Text, bool IsCorrect);

/// <summary>A question as its teacher sees it (with the answer key).</summary>
public sealed record QuestionDto(
    Guid Id,
    QuestionType Type,
    string Stem,
    string? Explanation,
    decimal DefaultPoints,
    Difficulty Difficulty,
    Guid? TopicId,
    string? TopicName,
    Guid? UnitId,
    Guid? LessonId,
    QuestionStatus Status,
    bool IsLocked,
    IReadOnlyList<OptionDto> Options);

// ---- Teacher: assessments

/// <summary>Settings of a quiz or mock exam. Times are UTC.</summary>
public sealed record AssessmentRequest(
    AssessmentKind Kind,
    string Title,
    string Instructions,
    Guid? UnitId,
    Guid? LessonId,
    short? TimeLimitMinutes,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    byte? MaxAttempts,
    bool ShuffleQuestions,
    bool ShuffleOptions,
    ReviewPolicy ReviewPolicy,
    AttemptScoring AttemptScoring,
    decimal? PassingPercent);

/// <summary>One question in an assessment; points default to the question's own.</summary>
public sealed record AssessmentQuestionRequest(Guid QuestionId, decimal? Points);

/// <summary>The full, ordered question list of a draft assessment.</summary>
public sealed record AssessmentQuestionsRequest(IReadOnlyList<AssessmentQuestionRequest> Questions);

public sealed record TeacherAssessmentSummaryDto(
    Guid Id,
    AssessmentKind Kind,
    string Title,
    ContentStatus Status,
    int QuestionCount,
    decimal MaxPoints,
    DateTime? DueAtUtc,
    int AttemptCount);

public sealed record AssessmentQuestionDto(int SortOrder, decimal Points, QuestionDto Question);

public sealed record TeacherAssessmentDto(
    Guid Id,
    Guid CourseId,
    AssessmentKind Kind,
    string Title,
    string Instructions,
    ContentStatus Status,
    Guid? UnitId,
    Guid? LessonId,
    short? TimeLimitMinutes,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    byte? MaxAttempts,
    bool ShuffleQuestions,
    bool ShuffleOptions,
    ReviewPolicy ReviewPolicy,
    AttemptScoring AttemptScoring,
    decimal? PassingPercent,
    decimal MaxPoints,
    bool HasAttempts,
    IReadOnlyList<AssessmentQuestionDto> Questions);

/// <summary>One student's standing in an assessment (the counted score follows the attempt-scoring rule).</summary>
public sealed record AssessmentResultDto(
    Guid StudentId,
    string StudentName,
    int SubmittedAttempts,
    decimal? CountedScore,
    decimal MaxPoints,
    decimal? Percent,
    bool? Passed,
    DateTime? LastSubmittedAtUtc);

// ---- Student

public sealed record StudentAssessmentDto(
    Guid Id,
    AssessmentKind Kind,
    string Title,
    string Instructions,
    Guid? LessonId,
    short? TimeLimitMinutes,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    byte? MaxAttempts,
    int QuestionCount,
    decimal MaxPoints,
    decimal? PassingPercent,
    int AttemptsUsed,
    decimal? CountedScore,
    bool CanStart,
    Guid? InProgressAttemptId);

public sealed record AnswerRequest(IReadOnlyList<Guid> OptionIds);

/// <summary>An option as the student sees it. <c>IsCorrect</c> only appears when review is allowed.</summary>
public sealed record AttemptOptionDto(Guid Id, string Text, bool? IsCorrect);

/// <summary>
/// A question in an attempt, in the attempt's order. The answer key (<c>IsCorrect</c>, <c>Explanation</c>) is present
/// only when the review policy allows it; <c>PointsAwarded</c> after submitting.
/// </summary>
public sealed record AttemptQuestionDto(
    Guid QuestionId,
    QuestionType Type,
    string Stem,
    decimal Points,
    IReadOnlyList<AttemptOptionDto> Options,
    IReadOnlyList<Guid> SelectedOptionIds,
    bool? IsCorrect,
    decimal? PointsAwarded,
    string? Explanation);

public sealed record AttemptDto(
    Guid Id,
    Guid AssessmentId,
    string Title,
    short AttemptNumber,
    AttemptStatus Status,
    DateTime StartedAtUtc,
    DateTime? DeadlineAtUtc,
    DateTime? SubmittedAtUtc,
    decimal MaxScore,
    decimal? Score,
    decimal? Percent,
    bool? Passed,
    bool ReviewAvailable,
    IReadOnlyList<AttemptQuestionDto> Questions);

public sealed record AttemptSummaryDto(
    Guid Id,
    short AttemptNumber,
    AttemptStatus Status,
    DateTime StartedAtUtc,
    DateTime? SubmittedAtUtc,
    decimal? Score,
    decimal MaxScore);
