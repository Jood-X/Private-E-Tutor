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
/// A teacher's question bank and topics, per course. A question is locked once an attempt includes it: editing a locked
/// question creates an edited copy and retires the original, so attempts keep the exact question they were given. The
/// copy replaces the original in draft assessments only.
/// </summary>
public sealed class QuestionBankService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IDatabaseErrors databaseErrors,
    IValidator<TopicRequest> topicValidator,
    IValidator<QuestionRequest> questionValidator)
{
    // ---- Topics

    public async Task<Result<IReadOnlyList<TopicDto>>> ListTopicsAsync(Guid courseId, CancellationToken cancellationToken)
    {
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        return await db.Topics.AsNoTracking()
            .Where(topic => topic.CourseId == courseId)
            .OrderBy(topic => topic.Name)
            .Select(topic => new TopicDto(topic.Id, topic.Name,
                db.Questions.Count(question => question.TopicId == topic.Id && question.Status == QuestionStatus.Active)))
            .ToListAsync(cancellationToken);
    }

    public async Task<Result<TopicDto>> CreateTopicAsync(Guid courseId, TopicRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await topicValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<TopicDto>.Failure(invalid);
        }

        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        var topic = new Topic { Id = Guid.NewGuid(), CourseId = courseId, Name = request.Name.Trim() };
        db.Topics.Add(topic);
        try
        {
            await db.SaveChangesAsync(cancellationToken);
        }
        catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
        {
            return Error.Conflict(ErrorCodes.Assessment.TopicExists, "This course already has a topic with that name.");
        }

        return new TopicDto(topic.Id, topic.Name, 0);
    }

    /// <summary>Renames a topic; 409 <c>assessment.topic_exists</c> when the course already uses the name.</summary>
    public async Task<Result<TopicDto>> RenameTopicAsync(Guid topicId, TopicRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await topicValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<TopicDto>.Failure(invalid);
        }

        var teacherId = currentUser.RequireUserId();
        var topic = await db.Topics.FirstOrDefaultAsync(
            item => item.Id == topicId && db.Courses.Any(course => course.Id == item.CourseId && course.TeacherId == teacherId),
            cancellationToken);
        if (topic is null)
        {
            return Error.NotFound(ErrorCodes.Assessment.TopicNotFound, "Topic not found.");
        }

        topic.Name = request.Name.Trim();
        try
        {
            await db.SaveChangesAsync(cancellationToken);
        }
        catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
        {
            return Error.Conflict(ErrorCodes.Assessment.TopicExists, "This course already has a topic with that name.");
        }

        var count = await db.Questions.CountAsync(
            question => question.TopicId == topic.Id && question.Status == QuestionStatus.Active, cancellationToken);
        return new TopicDto(topic.Id, topic.Name, count);
    }

    /// <summary>Deletes a topic; its questions stay in the bank without a topic.</summary>
    public async Task<Result<bool>> DeleteTopicAsync(Guid topicId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        var deleted = await db.Topics
            .Where(topic => topic.Id == topicId && db.Courses.Any(course => course.Id == topic.CourseId && course.TeacherId == teacherId))
            .ExecuteDeleteAsync(cancellationToken);
        return deleted == 0 ? Error.NotFound(ErrorCodes.Assessment.TopicNotFound, "Topic not found.") : true;
    }

    // ---- Questions

    public async Task<Result<PagedResult<QuestionDto>>> ListQuestionsAsync(
        Guid courseId, QuestionQuery query, PageRequest page, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(query);
        ArgumentNullException.ThrowIfNull(page);
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        var questions = db.Questions.AsNoTracking().Where(question => question.CourseId == courseId);
        if (query.Status is { } status)
        {
            questions = questions.Where(question => question.Status == status);
        }

        if (query.TopicId is { } topicId)
        {
            questions = questions.Where(question => question.TopicId == topicId);
        }

        if (query.LessonId is { } lessonId)
        {
            questions = questions.Where(question => question.LessonId == lessonId);
        }

        if (!string.IsNullOrWhiteSpace(query.Search))
        {
            var term = query.Search.Trim();
            questions = questions.Where(question => question.Stem.Contains(term));
        }

        return await Project(questions.OrderByDescending(question => question.CreatedAtUtc)).ToPagedAsync(page, cancellationToken);
    }

    public async Task<Result<QuestionDto>> GetQuestionAsync(Guid questionId, CancellationToken cancellationToken) =>
        await Project(OwnedQuestions().AsNoTracking().Where(question => question.Id == questionId)).FirstOrDefaultAsync(cancellationToken)
            is { } question
            ? question
            : QuestionNotFound();

    public async Task<Result<QuestionDto>> CreateQuestionAsync(Guid courseId, QuestionRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await ValidateAsync(courseId, request, cancellationToken) is { } problem)
        {
            return Result<QuestionDto>.Failure(problem);
        }

        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        var question = NewQuestion(courseId, request);
        db.Questions.Add(question);
        await db.SaveChangesAsync(cancellationToken);
        return await GetQuestionAsync(question.Id, cancellationToken);
    }

    /// <summary>Edits in place, or — for a locked question — creates an edited copy and retires the original.</summary>
    public async Task<Result<QuestionDto>> UpdateQuestionAsync(Guid questionId, QuestionRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        var question = await OwnedQuestions().Include(item => item.Options).FirstOrDefaultAsync(item => item.Id == questionId, cancellationToken);
        if (question is null || question.Status == QuestionStatus.Retired)
        {
            return QuestionNotFound();
        }

        if (await ValidateAsync(question.CourseId, request, cancellationToken) is { } problem)
        {
            return Result<QuestionDto>.Failure(problem);
        }

        if (!question.IsLocked)
        {
            Apply(question, request);
            db.QuestionOptions.RemoveRange(question.Options);
            question.Options = BuildOptions(question.Id, request);
            await db.SaveChangesAsync(cancellationToken);
            return await GetQuestionAsync(question.Id, cancellationToken);
        }

        var copy = NewQuestion(question.CourseId, request);
        var result = await db.ExecuteInTransactionAsync<Guid>(async ct =>
        {
            db.Questions.Add(copy);
            await db.SaveChangesAsync(ct);
            await db.Questions.Where(item => item.Id == questionId)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.Status, QuestionStatus.Retired), ct);

            // Draft assessments switch to the copy (keeping position and points); others keep the original.
            var drafts = await db.AssessmentQuestions
                .Where(item => item.QuestionId == questionId
                    && db.Assessments.Any(assessment => assessment.Id == item.AssessmentId && assessment.Status == ContentStatus.Draft))
                .ToListAsync(ct);
            db.AssessmentQuestions.RemoveRange(drafts);
            db.AssessmentQuestions.AddRange(drafts.Select(item => new AssessmentQuestion
            {
                AssessmentId = item.AssessmentId,
                QuestionId = copy.Id,
                SortOrder = item.SortOrder,
                Points = item.Points,
            }));
            await db.SaveChangesAsync(ct);
            return copy.Id;
        }, cancellationToken);
        return await GetQuestionAsync(result.Value, cancellationToken);
    }

    /// <summary>Deletes an unused question; a question in any assessment or attempt is retired instead.</summary>
    public async Task<Result<bool>> DeleteQuestionAsync(Guid questionId, CancellationToken cancellationToken)
    {
        var question = await OwnedQuestions().FirstOrDefaultAsync(item => item.Id == questionId, cancellationToken);
        if (question is null)
        {
            return QuestionNotFound();
        }

        var used = question.IsLocked || await db.AssessmentQuestions.AnyAsync(item => item.QuestionId == questionId, cancellationToken);
        if (used)
        {
            question.Status = QuestionStatus.Retired;
        }
        else
        {
            db.Questions.Remove(question);
        }

        await db.SaveChangesAsync(cancellationToken);
        return true;
    }

    // ---- Helpers

    private async Task<IReadOnlyList<Error>?> ValidateAsync(Guid courseId, QuestionRequest request, CancellationToken cancellationToken)
    {
        if (await questionValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return invalid;
        }

        if (AssessmentRules.CheckOptions(request.Type, request.Options.Count, request.Options.Count(option => option.IsCorrect)) is { } problem)
        {
            var message = problem == AssessmentRules.OptionsProblem.Count
                ? "Use 2–6 options (true/false: exactly 2)."
                : request.Type == QuestionType.MultipleChoice ? "Mark at least one correct option." : "Mark exactly one correct option.";
            return [Error.Validation(ErrorCodes.Assessment.InvalidOptions, message, "options")];
        }

        // Topic, unit and lesson (when given) must belong to the same course.
        var placementOk =
            (request.TopicId is not { } topicId || await db.Topics.AnyAsync(topic => topic.Id == topicId && topic.CourseId == courseId, cancellationToken))
            && (request.UnitId is not { } unitId || await db.Units.AnyAsync(unit => unit.Id == unitId && unit.CourseId == courseId, cancellationToken))
            && (request.LessonId is not { } lessonId || await db.Lessons.AnyAsync(
                lesson => lesson.Id == lessonId && lesson.CourseId == courseId && (request.UnitId == null || lesson.UnitId == request.UnitId),
                cancellationToken));
        return placementOk
            ? null
            : [Error.Validation(ErrorCodes.Assessment.InvalidPlacement, "Topic, unit and lesson must belong to this course.", "topicId")];
    }

    private static Question NewQuestion(Guid courseId, QuestionRequest request)
    {
        var question = new Question { Id = Guid.NewGuid(), CourseId = courseId, Stem = string.Empty };
        Apply(question, request);
        question.Options = BuildOptions(question.Id, request);
        return question;
    }

    private static void Apply(Question question, QuestionRequest request)
    {
        question.Type = request.Type;
        question.Stem = request.Stem.Trim();
        question.Explanation = string.IsNullOrWhiteSpace(request.Explanation) ? null : request.Explanation.Trim();
        question.DefaultPoints = request.DefaultPoints;
        question.Difficulty = request.Difficulty;
        question.TopicId = request.TopicId;
        question.UnitId = request.UnitId;
        question.LessonId = request.LessonId;
    }

    private static List<QuestionOption> BuildOptions(Guid questionId, QuestionRequest request) =>
        request.Options.Select((option, index) => new QuestionOption
        {
            Id = Guid.NewGuid(),
            QuestionId = questionId,
            Text = option.Text.Trim(),
            IsCorrect = option.IsCorrect,
            SortOrder = (index + 1) * ContentRules.SortOrderStep,
        }).ToList();

    internal static IQueryable<QuestionDto> Project(IQueryable<Question> questions) => questions.Select(question => new QuestionDto(
        question.Id,
        question.Type,
        question.Stem,
        question.Explanation,
        question.DefaultPoints,
        question.Difficulty,
        question.TopicId,
        question.Topic == null ? null : question.Topic.Name,
        question.UnitId,
        question.LessonId,
        question.Status,
        question.IsLocked,
        question.Options.OrderBy(option => option.SortOrder).Select(option => new OptionDto(option.Id, option.Text, option.IsCorrect)).ToList()));

    private IQueryable<Question> OwnedQuestions()
    {
        var teacherId = currentUser.RequireUserId();
        return db.Questions.Where(question => db.Courses.Any(course => course.Id == question.CourseId && course.TeacherId == teacherId));
    }

    private Task<bool> OwnsCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        return db.Courses.AnyAsync(course => course.Id == courseId && course.TeacherId == teacherId, cancellationToken);
    }

    private static Error CourseNotFound() => Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");

    private static Error QuestionNotFound() => Error.NotFound(ErrorCodes.Assessment.QuestionNotFound, "Question not found.");
}
