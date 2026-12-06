using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using FluentValidation;

namespace ETutor.Application.Assessments;

// ---- Teacher

/// <summary>Settings of an assignment. Times are UTC.</summary>
public sealed record AssignmentRequest(
    string Title,
    string Instructions,
    Guid? UnitId,
    Guid? LessonId,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    decimal MaxPoints);

public sealed record TeacherAssignmentSummaryDto(
    Guid Id,
    string Title,
    ContentStatus Status,
    decimal MaxPoints,
    DateTime? DueAtUtc,
    int SubmittedCount,
    int GradedCount);

public sealed record TeacherAssignmentDto(
    Guid Id,
    Guid CourseId,
    string Title,
    string Instructions,
    ContentStatus Status,
    Guid? UnitId,
    Guid? LessonId,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    decimal MaxPoints,
    bool HasSubmissions,
    int SubmittedCount,
    int GradedCount);

/// <summary>A handed-in submission in the teacher's list (drafts are never shown to the teacher).</summary>
public sealed record SubmissionSummaryDto(
    Guid Id,
    Guid StudentId,
    string StudentName,
    SubmissionStatus Status,
    DateTime? SubmittedAtUtc,
    bool IsLate,
    decimal? Grade,
    int FileCount);

public sealed record GradeRequest(decimal Grade, string? Feedback);

// ---- Shared

public sealed record SubmissionFileDto(Guid Id, string FileName, string ContentType, long SizeBytes);

public sealed record SubmissionDto(
    Guid Id,
    Guid AssignmentId,
    string AssignmentTitle,
    decimal MaxPoints,
    string StudentName,
    SubmissionStatus Status,
    string? BodyText,
    DateTime? SubmittedAtUtc,
    bool IsLate,
    decimal? Grade,
    string? Feedback,
    DateTime? GradedAtUtc,
    IReadOnlyList<SubmissionFileDto> Files);

// ---- Student

public sealed record StudentAssignmentSummaryDto(
    Guid Id,
    string Title,
    Guid? LessonId,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    decimal MaxPoints,
    bool AcceptsWork,
    SubmissionStatus? SubmissionStatus,
    bool IsLate,
    decimal? Grade);

public sealed record StudentAssignmentDto(
    Guid Id,
    string Title,
    string Instructions,
    Guid? LessonId,
    DateTime? AvailableFromUtc,
    DateTime? DueAtUtc,
    decimal MaxPoints,
    bool AcceptsWork,
    SubmissionDto? Submission);

public sealed record SubmissionTextRequest(string? BodyText);

/// <summary>A file the student attaches; the stream is read once and its type is checked from its bytes.</summary>
public sealed record SubmissionUpload(string FileName, long Length, Stream Content);

internal sealed class AssignmentRequestValidator : AbstractValidator<AssignmentRequest>
{
    public AssignmentRequestValidator()
    {
        RuleFor(request => request.Title).NotEmpty().MaximumLength(AssessmentLimits.TitleMax);
        RuleFor(request => request.Instructions).NotNull().MaximumLength(AssessmentLimits.InstructionsMax);
        RuleFor(request => request.MaxPoints).GreaterThan(0).LessThanOrEqualTo(AssignmentRules.MaxPoints)
            .PrecisionScale(6, 2, ignoreTrailingZeros: true);
        RuleFor(request => request.DueAtUtc).GreaterThan(request => request.AvailableFromUtc)
            .When(request => request.AvailableFromUtc is not null && request.DueAtUtc is not null)
            .WithMessage("The due date must be after the start of availability.");
    }
}

internal sealed class GradeRequestValidator : AbstractValidator<GradeRequest>
{
    public GradeRequestValidator()
    {
        RuleFor(request => request.Grade).GreaterThanOrEqualTo(0).PrecisionScale(6, 2, ignoreTrailingZeros: true);
        RuleFor(request => request.Feedback).MaximumLength(AssignmentRules.FeedbackMax);
    }
}

internal sealed class SubmissionTextRequestValidator : AbstractValidator<SubmissionTextRequest>
{
    public SubmissionTextRequestValidator() => RuleFor(request => request.BodyText).MaximumLength(AssignmentRules.BodyMax);
}
