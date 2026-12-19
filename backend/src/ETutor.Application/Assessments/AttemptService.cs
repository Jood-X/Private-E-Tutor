using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Application.Progress;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Assessments;

/// <summary>
/// Students taking quizzes and mock exams. Starting freezes the questions, their order and points (and locks the questions);
/// answers are saved one by one and refused after the deadline (+ grace); submitting scores on the server. An attempt whose
/// time ran out is submitted automatically the next time it is read. The answer key and per-question results are shown only
/// when the review policy allows; the total score is shown after submitting.
/// </summary>
public sealed class AttemptService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IDatabaseErrors databaseErrors,
    ActivityRecorder activity,
    Progress.LessonCompletion completion,
    IValidator<AnswerRequest> answerValidator)
{
    public async Task<Result<IReadOnlyList<StudentAssessmentDto>>> ListForCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        if (!await db.Enrollments.AnyAsync(
                e => e.CourseId == courseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved, cancellationToken))
        {
            return Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");
        }

        var now = clock.UtcNow;
        var rows = await Visible()
            .Where(assessment => assessment.CourseId == courseId)
            .OrderBy(assessment => assessment.DueAtUtc == null)
            .ThenBy(assessment => assessment.DueAtUtc)
            .ThenBy(assessment => assessment.CreatedAtUtc)
            .Select(assessment => new
            {
                assessment.Id,
                assessment.Kind,
                assessment.Title,
                assessment.Instructions,
                assessment.LessonId,
                assessment.TimeLimitMinutes,
                assessment.AvailableFromUtc,
                assessment.DueAtUtc,
                assessment.MaxAttempts,
                assessment.AttemptScoring,
                QuestionCount = assessment.Questions.Count,
                assessment.MaxPoints,
                assessment.PassingPercent,
                Attempts = db.Attempts.Where(attempt => attempt.AssessmentId == assessment.Id && attempt.StudentId == studentId)
                    .Select(attempt => new { attempt.Id, attempt.AttemptNumber, attempt.Status, attempt.Score, attempt.DeadlineAtUtc })
                    .ToList(),
            })
            .ToListAsync(cancellationToken);

        return rows.ConvertAll(row =>
        {
            var open = row.Attempts.FirstOrDefault(attempt => attempt.Status == AttemptStatus.InProgress && !AssessmentRules.IsExpired(now, attempt.DeadlineAtUtc));
            var counted = AssessmentRules.CountedScore(row.AttemptScoring, row.Attempts
                .Where(attempt => attempt.Status != AttemptStatus.InProgress && attempt.Score != null)
                .Select(attempt => ((int)attempt.AttemptNumber, attempt.Score!.Value)).ToList());
            var canStart = open is not null || (AssessmentRules.IsOpen(now, row.AvailableFromUtc, row.DueAtUtc)
                && AssessmentRules.HasAttemptsLeft(row.Attempts.Count(attempt => attempt.Status != AttemptStatus.InProgress), row.MaxAttempts));
            return new StudentAssessmentDto(
                row.Id, row.Kind, row.Title, row.Instructions, row.LessonId, row.TimeLimitMinutes, row.AvailableFromUtc, row.DueAtUtc,
                row.MaxAttempts, row.QuestionCount, row.MaxPoints, row.PassingPercent, row.Attempts.Count, counted, canStart, open?.Id);
        });
    }

    /// <summary>Starts an attempt, or resumes the open one (tapping "start" twice never creates two).</summary>
    public async Task<Result<AttemptDto>> StartAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        try
        {
            return await StartOnceAsync(assessmentId, cancellationToken);
        }
        catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
        {
            // A parallel start won the race; the filtered unique index guarantees one open attempt. Resume it.
            return await StartOnceAsync(assessmentId, cancellationToken);
        }
    }

    public async Task<Result<IReadOnlyList<AttemptSummaryDto>>> ListMineAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        if (!await Visible(includeArchived: true).AnyAsync(assessment => assessment.Id == assessmentId, cancellationToken))
        {
            return AssessmentNotFound();
        }

        var studentId = currentUser.RequireUserId();
        return await db.Attempts.AsNoTracking()
            .Where(attempt => attempt.AssessmentId == assessmentId && attempt.StudentId == studentId)
            .OrderByDescending(attempt => attempt.AttemptNumber)
            .Select(attempt => new AttemptSummaryDto(
                attempt.Id, attempt.AttemptNumber, attempt.Status, attempt.StartedAtUtc, attempt.SubmittedAtUtc, attempt.Score, attempt.MaxScore))
            .ToListAsync(cancellationToken);
    }

    /// <summary>The attempt as the student sees it; an attempt whose time ran out is submitted first.</summary>
    public async Task<Result<AttemptDto>> GetAsync(Guid attemptId, CancellationToken cancellationToken)
    {
        if (await MineAsync(attemptId, cancellationToken) is not { } attempt)
        {
            return AttemptNotFound();
        }

        await CloseIfExpiredAsync(attempt, cancellationToken);
        return await ToDtoAsync(attempt.Id, cancellationToken);
    }

    public async Task<Result<AttemptDto>> AnswerAsync(Guid attemptId, Guid questionId, AnswerRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await answerValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<AttemptDto>.Failure(invalid);
        }

        if (await MineAsync(attemptId, cancellationToken) is not { } attempt)
        {
            return AttemptNotFound();
        }

        if (await CloseIfExpiredAsync(attempt, cancellationToken))
        {
            return Error.BusinessRule(ErrorCodes.Assessment.TimeUp, "Time is up; your answers were submitted.");
        }

        if (attempt.Status != AttemptStatus.InProgress)
        {
            return Error.BusinessRule(ErrorCodes.Assessment.AttemptClosed, "This attempt has been submitted.");
        }

        var question = await db.AttemptQuestions.AsNoTracking()
            .Where(item => item.AttemptId == attemptId && item.QuestionId == questionId)
            .Select(item => new { item.Question!.Type, OptionIds = item.Question.Options.Select(option => option.Id).ToList() })
            .FirstOrDefaultAsync(cancellationToken);
        if (question is null)
        {
            return Error.NotFound(ErrorCodes.Assessment.QuestionNotFound, "Question not found in this attempt.");
        }

        if (!AssessmentRules.IsValidSelectionCount(question.Type, request.OptionIds.Count) || request.OptionIds.Except(question.OptionIds).Any())
        {
            return Error.Validation(ErrorCodes.Assessment.InvalidAnswer, "Choose options of this question only (one, unless several are allowed).", "optionIds");
        }

        var answer = await db.AttemptAnswers.Include(item => item.SelectedOptions)
            .FirstOrDefaultAsync(item => item.AttemptId == attemptId && item.QuestionId == questionId, cancellationToken);
        if (answer is null)
        {
            answer = new AttemptAnswer { AttemptId = attemptId, QuestionId = questionId };
            db.AttemptAnswers.Add(answer);
        }

        answer.AnsweredAtUtc = clock.UtcNow;
        answer.SelectedOptions.Clear();
        answer.SelectedOptions.AddRange(request.OptionIds.Select(optionId =>
            new AttemptAnswerOption { AttemptId = attemptId, QuestionId = questionId, OptionId = optionId }));
        await db.SaveChangesAsync(cancellationToken);
        return await ToDtoAsync(attemptId, cancellationToken);
    }

    /// <summary>Scores and closes the attempt. Submitting again just returns the result.</summary>
    public async Task<Result<AttemptDto>> SubmitAsync(Guid attemptId, CancellationToken cancellationToken)
    {
        if (await MineAsync(attemptId, cancellationToken) is not { } attempt)
        {
            return AttemptNotFound();
        }

        if (attempt.Status == AttemptStatus.InProgress)
        {
            await db.ExecuteInTransactionAsync<bool>(async ct =>
            {
                var tracked = await db.Attempts.FirstAsync(item => item.Id == attemptId, ct);
                var status = AssessmentRules.IsExpired(clock.UtcNow, tracked.DeadlineAtUtc) ? AttemptStatus.AutoSubmitted : AttemptStatus.Submitted;
                await ScoreAsync(tracked, status, ct);
                await activity.RecordAsync(tracked.EnrollmentId, ct, attemptsSubmitted: 1);
                await db.SaveChangesAsync(ct);
                await CompleteLessonIfDoneAsync(tracked, ct);
                return true;
            }, cancellationToken);
        }

        return await ToDtoAsync(attemptId, cancellationToken);
    }

    // ---- Internals

    private async Task<Result<AttemptDto>> StartOnceAsync(Guid assessmentId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        var assessment = await Visible().AsNoTracking().FirstOrDefaultAsync(item => item.Id == assessmentId, cancellationToken);
        if (assessment is null)
        {
            return AssessmentNotFound();
        }

        var open = await db.Attempts.FirstOrDefaultAsync(
            attempt => attempt.AssessmentId == assessmentId && attempt.StudentId == studentId && attempt.Status == AttemptStatus.InProgress,
            cancellationToken);
        if (open is not null && !await CloseIfExpiredAsync(open, cancellationToken))
        {
            return await ToDtoAsync(open.Id, cancellationToken);
        }

        var now = clock.UtcNow;
        if (!AssessmentRules.IsOpen(now, assessment.AvailableFromUtc, assessment.DueAtUtc))
        {
            return Error.BusinessRule(ErrorCodes.Assessment.NotOpen, "This assessment isn't open right now.");
        }

        var used = await db.Attempts.CountAsync(attempt => attempt.AssessmentId == assessmentId && attempt.StudentId == studentId, cancellationToken);
        if (!AssessmentRules.HasAttemptsLeft(used, assessment.MaxAttempts))
        {
            return Error.BusinessRule(ErrorCodes.Assessment.NoAttemptsLeft, "You have used all your attempts.");
        }

        var enrollmentId = await db.Enrollments
            .Where(e => e.CourseId == assessment.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved)
            .Select(e => e.Id).FirstAsync(cancellationToken);
        var questions = await db.AssessmentQuestions.AsNoTracking()
            .Where(item => item.AssessmentId == assessmentId)
            .OrderBy(item => item.SortOrder)
            .ToListAsync(cancellationToken);

        var attempt = new Attempt
        {
            Id = Guid.NewGuid(),
            AssessmentId = assessmentId,
            EnrollmentId = enrollmentId,
            StudentId = studentId,
            AttemptNumber = (short)(used + 1),
            StartedAtUtc = now,
            DeadlineAtUtc = AssessmentRules.Deadline(now, assessment.TimeLimitMinutes, assessment.DueAtUtc),
            MaxScore = questions.Sum(item => item.Points),
        };
        var order = assessment.ShuffleQuestions ? AssessmentRules.Shuffle(attempt.Id, assessmentId, questions.Count) : [.. Enumerable.Range(0, questions.Count)];
        attempt.Questions.AddRange(order.Select((index, position) => new AttemptQuestion
        {
            AttemptId = attempt.Id,
            QuestionId = questions[index].QuestionId,
            SortOrder = position,
            Points = questions[index].Points,
        }));

        await db.ExecuteInTransactionAsync<bool>(async ct =>
        {
            db.Attempts.Add(attempt);
            await db.SaveChangesAsync(ct);
            // From now on these questions are what students were given: edits create copies.
            var ids = questions.Select(item => item.QuestionId).ToList();
            await db.Questions.Where(question => ids.Contains(question.Id) && !question.IsLocked)
                .ExecuteUpdateAsync(setters => setters.SetProperty(question => question.IsLocked, true), ct);
            return true;
        }, cancellationToken);
        return await ToDtoAsync(attempt.Id, cancellationToken);
    }

    /// <summary>Submits an attempt whose time ran out. Returns true when it did.</summary>
    private async Task<bool> CloseIfExpiredAsync(Attempt attempt, CancellationToken cancellationToken)
    {
        if (attempt.Status != AttemptStatus.InProgress || !AssessmentRules.IsExpired(clock.UtcNow, attempt.DeadlineAtUtc))
        {
            return false;
        }

        await ScoreAsync(attempt, AttemptStatus.AutoSubmitted, cancellationToken);
        await db.SaveChangesAsync(cancellationToken);
        await CompleteLessonIfDoneAsync(attempt, cancellationToken);
        return true;
    }

    /// <summary>A quiz attached to a lesson counts toward that lesson's completion (D36).</summary>
    private async Task CompleteLessonIfDoneAsync(Attempt attempt, CancellationToken cancellationToken)
    {
        var lessonId = await db.Assessments.Where(item => item.Id == attempt.AssessmentId)
            .Select(item => item.LessonId).FirstOrDefaultAsync(cancellationToken);
        if (lessonId is { } lesson && await completion.RecheckAsync(attempt.EnrollmentId, lesson, cancellationToken))
        {
            await db.SaveChangesAsync(cancellationToken);
        }
    }

    /// <summary>Server-side scoring: each question all-or-nothing; unanswered questions score zero.</summary>
    private async Task ScoreAsync(Attempt attempt, AttemptStatus status, CancellationToken cancellationToken)
    {
        var questions = await db.AttemptQuestions.AsNoTracking()
            .Where(item => item.AttemptId == attempt.Id)
            .Select(item => new
            {
                item.QuestionId,
                item.Points,
                Correct = item.Question!.Options.Where(option => option.IsCorrect).Select(option => option.Id).ToList(),
            })
            .ToListAsync(cancellationToken);
        var answers = await db.AttemptAnswers.Include(answer => answer.SelectedOptions)
            .Where(answer => answer.AttemptId == attempt.Id)
            .ToDictionaryAsync(answer => answer.QuestionId, cancellationToken);

        var total = 0m;
        foreach (var question in questions)
        {
            if (!answers.TryGetValue(question.QuestionId, out var answer))
            {
                continue;
            }

            var (isCorrect, points) = AssessmentRules.Score(
                question.Correct, answer.SelectedOptions.Select(option => option.OptionId).ToList(), question.Points);
            answer.IsCorrect = isCorrect;
            answer.PointsAwarded = points;
            total += points;
        }

        attempt.Score = total;
        attempt.Status = status;
        attempt.SubmittedAtUtc = clock.UtcNow;
    }

    private async Task<AttemptDto> ToDtoAsync(Guid attemptId, CancellationToken cancellationToken)
    {
        var attempt = await db.Attempts.AsNoTracking()
            .Where(item => item.Id == attemptId)
            .Select(item => new
            {
                item.Id,
                item.AssessmentId,
                item.Assessment!.Title,
                item.Assessment.ShuffleOptions,
                item.Assessment.ReviewPolicy,
                item.Assessment.DueAtUtc,
                item.Assessment.PassingPercent,
                item.AttemptNumber,
                item.Status,
                item.StartedAtUtc,
                item.DeadlineAtUtc,
                item.SubmittedAtUtc,
                item.MaxScore,
                item.Score,
            })
            .FirstAsync(cancellationToken);
        var questions = await db.AttemptQuestions.AsNoTracking()
            .Where(item => item.AttemptId == attemptId)
            .OrderBy(item => item.SortOrder)
            .Select(item => new
            {
                item.QuestionId,
                item.Question!.Type,
                item.Question.Stem,
                item.Question.Explanation,
                item.Points,
                Options = item.Question.Options.OrderBy(option => option.SortOrder)
                    .Select(option => new { option.Id, option.Text, option.IsCorrect }).ToList(),
            })
            .ToListAsync(cancellationToken);
        var answers = await db.AttemptAnswers.AsNoTracking()
            .Where(answer => answer.AttemptId == attemptId)
            .Select(answer => new
            {
                answer.QuestionId,
                answer.IsCorrect,
                answer.PointsAwarded,
                Selected = answer.SelectedOptions.Select(option => option.OptionId).ToList(),
            })
            .ToDictionaryAsync(answer => answer.QuestionId, cancellationToken);

        var submitted = attempt.Status != AttemptStatus.InProgress;
        var review = AssessmentRules.CanReview(attempt.ReviewPolicy, submitted, clock.UtcNow, attempt.DueAtUtc);
        decimal? percent = submitted && attempt.Score is { } score ? AssessmentRules.Percent(score, attempt.MaxScore) : null;
        return new AttemptDto(
            attempt.Id,
            attempt.AssessmentId,
            attempt.Title,
            attempt.AttemptNumber,
            attempt.Status,
            attempt.StartedAtUtc,
            attempt.DeadlineAtUtc,
            attempt.SubmittedAtUtc,
            attempt.MaxScore,
            submitted ? attempt.Score : null,
            percent,
            percent is { } value && attempt.PassingPercent is { } pass ? value >= pass : null,
            review,
            questions.ConvertAll(question =>
            {
                var options = question.Options;
                if (attempt.ShuffleOptions)
                {
                    var order = AssessmentRules.Shuffle(attempt.Id, question.QuestionId, options.Count);
                    options = [.. order.Select(index => question.Options[index])];
                }

                answers.TryGetValue(question.QuestionId, out var answer);
                return new AttemptQuestionDto(
                    question.QuestionId,
                    question.Type,
                    question.Stem,
                    question.Points,
                    options.ConvertAll(option => new AttemptOptionDto(option.Id, option.Text, review ? option.IsCorrect : null)),
                    answer?.Selected ?? [],
                    review ? answer?.IsCorrect ?? false : null,
                    review ? answer?.PointsAwarded ?? 0m : null,
                    review ? question.Explanation : null);
            }));
    }

    /// <summary>
    /// Published quizzes and exams of courses where the student is approved. Archived ones stay readable (past attempts
    /// and results) but can't be started or listed.
    /// </summary>
    private IQueryable<Assessment> Visible(bool includeArchived = false)
    {
        var studentId = currentUser.RequireUserId();
        return db.Assessments.Where(assessment =>
            (assessment.Status == ContentStatus.Published || (includeArchived && assessment.Status == ContentStatus.Archived))
            && assessment.Kind != AssessmentKind.Assignment
            && assessment.Course!.Status != ContentStatus.Draft
            && db.Enrollments.Any(e => e.CourseId == assessment.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved));
    }

    /// <summary>The student's own attempt, while they can still see the assessment.</summary>
    private async Task<Attempt?> MineAsync(Guid attemptId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        var visible = Visible(includeArchived: true);
        return await db.Attempts.FirstOrDefaultAsync(
            attempt => attempt.Id == attemptId && attempt.StudentId == studentId && visible.Any(assessment => assessment.Id == attempt.AssessmentId),
            cancellationToken);
    }

    private static Error AssessmentNotFound() => Error.NotFound(ErrorCodes.Assessment.NotFound, "Assessment not found.");

    private static Error AttemptNotFound() => Error.NotFound(ErrorCodes.Assessment.AttemptNotFound, "Attempt not found.");
}
