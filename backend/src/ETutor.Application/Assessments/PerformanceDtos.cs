using ETutor.Domain.Assessments;

namespace ETutor.Application.Assessments;

// ---- Performance by topic (D32)

/// <summary>
/// One group of questions: a topic, or (for questions without one) a unit, a lesson, or "untagged" (<see cref="Name"/> null).
/// Unanswered questions count as wrong.
/// </summary>
public sealed record PerformanceGroupDto(
    PerformanceGroupKind Kind,
    Guid? Id,
    string? Name,
    int QuestionCount,
    int CorrectCount,
    decimal PointsAwarded,
    decimal PointsPossible,
    decimal Percent,
    PerformanceLevel Level);

/// <summary>A student's results in one course, weakest group first. <see cref="Percent"/> is null before any results.</summary>
public sealed record CoursePerformanceDto(int QuestionCount, decimal? Percent, PerformanceLevel Level, IReadOnlyList<PerformanceGroupDto> Groups);

/// <summary>A group across the class: how many students have results in it and how many of them need work.</summary>
public sealed record ClassGroupDto(
    PerformanceGroupKind Kind,
    Guid? Id,
    string? Name,
    int QuestionCount,
    decimal Percent,
    PerformanceLevel Level,
    int StudentCount,
    int StudentsNeedingWork);

/// <summary>One student in the class list; <see cref="Weakest"/> is their weakest judged group.</summary>
public sealed record StudentPerformanceSummaryDto(
    Guid StudentId,
    string Name,
    int QuestionCount,
    decimal? Percent,
    PerformanceLevel Level,
    PerformanceGroupDto? Weakest);

/// <summary>The class view of one course: approved students only.</summary>
public sealed record ClassPerformanceDto(
    int StudentCount,
    int StudentsWithResults,
    int QuestionCount,
    decimal? Percent,
    PerformanceLevel Level,
    IReadOnlyList<ClassGroupDto> Groups,
    IReadOnlyList<StudentPerformanceSummaryDto> Students);

public sealed record StudentCoursePerformanceDto(Guid StudentId, string StudentName, CoursePerformanceDto Performance);
