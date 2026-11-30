using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Domain.Progress;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Progress;

/// <summary>
/// Records learning activity: the enrollment's last activity and the student's day (in their own time zone). Callers
/// run it inside their transaction and save; the enrollment update is set-based, so it never clashes with a teacher
/// deciding on the same enrollment.
/// </summary>
public sealed class ActivityRecorder(IAppDbContext db, ICurrentUser currentUser, IClock clock)
{
    public async Task RecordAsync(
        Guid enrollmentId,
        CancellationToken cancellationToken,
        int activeSeconds = 0,
        int lessonsCompleted = 0,
        int attemptsSubmitted = 0)
    {
        var now = clock.UtcNow;
        await db.Enrollments.Where(item => item.Id == enrollmentId)
            .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.LastActivityAtUtc, now), cancellationToken);

        var timeZoneId = await db.UserProfiles.Where(user => user.Id == currentUser.RequireUserId())
            .Select(user => user.TimeZoneId).FirstAsync(cancellationToken);
        var today = LocalDate(now, timeZoneId);
        var day = await db.DailyActivity.FirstOrDefaultAsync(item => item.EnrollmentId == enrollmentId && item.ActivityDate == today, cancellationToken);
        if (day is null)
        {
            day = new EnrollmentDailyActivity { EnrollmentId = enrollmentId, ActivityDate = today };
            db.DailyActivity.Add(day);
        }

        day.ActiveSeconds += activeSeconds;
        day.LessonsCompleted += (short)lessonsCompleted;
        day.AttemptsSubmitted += (short)attemptsSubmitted;
    }

    private static DateOnly LocalDate(DateTime utc, string timeZoneId) =>
        DateOnly.FromDateTime(TimeZoneInfo.TryFindSystemTimeZoneById(timeZoneId, out var zone)
            ? TimeZoneInfo.ConvertTimeFromUtc(utc, zone)
            : utc);
}
