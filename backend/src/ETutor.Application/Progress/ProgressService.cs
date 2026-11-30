using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Application.Learning;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Progress;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Progress;

/// <summary>A stretch of the video the student actually watched (seconds from the start).</summary>
public sealed record WatchedSegment(int FromSeconds, int ToSeconds);

/// <summary>
/// A batched report from the player: segments watched since the last report, where playback is now, and the
/// video's duration as the player knows it (used only when the provider didn't report one).
/// </summary>
public sealed record VideoProgressReport(IReadOnlyList<WatchedSegment> Segments, int PositionSeconds, int? DurationSeconds);

public sealed record ResourceProgressDto(Guid ResourceId, decimal CoveragePercent, int PositionSeconds, bool IsCompleted);

/// <summary>The student's progress in one lesson. <c>Status</c> is null until the lesson is opened.</summary>
public sealed record LessonProgressDto(
    Guid LessonId,
    LessonProgressStatus? Status,
    DateTime? CompletedAtUtc,
    IReadOnlyList<ResourceProgressDto> Resources);

internal sealed class VideoProgressReportValidator : AbstractValidator<VideoProgressReport>
{
    /// <summary>Reports come every few seconds; a single one never needs more than this.</summary>
    public const int MaxSegments = 20;

    /// <summary>Most watch time one report may claim (a 10-minute offline backlog).</summary>
    public const int MaxSecondsPerReport = 600;

    public VideoProgressReportValidator()
    {
        RuleFor(report => report.Segments).NotNull().Must(segments => segments.Count <= MaxSegments)
            .WithMessage($"At most {MaxSegments} segments per report.");
        RuleForEach(report => report.Segments).Must(segment => segment.FromSeconds >= 0 && segment.ToSeconds > segment.FromSeconds)
            .WithMessage("Each segment must start at or after 0 and end after it starts.");
        RuleFor(report => report.Segments)
            .Must(segments => segments.Sum(segment => (long)segment.ToSeconds - segment.FromSeconds) <= MaxSecondsPerReport)
            .When(report => report.Segments is not null)
            .WithMessage($"A report can cover at most {MaxSecondsPerReport} seconds of watching.");
        RuleFor(report => report.PositionSeconds).InclusiveBetween(0, ProgressPolicy.MaxDurationSeconds);
        RuleFor(report => report.DurationSeconds).InclusiveBetween(1, ProgressPolicy.MaxDurationSeconds)
            .When(report => report.DurationSeconds is not null);
    }
}

