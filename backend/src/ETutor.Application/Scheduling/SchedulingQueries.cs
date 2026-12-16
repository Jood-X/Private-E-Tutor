using ETutor.Application.Abstractions;
using ETutor.Domain.Scheduling;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Scheduling;

/// <summary>Reads shared by the scheduling services.</summary>
internal static class SchedulingQueries
{
    public static Task<string> TimeZoneIdAsync(IAppDbContext db, Guid userId, CancellationToken cancellationToken) =>
        db.UserProfiles.Where(user => user.Id == userId).Select(user => user.TimeZoneId).FirstAsync(cancellationToken);

    /// <summary>The zone, or UTC for an ID this machine doesn't know (validated on input, so not expected).</summary>
    public static TimeZoneInfo Zone(string timeZoneId) =>
        TimeZoneInfo.TryFindSystemTimeZoneById(timeZoneId, out var zone) ? zone : TimeZoneInfo.Utc;

    public static DateOnly Today(DateTime nowUtc, string timeZoneId) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(nowUtc, Zone(timeZoneId)));

    /// <summary>Normalizes a client time to UTC (unspecified is taken as UTC).</summary>
    public static DateTime AsUtc(DateTime value) => value.Kind switch
    {
        DateTimeKind.Local => value.ToUniversalTime(),
        DateTimeKind.Unspecified => DateTime.SpecifyKind(value, DateTimeKind.Utc),
        _ => value,
    };

    /// <summary>The teacher's current weekly windows.</summary>
    public static async Task<List<WeeklyWindow>> WindowsAsync(IAppDbContext db, Guid teacherId, CancellationToken cancellationToken) =>
        (await db.AvailabilityRules.AsNoTracking()
            .Where(rule => rule.TeacherId == teacherId && rule.EffectiveTo == null)
            .Select(rule => new { rule.DayOfWeek, rule.StartLocalTime, rule.EndLocalTime })
            .ToListAsync(cancellationToken))
        .ConvertAll(rule => new WeeklyWindow(rule.DayOfWeek, rule.StartLocalTime, rule.EndLocalTime));

    public static async Task<IReadOnlyList<AvailabilityWindowDto>> WindowDtosAsync(IAppDbContext db, Guid teacherId, CancellationToken cancellationToken) =>
        [.. (await WindowsAsync(db, teacherId, cancellationToken))
            .OrderBy(window => window.Day).ThenBy(window => window.Start)
            .Select(window => new AvailabilityWindowDto(window.Day, window.Start, window.End))];

    /// <summary>The occurrences of a weekly lesson still to come in a booking period.</summary>
    public static IReadOnlyList<UtcRange> FutureOccurrences(
        DateOnly startDate, DateOnly endDate, DayOfWeek day, TimeOnly start, int durationMinutes, string timeZoneId, DateTime nowUtc) =>
        [.. SchedulingRules.Occurrences(startDate, endDate, day, start, durationMinutes, Zone(timeZoneId))
            .Where(occurrence => occurrence.StartUtc > nowUtc)];

    /// <summary>Sessions with names, the course and what the caller may do.</summary>
    public static IQueryable<SessionRow> SessionRows(IAppDbContext db) =>
        from session in db.LessonSessions.AsNoTracking()
        join booking in db.RecurringBookings on session.RecurringBookingId equals booking.Id
        join slot in db.BookingRequestSlots on booking.BookingRequestSlotId equals slot.Id
        join request in db.BookingRequests on slot.BookingRequestId equals request.Id
        select new SessionRow
        {
            Id = session.Id,
            RecurringBookingId = session.RecurringBookingId,
            TeacherId = session.TeacherId,
            TeacherName = db.UserProfiles.Where(user => user.Id == session.TeacherId).Select(user => user.DisplayName).First(),
            StudentId = session.StudentId,
            StudentName = db.UserProfiles.Where(user => user.Id == session.StudentId).Select(user => user.DisplayName).First(),
            CourseTitle = db.Courses.Where(course => course.Id == request.CourseId).Select(course => course.Title).First(),
            StartUtc = session.StartUtc,
            EndUtc = session.EndUtc,
            OriginalStartUtc = session.OriginalStartUtc,
            Status = session.Status,
            Mode = booking.Mode,
            MeetingUrl = booking.MeetingUrl,
            Location = booking.Location,
            TeacherTimeZoneId = booking.TimeZoneId,
            ChangeReason = session.ChangeReason,
        };

    public static SessionDto ToDto(SessionRow row, bool asTeacher, DateTime nowUtc) => new(
        row.Id,
        row.RecurringBookingId,
        row.TeacherId,
        row.TeacherName,
        row.StudentId,
        row.StudentName,
        row.CourseTitle,
        row.StartUtc,
        row.EndUtc,
        row.OriginalStartUtc,
        row.Status,
        row.Mode,
        row.MeetingUrl,
        row.Location,
        row.TeacherTimeZoneId,
        row.ChangeReason,
        SchedulingRules.CanCancel(asTeacher, row.Status, row.StartUtc, nowUtc),
        asTeacher && row.Status != SessionStatus.Cancelled && row.StartUtc > nowUtc);
}

/// <summary>A session with names and booking details (member-initialized so EF can filter on it).</summary>
internal sealed class SessionRow
{
    public Guid Id { get; init; }

    public Guid RecurringBookingId { get; init; }

    public Guid TeacherId { get; init; }

    public string TeacherName { get; init; } = string.Empty;

    public Guid StudentId { get; init; }

    public string StudentName { get; init; } = string.Empty;

    public string CourseTitle { get; init; } = string.Empty;

    public DateTime StartUtc { get; init; }

    public DateTime EndUtc { get; init; }

    public DateTime OriginalStartUtc { get; init; }

    public SessionStatus Status { get; init; }

    public LessonMode Mode { get; init; }

    public string? MeetingUrl { get; init; }

    public string? Location { get; init; }

    public string TeacherTimeZoneId { get; init; } = string.Empty;

    public string? ChangeReason { get; init; }
}
