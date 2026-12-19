using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Scheduling;
using ETutor.Domain.Users;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Scheduling;

/// <summary>
/// A teacher's weekly availability and time off. Availability never reserves time; it only limits what students may
/// request and what can be approved (design section 7).
/// </summary>
public sealed class AvailabilityService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IValidator<AvailabilityRequest> validator,
    IValidator<TimeOffRequest> timeOffValidator)
{
    public async Task<Result<TeacherAvailabilityDto>> MineAsync(CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        var zone = await SchedulingQueries.TimeZoneIdAsync(db, teacherId, cancellationToken);
        var timeOff = await db.TimeOff.AsNoTracking()
            .Where(item => item.TeacherId == teacherId && item.EndUtc > clock.UtcNow)
            .OrderBy(item => item.StartUtc)
            .Select(item => new TimeOffDto(item.Id, item.StartUtc, item.EndUtc, item.Reason))
            .ToListAsync(cancellationToken);
        return new TeacherAvailabilityDto(zone, await SchedulingQueries.WindowDtosAsync(db, teacherId, cancellationToken), timeOff);
    }

    /// <summary>
    /// Replaces the weekly pattern from today (in the teacher's zone). Current rules are closed rather than deleted, so
    /// the history stays; confirmed lessons are not affected.
    /// </summary>
    public async Task<Result<TeacherAvailabilityDto>> ReplaceAsync(AvailabilityRequest request, CancellationToken cancellationToken)
    {
        if (await validator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<TeacherAvailabilityDto>.Failure(invalid);
        }

        var windows = request.Windows.Select(window => new WeeklyWindow(window.Day, window.Start, window.End)).ToList();
        if (!SchedulingRules.AreValidWindows(windows))
        {
            return Error.Validation(
                ErrorCodes.Booking.InvalidAvailability,
                "Each window must start before it ends, on the quarter hour, without overlapping another window that day.",
                "windows");
        }

        var teacherId = currentUser.RequireUserId();
        var zoneId = await SchedulingQueries.TimeZoneIdAsync(db, teacherId, cancellationToken);
        var today = SchedulingQueries.Today(clock.UtcNow, zoneId);
        var current = await db.AvailabilityRules.Where(rule => rule.TeacherId == teacherId && rule.EffectiveTo == null).ToListAsync(cancellationToken);
        foreach (var rule in current)
        {
            if (rule.EffectiveFrom >= today)
            {
                db.AvailabilityRules.Remove(rule); // never in force: nothing to keep
            }
            else
            {
                rule.EffectiveTo = today.AddDays(-1);
            }
        }

        db.AvailabilityRules.AddRange(windows.Select(window => new TeacherAvailabilityRule
        {
            Id = Guid.NewGuid(),
            TeacherId = teacherId,
            DayOfWeek = window.Day,
            StartLocalTime = window.Start,
            EndLocalTime = window.End,
            TimeZoneId = zoneId,
            EffectiveFrom = today,
        }));
        await db.SaveChangesAsync(cancellationToken);
        return await MineAsync(cancellationToken);
    }

    public async Task<Result<TimeOffDto>> AddTimeOffAsync(TimeOffRequest request, CancellationToken cancellationToken)
    {
        if (await timeOffValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<TimeOffDto>.Failure(invalid);
        }

        var item = new TeacherUnavailability
        {
            Id = Guid.NewGuid(),
            TeacherId = currentUser.RequireUserId(),
            StartUtc = SchedulingQueries.AsUtc(request.StartUtc),
            EndUtc = SchedulingQueries.AsUtc(request.EndUtc),
            Reason = string.IsNullOrWhiteSpace(request.Reason) ? null : request.Reason.Trim(),
        };
        var cancelled = await db.ExecuteInTransactionAsync<int>(async ct =>
        {
            db.TimeOff.Add(item);
            var count = 0;
            if (request.CancelCoveredLessons)
            {
                var now = clock.UtcNow;
                var covered = await db.LessonSessions
                    .Where(session => session.TeacherId == item.TeacherId
                                      && session.Status != SessionStatus.Cancelled
                                      && session.StartUtc >= item.StartUtc
                                      && session.StartUtc < item.EndUtc
                                      && session.StartUtc > now)
                    .ToListAsync(ct);
                foreach (var session in covered)
                {
                    session.Status = SessionStatus.Cancelled;
                    session.ChangedByUserId = item.TeacherId;
                    session.ChangeReason = item.Reason ?? "Teacher time off";
                }

                var ids = covered.Select(session => session.Id).ToList();
                await db.SlotReservations.Where(reservation => ids.Contains(reservation.LessonSessionId)).ExecuteDeleteAsync(ct);
                count = covered.Count;
            }

            await db.SaveChangesAsync(ct);
            return count;
        }, cancellationToken);
        if (!cancelled.IsSuccess)
        {
            return Result<TimeOffDto>.Failure(cancelled.Errors);
        }

        return new TimeOffDto(item.Id, item.StartUtc, item.EndUtc, item.Reason, cancelled.Value);
    }

    public async Task<Result<bool>> DeleteTimeOffAsync(Guid timeOffId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        var deleted = await db.TimeOff.Where(item => item.Id == timeOffId && item.TeacherId == teacherId).ExecuteDeleteAsync(cancellationToken);
        return deleted == 0 ? Error.NotFound(ErrorCodes.Booking.NotFound, "Time off not found.") : true;
    }

    /// <summary>A verified teacher's availability as a student sees it.</summary>
    public async Task<Result<PublicAvailabilityDto>> ForStudentsAsync(Guid teacherId, CancellationToken cancellationToken)
    {
        var teacher = await db.TeacherProfiles.AsNoTracking()
            .Where(profile => profile.UserId == teacherId && profile.VerificationStatus == TeacherVerificationStatus.Verified)
            .Select(profile => new { profile.User!.DisplayName, profile.User.TimeZoneId, profile.IsAcceptingStudents })
            .FirstOrDefaultAsync(cancellationToken);
        if (teacher is null)
        {
            return Error.NotFound(ErrorCodes.Booking.TeacherNotFound, "Teacher not found.");
        }

        // Weekly lessons are anchored to the teacher's wall clock, so their times map onto the windows exactly.
        var today = SchedulingQueries.Today(clock.UtcNow, teacher.TimeZoneId);
        var booked = (await db.RecurringBookings.AsNoTracking()
                .Where(booking => booking.TeacherId == teacherId && booking.Status == RecurringBookingStatus.Active && booking.EndDate >= today)
                .Select(booking => new { booking.DayOfWeek, booking.StartLocalTime, booking.DurationMinutes })
                .ToListAsync(cancellationToken))
            .Select(booking => new AvailabilityWindowDto(booking.DayOfWeek, booking.StartLocalTime, booking.StartLocalTime.AddMinutes(booking.DurationMinutes)))
            .Distinct()
            .OrderBy(window => window.Day).ThenBy(window => window.Start)
            .ToList();

        return new PublicAvailabilityDto(
            teacherId,
            teacher.DisplayName,
            teacher.TimeZoneId,
            teacher.IsAcceptingStudents,
            await SchedulingQueries.WindowDtosAsync(db, teacherId, cancellationToken),
            booked);
    }
}
