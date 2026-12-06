using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Assessments;

/// <summary>
/// Quizzes and mock exams in the teacher's own courses. The question list can change only while the assessment is a
/// draft; once published it is frozen (attempts also snapshot their questions). Settings such as the time limit or due
/// date can change at any time and apply to attempts started afterwards.
/// </summary>
public sealed class TeacherAssessmentService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IValidator<AssessmentRequest> validator,
    IValidator<AssessmentQuestionsRequest> questionsValidator)
{
    public async Task<Result<IReadOnlyList<TeacherAssessmentSummaryDto>>> ListAsync(Guid courseId, CancellationToken cancellationToken)
    {
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        return await Owned().AsNoTracking()
            .Where(assessment => assessment.CourseId == courseId)
            .OrderBy(assessment => assessment.DueAtUtc == null)
            .ThenBy(assessment => assessment.DueAtUtc)
            .ThenBy(assessment => assessment.CreatedAtUtc)
            .Select(assessment => new TeacherAssessmentSummaryDto(
                assessment.Id,
                assessment.Kind,
                assessment.Title,
                assessment.Status,
                assessment.Questions.Count,
                assessment.MaxPoints,
                assessment.DueAtUtc,
                db.Attempts.Count(attempt => attempt.AssessmentId == assessment.Id)))
            .ToListAsync(cancellationToken);
    }

    public async Task<Result<TeacherAssessmentDto>> GetAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        var assessment = await Owned().AsNoTracking()
            .Where(item => item.Id == assessmentId)
            .Select(item => new
            {
                Assessment = item,
                HasAttempts = db.Attempts.Any(attempt => attempt.AssessmentId == item.Id),
            })
            .FirstOrDefaultAsync(cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        var questions = await QuestionBankService.Project(db.Questions.AsNoTracking()
                .Where(question => db.AssessmentQuestions.Any(item => item.AssessmentId == assessmentId && item.QuestionId == question.Id)))
            .ToListAsync(cancellationToken);
        var links = await db.AssessmentQuestions.AsNoTracking()
            .Where(item => item.AssessmentId == assessmentId)
            .OrderBy(item => item.SortOrder)
            .ToListAsync(cancellationToken);
        var byId = questions.ToDictionary(question => question.Id);
        var a = assessment.Assessment;
        return new TeacherAssessmentDto(
            a.Id, a.CourseId, a.Kind, a.Title, a.Instructions, a.Status, a.UnitId, a.LessonId, a.TimeLimitMinutes, a.AvailableFromUtc,
            a.DueAtUtc, a.MaxAttempts, a.ShuffleQuestions, a.ShuffleOptions, a.ReviewPolicy, a.AttemptScoring, a.PassingPercent,
            a.MaxPoints, assessment.HasAttempts,
            links.ConvertAll(item => new AssessmentQuestionDto(item.SortOrder, item.Points, byId[item.QuestionId])));
    }

    public async Task<Result<TeacherAssessmentDto>> CreateAsync(Guid courseId, AssessmentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await ValidateAsync(courseId, request, cancellationToken) is { } problem)
        {
            return Result<TeacherAssessmentDto>.Failure(problem);
        }

        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        var assessment = new Assessment { Id = Guid.NewGuid(), CourseId = courseId, Kind = request.Kind, Title = string.Empty };
        Apply(assessment, request);
        db.Assessments.Add(assessment);
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assessment.Id, cancellationToken);
    }

    /// <summary>Changes settings (not the kind). New settings apply to attempts started afterwards.</summary>
    public async Task<Result<TeacherAssessmentDto>> UpdateAsync(Guid assessmentId, AssessmentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        var assessment = await Owned().FirstOrDefaultAsync(item => item.Id == assessmentId, cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        if (await ValidateAsync(assessment.CourseId, request, cancellationToken) is { } problem)
        {
            return Result<TeacherAssessmentDto>.Failure(problem);
        }

        Apply(assessment, request);
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assessmentId, cancellationToken);
    }

    /// <summary>Replaces the ordered question list of a draft. Points default to each question's own.</summary>
    public async Task<Result<TeacherAssessmentDto>> SetQuestionsAsync(
        Guid assessmentId, AssessmentQuestionsRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await questionsValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<TeacherAssessmentDto>.Failure(invalid);
        }

        var assessment = await Owned().Include(item => item.Questions).FirstOrDefaultAsync(item => item.Id == assessmentId, cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        if (assessment.Status != ContentStatus.Draft)
        {
            return Error.BusinessRule(ErrorCodes.Assessment.NotDraft, "Move the assessment back to draft to change its questions.");
        }

        var ids = request.Questions.Select(item => item.QuestionId).ToList();
        var points = await db.Questions
            .Where(question => ids.Contains(question.Id) && question.CourseId == assessment.CourseId && question.Status == QuestionStatus.Active)
            .ToDictionaryAsync(question => question.Id, question => question.DefaultPoints, cancellationToken);
        if (points.Count != ids.Count)
        {
            return Error.Validation(ErrorCodes.Assessment.QuestionUnavailable,
                "Every question must be an active question from this course's bank.", "questions");
        }

        assessment.Questions.Clear();
        assessment.Questions.AddRange(request.Questions.Select((item, index) => new AssessmentQuestion
        {
            AssessmentId = assessment.Id,
            QuestionId = item.QuestionId,
            SortOrder = (index + 1) * ContentRules.SortOrderStep,
            Points = item.Points ?? points[item.QuestionId],
        }));
        assessment.MaxPoints = assessment.Questions.Sum(item => item.Points);
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assessmentId, cancellationToken);
    }

    public async Task<Result<TeacherAssessmentDto>> ChangeStatusAsync(Guid assessmentId, ContentStatus status, CancellationToken cancellationToken)
    {
        var assessment = await Owned().FirstOrDefaultAsync(item => item.Id == assessmentId, cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        var questionCount = await db.AssessmentQuestions.CountAsync(item => item.AssessmentId == assessmentId, cancellationToken);
        var hasAttempts = await db.Attempts.AnyAsync(attempt => attempt.AssessmentId == assessmentId, cancellationToken);
        switch (AssessmentRules.CheckStatusChange(assessment.Status, status, questionCount, hasAttempts))
        {
            case AssessmentRules.StatusProblem.NoQuestions:
                return Error.BusinessRule(ErrorCodes.Assessment.NoQuestions, "Add at least one question before publishing.");
            case AssessmentRules.StatusProblem.HasAttempts:
                return Error.BusinessRule(ErrorCodes.Assessment.HasAttempts, "Students have attempts; archive it instead.");
            case AssessmentRules.StatusProblem.NotAllowed:
                return Error.BusinessRule(ErrorCodes.Assessment.StatusChangeNotAllowed, "That status change isn't allowed.");
        }

        assessment.Status = status;
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assessmentId, cancellationToken);
    }

    /// <summary>Deletes a draft that nobody attempted.</summary>
    public async Task<Result<bool>> DeleteAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        var assessment = await Owned().FirstOrDefaultAsync(item => item.Id == assessmentId, cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        if (assessment.Status != ContentStatus.Draft || await db.Attempts.AnyAsync(attempt => attempt.AssessmentId == assessmentId, cancellationToken))
        {
            return Error.BusinessRule(ErrorCodes.Course.OnlyDraftCanBeDeleted, "Only drafts without attempts can be deleted.");
        }

        db.Assessments.Remove(assessment);
        await db.SaveChangesAsync(cancellationToken);
        return true;
    }

    /// <summary>Each student who submitted at least once, with the score that counts.</summary>
    public async Task<Result<IReadOnlyList<AssessmentResultDto>>> ResultsAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        var assessment = await Owned().AsNoTracking()
            .Where(item => item.Id == assessmentId)
            .Select(item => new { item.AttemptScoring, item.MaxPoints, item.PassingPercent })
            .FirstOrDefaultAsync(cancellationToken);
        if (assessment is null)
        {
            return NotFound();
        }

        var attempts = await db.Attempts.AsNoTracking()
            .Where(attempt => attempt.AssessmentId == assessmentId && attempt.Status != AttemptStatus.InProgress && attempt.Score != null)
            .Select(attempt => new
            {
                attempt.StudentId,
                StudentName = db.UserProfiles.Where(user => user.Id == attempt.StudentId).Select(user => user.DisplayName).First(),
                attempt.AttemptNumber,
                Score = attempt.Score!.Value,
                attempt.MaxScore,
                attempt.SubmittedAtUtc,
            })
            .ToListAsync(cancellationToken);

        return attempts.GroupBy(attempt => (attempt.StudentId, attempt.StudentName))
            .Select(student =>
            {
                var counted = AssessmentRules.CountedScore(
                    assessment.AttemptScoring, student.Select(attempt => ((int)attempt.AttemptNumber, attempt.Score)).ToList());
                var max = student.MaxBy(attempt => attempt.AttemptNumber)!.MaxScore;
                decimal? percent = counted is { } score ? AssessmentRules.Percent(score, max) : null;
                return new AssessmentResultDto(
                    student.Key.StudentId,
                    student.Key.StudentName,
                    student.Count(),
                    counted,
                    max,
                    percent,
                    assessment.PassingPercent is { } pass && percent is { } value ? value >= pass : null,
                    student.Max(attempt => attempt.SubmittedAtUtc));
            })
            .OrderBy(result => result.StudentName, StringComparer.CurrentCulture)
            .ToList();
    }

    private async Task<IReadOnlyList<Error>?> ValidateAsync(Guid courseId, AssessmentRequest request, CancellationToken cancellationToken)
    {
        if (await validator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return invalid;
        }

        var placementOk =
            (request.UnitId is not { } unitId || await db.Units.AnyAsync(unit => unit.Id == unitId && unit.CourseId == courseId, cancellationToken))
            && (request.LessonId is not { } lessonId || await db.Lessons.AnyAsync(
                lesson => lesson.Id == lessonId && lesson.CourseId == courseId && (request.UnitId == null || lesson.UnitId == request.UnitId),
                cancellationToken));
        return placementOk
            ? null
            : [Error.Validation(ErrorCodes.Assessment.InvalidPlacement, "The unit and lesson must belong to this course.", "lessonId")];
    }

    private static void Apply(Assessment assessment, AssessmentRequest request)
    {
        assessment.Title = request.Title.Trim();
        assessment.Instructions = request.Instructions.Trim();
        assessment.UnitId = request.UnitId;
        assessment.LessonId = request.LessonId;
        assessment.TimeLimitMinutes = request.TimeLimitMinutes;
        assessment.AvailableFromUtc = request.AvailableFromUtc;
        assessment.DueAtUtc = request.DueAtUtc;
        assessment.MaxAttempts = request.MaxAttempts;
        assessment.ShuffleQuestions = request.ShuffleQuestions;
        assessment.ShuffleOptions = request.ShuffleOptions;
        assessment.ReviewPolicy = request.ReviewPolicy;
        assessment.AttemptScoring = request.AttemptScoring;
        assessment.PassingPercent = request.PassingPercent;
    }

    private IQueryable<Assessment> Owned()
    {
        var teacherId = currentUser.RequireUserId();
        // Assignments have their own service (TeacherAssignmentService).
        return db.Assessments.Where(assessment => assessment.Kind != AssessmentKind.Assignment
            && db.Courses.Any(course => course.Id == assessment.CourseId && course.TeacherId == teacherId));
    }

    private Task<bool> OwnsCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        return db.Courses.AnyAsync(course => course.Id == courseId && course.TeacherId == teacherId, cancellationToken);
    }

    private static Error CourseNotFound() => Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");

    private static Error NotFound() => Error.NotFound(ErrorCodes.Assessment.NotFound, "Assessment not found.");
}