/// <summary>
/// Records a student's learning progress (database design section 9). Every write also updates the enrollment's last
/// activity and the day's activity row, in the same transaction. Progress only moves forward: a completed resource or
/// lesson stays completed even if the teacher later adds required material.
/// </summary>
public sealed class ProgressService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IDatabaseErrors databaseErrors,
    LearningService learning,
    IValidator<VideoProgressReport> reportValidator)
{
    /// <summary>The student opened the lesson: it is now in progress (never completed by opening).</summary>
    public Task<Result<LessonProgressDto>> OpenLessonAsync(Guid lessonId, CancellationToken cancellationToken) =>
        WriteAsync(async ct =>
        {
            if (await FindLessonAsync(lessonId, ct) is not { } target)
            {
                return LessonNotFound();
            }

            await EnsureLessonProgressAsync(target.EnrollmentId, lessonId, ct);
            await TouchAsync(target.EnrollmentId, activeSeconds: 0, lessonsCompleted: 0, ct);
            await db.SaveChangesAsync(ct);
            return await GetLessonProgressAsync(target.EnrollmentId, lessonId, ct);
        }, cancellationToken);

    /// <summary>Notes-only lessons (no required resources) complete when the student marks them done.</summary>
    public Task<Result<LessonProgressDto>> CompleteLessonAsync(Guid lessonId, CancellationToken cancellationToken) =>
        WriteAsync(async ct =>
        {
            if (await FindLessonAsync(lessonId, ct) is not { } target)
            {
                return LessonNotFound();
            }

            if (await db.LessonResources.AnyAsync(resource => resource.LessonId == lessonId && resource.IsRequired, ct))
            {
                return Error.BusinessRule(
                    ErrorCodes.Progress.RequiredResourcesPending, "This lesson completes when its required resources are done.");
            }

            var progress = await EnsureLessonProgressAsync(target.EnrollmentId, lessonId, ct);
            var completedNow = Complete(progress);
            await TouchAsync(target.EnrollmentId, activeSeconds: 0, lessonsCompleted: completedNow ? 1 : 0, ct);
            await db.SaveChangesAsync(ct);
            return await GetLessonProgressAsync(target.EnrollmentId, lessonId, ct);
        }, cancellationToken);

    /// <summary>Documents and links complete when the student marks them done (opening alone isn't enough).</summary>
    public Task<Result<LessonProgressDto>> CompleteResourceAsync(Guid resourceId, CancellationToken cancellationToken) =>
        WriteAsync(async ct =>
        {
            if (await FindResourceAsync(resourceId, ct) is not { } target)
            {
                return ResourceNotFound();
            }

            if (target.Type == ResourceType.Video)
            {
                return Error.BusinessRule(ErrorCodes.Progress.VideoCompletesByWatching, "Videos complete when you watch them.");
            }

            var progress = await EnsureResourceProgressAsync(target.EnrollmentId, resourceId, ct);
            progress.CompletedAtUtc ??= clock.UtcNow;
            progress.LastActivityAtUtc = clock.UtcNow;
            return await FinishResourceWriteAsync(target, activeSeconds: 0, ct);
        }, cancellationToken);

    /// <summary>Merges watched segments into the video's coverage; the video completes at 90 % unique coverage.</summary>
    public async Task<Result<LessonProgressDto>> ReportVideoAsync(
        Guid resourceId, VideoProgressReport report, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(report);
        if (await reportValidator.ValidateToErrorsAsync(report, cancellationToken) is { } invalid)
        {
            return Result<LessonProgressDto>.Failure(invalid);
        }

        return await WriteAsync(async ct =>
        {
            if (await FindResourceAsync(resourceId, ct) is not { } target)
            {
                return ResourceNotFound();
            }

            if (target.Type != ResourceType.Video)
            {
                return Error.BusinessRule(ErrorCodes.Progress.NotAVideo, "Only videos report watching progress.");
            }

            var asset = await db.VideoAssets.FirstAsync(video => video.Id == target.VideoAssetId, ct);
            if (asset.DurationSeconds is null && report.DurationSeconds is { } reported)
            {
                // Keyless lookups don't know the duration; the player does. The first report fills it in.
                asset.DurationSeconds = reported;
            }

            if (asset.DurationSeconds is not { } duration)
            {
                return Error.Validation(
                    ErrorCodes.Progress.DurationUnknown, "The video's duration is needed to record progress.", "durationSeconds");
            }

            var progress = await EnsureResourceProgressAsync(target.EnrollmentId, resourceId, ct);
            var bitmap = progress.WatchedBitmap;
            foreach (var segment in report.Segments)
            {
                bitmap = ProgressPolicy.MarkWatched(bitmap, duration, segment.FromSeconds, segment.ToSeconds);
            }

            progress.WatchedBitmap = bitmap ?? ProgressPolicy.MarkWatched(null, duration, 0, 0);
            progress.CoveragePercent = ProgressPolicy.Coverage(progress.WatchedBitmap, duration);
            progress.VideoPositionSeconds = Math.Min(report.PositionSeconds, duration);
            progress.LastActivityAtUtc = clock.UtcNow;
            if (ProgressPolicy.IsVideoComplete(progress.CoveragePercent))
            {
                progress.CompletedAtUtc ??= clock.UtcNow;
            }

            // Watch time is what the student reports watching, capped at the video's length per report.
            var watched = Math.Min(report.Segments.Sum(segment => segment.ToSeconds - segment.FromSeconds), duration);
            return await FinishResourceWriteAsync(target, watched, ct);
        }, cancellationToken);
    }

    /// <summary>Progress in one lesson for the current student (empty when not started).</summary>
    public async Task<LessonProgressDto?> GetForLessonAsync(Guid lessonId, CancellationToken cancellationToken) =>
        await FindLessonAsync(lessonId, cancellationToken) is { } target
            ? await GetLessonProgressAsync(target.EnrollmentId, lessonId, cancellationToken)
            : null;

    private async Task<Result<LessonProgressDto>> FinishResourceWriteAsync(ResourceTarget target, int activeSeconds, CancellationToken ct)
    {
        var lesson = await EnsureLessonProgressAsync(target.EnrollmentId, target.LessonId, ct);
        await db.SaveChangesAsync(ct);

        // Derive the lesson from its required resources (after saving, so this write is counted).
        var completedNow = false;
        if (lesson.Status != LessonProgressStatus.Completed)
        {
            var required = await db.LessonResources
                .Where(resource => resource.LessonId == target.LessonId && resource.IsRequired)
                .Select(resource => new
                {
                    Done = db.ResourceProgress.Any(progress => progress.ResourceId == resource.Id
                        && progress.EnrollmentId == target.EnrollmentId && progress.CompletedAtUtc != null),
                })
                .ToListAsync(ct);
            if (required.Count > 0 && ProgressPolicy.IsLessonComplete(required.Count, required.Count(item => item.Done), markedDone: false))
            {
                completedNow = Complete(lesson);
            }
        }

        await TouchAsync(target.EnrollmentId, activeSeconds, completedNow ? 1 : 0, ct);
        await db.SaveChangesAsync(ct);
        return await GetLessonProgressAsync(target.EnrollmentId, target.LessonId, ct);
    }

    private bool Complete(LessonProgress progress)
    {
        if (progress.Status == LessonProgressStatus.Completed)
        {
            return false;
        }

        progress.Status = LessonProgressStatus.Completed;
        progress.CompletedAtUtc = clock.UtcNow;
        return true;
    }

    private async Task<LessonProgress> EnsureLessonProgressAsync(Guid enrollmentId, Guid lessonId, CancellationToken ct)
    {
        var progress = await db.LessonProgress.FirstOrDefaultAsync(item => item.EnrollmentId == enrollmentId && item.LessonId == lessonId, ct);
        if (progress is null)
        {
            progress = new LessonProgress { EnrollmentId = enrollmentId, LessonId = lessonId, FirstOpenedAtUtc = clock.UtcNow };
            db.LessonProgress.Add(progress);
        }

        progress.LastActivityAtUtc = clock.UtcNow;
        return progress;
    }

    private async Task<ResourceProgress> EnsureResourceProgressAsync(Guid enrollmentId, Guid resourceId, CancellationToken ct)
    {
        var progress = await db.ResourceProgress.FirstOrDefaultAsync(item => item.EnrollmentId == enrollmentId && item.ResourceId == resourceId, ct);
        if (progress is null)
        {
            progress = new ResourceProgress { EnrollmentId = enrollmentId, ResourceId = resourceId };
            db.ResourceProgress.Add(progress);
        }

        return progress;
    }

    /// <summary>Updates the enrollment's last activity and the student's day (in their own time zone).</summary>
    private async Task TouchAsync(Guid enrollmentId, int activeSeconds, int lessonsCompleted, CancellationToken ct)
    {
        var now = clock.UtcNow;
        // Set-based update: no row-version conflict with a teacher deciding on the enrollment at the same moment.
        await db.Enrollments.Where(item => item.Id == enrollmentId)
            .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.LastActivityAtUtc, now), ct);

        var timeZoneId = await db.UserProfiles.Where(user => user.Id == currentUser.RequireUserId())
            .Select(user => user.TimeZoneId).FirstAsync(ct);
        var today = LocalDate(now, timeZoneId);
        var day = await db.DailyActivity.FirstOrDefaultAsync(item => item.EnrollmentId == enrollmentId && item.ActivityDate == today, ct);
        if (day is null)
        {
            day = new EnrollmentDailyActivity { EnrollmentId = enrollmentId, ActivityDate = today };
            db.DailyActivity.Add(day);
        }

        day.ActiveSeconds += activeSeconds;
        day.LessonsCompleted += (short)lessonsCompleted;
    }

    private static DateOnly LocalDate(DateTime utc, string timeZoneId) =>
        DateOnly.FromDateTime(TimeZoneInfo.TryFindSystemTimeZoneById(timeZoneId, out var zone)
            ? TimeZoneInfo.ConvertTimeFromUtc(utc, zone)
            : utc);

    private async Task<LessonProgressDto> GetLessonProgressAsync(Guid enrollmentId, Guid lessonId, CancellationToken ct)
    {
        var lesson = await db.LessonProgress.AsNoTracking()
            .Where(item => item.EnrollmentId == enrollmentId && item.LessonId == lessonId)
            .Select(item => new { item.Status, item.CompletedAtUtc })
            .FirstOrDefaultAsync(ct);
        var resources = await db.ResourceProgress.AsNoTracking()
            .Where(item => item.EnrollmentId == enrollmentId
                && db.LessonResources.Any(resource => resource.Id == item.ResourceId && resource.LessonId == lessonId))
            .Select(item => new ResourceProgressDto(item.ResourceId, item.CoveragePercent, item.VideoPositionSeconds, item.CompletedAtUtc != null))
            .ToListAsync(ct);
        return new LessonProgressDto(lessonId, lesson?.Status, lesson?.CompletedAtUtc, resources);
    }

    /// <summary>The lesson must be visible to the student (approved enrollment, published content).</summary>
    private async Task<LessonTarget?> FindLessonAsync(Guid lessonId, CancellationToken ct)
    {
        var studentId = currentUser.RequireUserId();
        return await learning.VisibleLessons()
            .Where(lesson => lesson.Id == lessonId)
            .Select(lesson => new LessonTarget(db.Enrollments
                .Where(e => e.CourseId == lesson.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved)
                .Select(e => e.Id).First()))
            .FirstOrDefaultAsync(ct);
    }

    private async Task<ResourceTarget?> FindResourceAsync(Guid resourceId, CancellationToken ct)
    {
        var studentId = currentUser.RequireUserId();
        var visible = learning.VisibleLessons();
        return await db.LessonResources
            .Where(resource => resource.Id == resourceId && visible.Any(lesson => lesson.Id == resource.LessonId))
            .Select(resource => new ResourceTarget(
                db.Enrollments
                    .Where(e => e.CourseId == resource.Lesson!.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved)
                    .Select(e => e.Id).First(),
                resource.LessonId,
                resource.Type,
                resource.VideoAssetId))
            .FirstOrDefaultAsync(ct);
    }

    /// <summary>
    /// Runs a write in one transaction. Two reports for the same resource can race to insert its first progress row;
    /// the loser retries once and then finds the row.
    /// </summary>
    private async Task<Result<LessonProgressDto>> WriteAsync(
        Func<CancellationToken, Task<Result<LessonProgressDto>>> operation, CancellationToken cancellationToken)
    {
        try
        {
            return await db.ExecuteInTransactionAsync(operation, cancellationToken);
        }
        catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
        {
            return await db.ExecuteInTransactionAsync(operation, cancellationToken);
        }
    }

    private static Error LessonNotFound() => Error.NotFound(ErrorCodes.Course.LessonNotFound, "Lesson not found.");

    private static Error ResourceNotFound() => Error.NotFound(ErrorCodes.Course.ResourceNotFound, "Resource not found.");

    private sealed record LessonTarget(Guid EnrollmentId);

    private sealed record ResourceTarget(Guid EnrollmentId, Guid LessonId, ResourceType Type, Guid? VideoAssetId);
}
