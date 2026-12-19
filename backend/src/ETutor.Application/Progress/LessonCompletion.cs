using ETutor.Application.Abstractions;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Progress;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Progress;

/// <summary>A quiz or exam attached to a lesson, and whether it counts as done for the student.</summary>
public sealed record LessonQuizProgressDto(Guid AssessmentId, AssessmentKind Kind, string Title, decimal? PassingPercent, bool Done);

/// <summary>
/// What a lesson needs before it completes (decision D36): every required resource done, and every published quiz or
/// exam attached to the lesson submitted (passed, when it has a pass mark). A lesson with neither completes when
/// the student marks it done.
/// </summary>
public sealed class LessonCompletion(IAppDbContext db, IClock clock, ActivityRecorder activity)
{
    public Task<List<LessonQuizProgressDto>> QuizzesAsync(Guid enrollmentId, Guid lessonId, CancellationToken cancellationToken) =>
        db.Assessments.AsNoTracking()
            .Where(assessment => assessment.LessonId == lessonId
                                 && assessment.Status == ContentStatus.Published
                                 && assessment.Kind != AssessmentKind.Assignment)
            .OrderBy(assessment => assessment.CreatedAtUtc)
            .Select(assessment => new LessonQuizProgressDto(
                assessment.Id,
                assessment.Kind,
                assessment.Title,
                assessment.PassingPercent,
                db.Attempts.Any(attempt => attempt.AssessmentId == assessment.Id
                                           && attempt.EnrollmentId == enrollmentId
                                           && attempt.Status != AttemptStatus.InProgress
                                           && (assessment.PassingPercent == null
                                               || attempt.MaxScore == 0
                                               || attempt.Score * 100 >= assessment.PassingPercent * attempt.MaxScore))))
            .ToListAsync(cancellationToken);

    /// <summary>True when the lesson has required resources or attached quizzes (so it can't simply be marked done).</summary>
    public async Task<bool> HasRequirementsAsync(Guid lessonId, CancellationToken cancellationToken) =>
        await db.LessonResources.AnyAsync(resource => resource.LessonId == lessonId && resource.IsRequired, cancellationToken)
        || await db.Assessments.AnyAsync(assessment => assessment.LessonId == lessonId
                                                       && assessment.Status == ContentStatus.Published
                                                       && assessment.Kind != AssessmentKind.Assignment, cancellationToken);

    /// <summary>
    /// Completes the lesson when everything it requires is done. Call after saving the change that may finish it.
    /// Returns true when the lesson completed now. The caller saves. With <paramref name="recordActivity"/> false the
    /// caller records the completed lesson in today's activity itself.
    /// </summary>
    public async Task<bool> RecheckAsync(
        Guid enrollmentId, Guid lessonId, CancellationToken cancellationToken, bool recordActivity = true)
    {
        var progress = await db.LessonProgress.FirstOrDefaultAsync(
            item => item.EnrollmentId == enrollmentId && item.LessonId == lessonId, cancellationToken);
        if (progress?.Status == LessonProgressStatus.Completed)
        {
            return false;
        }

        var required = await db.LessonResources
            .Where(resource => resource.LessonId == lessonId && resource.IsRequired)
            .Select(resource => db.ResourceProgress.Any(item => item.ResourceId == resource.Id
                                                                && item.EnrollmentId == enrollmentId
                                                                && item.CompletedAtUtc != null))
            .ToListAsync(cancellationToken);
        var quizzes = await QuizzesAsync(enrollmentId, lessonId, cancellationToken);
        var total = required.Count + quizzes.Count;
        var done = required.Count(item => item) + quizzes.Count(quiz => quiz.Done);
        if (total == 0 || !ProgressPolicy.IsLessonComplete(total, done, markedDone: false))
        {
            return false;
        }

        if (progress is null)
        {
            progress = new LessonProgress { EnrollmentId = enrollmentId, LessonId = lessonId, FirstOpenedAtUtc = clock.UtcNow };
            db.LessonProgress.Add(progress);
        }

        progress.Status = LessonProgressStatus.Completed;
        progress.CompletedAtUtc = clock.UtcNow;
        progress.LastActivityAtUtc = clock.UtcNow;
        if (recordActivity)
        {
            await activity.RecordAsync(enrollmentId, cancellationToken, lessonsCompleted: 1);
        }

        return true;
    }
}
