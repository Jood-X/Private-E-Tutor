using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Scheduling;
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Scheduling;

/// <summary>
/// Lesson sessions for the teacher and the student. Cancelling frees the time (reservations are deleted); rescheduling
/// moves them in one transaction and keeps <see cref="LessonSession.OriginalStartUtc"/> (design 7.1).
/// </summary>
public sealed class SessionService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IDatabaseErrors databaseErrors,
    IValidator<CancelSessionRequest> cancelValidator,
    IValidator<RescheduleSessionRequest> rescheduleValidator,
    ILogger<SessionService> logger)
{
    /// <summary>The longest range one list call returns.</summary>
    private static readonly TimeSpan MaxRange = TimeSpan.FromDays(62);

    /// <summary>The caller's sessions overlapping [from, to); defaults to the next four weeks.</summary>
    public async Task<Result<IReadOnlyList<SessionDto>>> ListAsync(bool asTeacher, DateTime? from, DateTime? to, CancellationToken cancellationToken)
    {
        var userId = currentUser.RequireUserId();
        var now = clock.UtcNow;
        var start = from is null ? now.AddHours(-2) : SchedulingQueries.AsUtc(from.Value);
        var end = to is null ? start.AddDays(28) : SchedulingQueries.AsUtc(to.Value);
        if (end <= start || end - start > MaxRange)
        {
            return Error.Validation(ErrorCodes.Common.ValidationFailed, "Choose a range of up to 62 days.", "to");
        }

        var rows = await SchedulingQueries.SessionRows(db)
            .Where(row => (asTeacher ? row.TeacherId == userId : row.StudentId == userId) && row.EndUtc > start && row.StartUtc < end)
            .OrderBy(row => row.StartUtc)
            .Take(500)
            .ToListAsync(cancellationToken);
        return rows.ConvertAll(row => SchedulingQueries.ToDto(row, asTeacher, now));
    }

    public async Task<Result<SessionDto>> CancelAsync(Guid sessionId, bool asTeacher, CancelSessionRequest request, CancellationToken cancellationToken)
    {
        if (await cancelValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<SessionDto>.Failure(invalid);
        }

        var userId = currentUser.RequireUserId();
        var now = clock.UtcNow;
        var result = await db.ExecuteInTransactionAsync<Guid>(async ct =>
        {
            var session = await FindAsync(sessionId, userId, asTeacher, ct);
            if (session is null)
            {
                return Error.NotFound(ErrorCodes.Booking.SessionNotFound, "Lesson not found.");
            }

            if (session.Status == SessionStatus.Cancelled || session.StartUtc <= now)
            {
                return Error.Conflict(ErrorCodes.Booking.SessionClosed, "This lesson can't be changed any more.");
            }

            if (!SchedulingRules.CanCancel(asTeacher, session.Status, session.StartUtc, now))
            {
                return Error.BusinessRule(
                    ErrorCodes.Booking.TooLateToCancel,
                    $"Lessons can be cancelled up to {SchedulingRules.StudentCancelNotice.TotalHours:0} hours before they start.");
            }

            session.Status = SessionStatus.Cancelled;
            session.ChangedByUserId = userId;
            session.ChangeReason = Clean(request.Reason);
            await db.SlotReservations.Where(item => item.LessonSessionId == session.Id).ExecuteDeleteAsync(ct);
            await db.SaveChangesAsync(ct);
            return session.Id;
        }, cancellationToken);

        if (result.IsSuccess)
        {
            SchedulingLog.SessionChanged(logger, sessionId, "cancelled");
        }

        return result.IsSuccess ? await GetAsync(result.Value, asTeacher, cancellationToken) : Result<SessionDto>.Failure(result.Errors);
    }

    /// <summary>Teacher only. The new time must be in the future and free for both people; length stays the same.</summary>
    public async Task<Result<SessionDto>> RescheduleAsync(Guid sessionId, RescheduleSessionRequest request, CancellationToken cancellationToken)
    {
        if (await rescheduleValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<SessionDto>.Failure(invalid);
        }

        var teacherId = currentUser.RequireUserId();
        var now = clock.UtcNow;
        var newStart = SchedulingQueries.AsUtc(request.StartUtc);
        if (newStart <= now)
        {
            return Error.Validation(ErrorCodes.Booking.InvalidTime, "Choose a time in the future.", "startUtc");
        }

        var result = await db.ExecuteInTransactionAsync<Guid>(async ct =>
        {
            var session = await FindAsync(sessionId, teacherId, asTeacher: true, ct);
            if (session is null)
            {
                return Error.NotFound(ErrorCodes.Booking.SessionNotFound, "Lesson not found.");
            }

            if (session.Status == SessionStatus.Cancelled || session.StartUtc <= now)
            {
                return Error.Conflict(ErrorCodes.Booking.SessionClosed, "This lesson can't be changed any more.");
            }

            var length = session.EndUtc - session.StartUtc;
            var overlapsTimeOff = await db.TimeOff.AnyAsync(
                item => item.TeacherId == teacherId && item.StartUtc < newStart + length && newStart < item.EndUtc, ct);
            if (overlapsTimeOff)
            {
                return Error.BusinessRule(ErrorCodes.Booking.OutsideAvailability, "That time is inside your time off.");
            }

            // Free the old cells first so a lesson can move by less than its own length.
            await db.SlotReservations.Where(item => item.LessonSessionId == session.Id).ExecuteDeleteAsync(ct);
            session.StartUtc = newStart;
            session.EndUtc = newStart + length;
            session.Status = SessionStatus.Rescheduled;
            session.ChangedByUserId = teacherId;
            session.ChangeReason = Clean(request.Reason);
            db.SlotReservations.AddRange(BookingService.Reservations(session));
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
            {
                SchedulingLog.SlotConflict(logger, session.Id);
                return BookingService.SlotUnavailable();
            }

            return session.Id;
        }, cancellationToken);

        if (result.IsSuccess)
        {
            SchedulingLog.SessionChanged(logger, sessionId, "rescheduled");
        }

        return result.IsSuccess ? await GetAsync(result.Value, asTeacher: true, cancellationToken) : Result<SessionDto>.Failure(result.Errors);
    }

    /// <summary>Stops a weekly lesson: its future sessions are cancelled and their time freed. Past sessions stay.</summary>
    public async Task<Result<int>> EndSeriesAsync(Guid recurringBookingId, bool asTeacher, CancellationToken cancellationToken)
    {
        var userId = currentUser.RequireUserId();
        var now = clock.UtcNow;
        return await db.ExecuteInTransactionAsync<int>(async ct =>
        {
            var booking = await db.RecurringBookings.FirstOrDefaultAsync(
                item => item.Id == recurringBookingId && (asTeacher ? item.TeacherId == userId : item.StudentId == userId), ct);
            if (booking is null)
            {
                return Error.NotFound(ErrorCodes.Booking.NotFound, "Weekly lesson not found.");
            }

            if (booking.Status == RecurringBookingStatus.Ended)
            {
                return Error.Conflict(ErrorCodes.Booking.AlreadyEnded, "This weekly lesson has already ended.");
            }

            // Students keep the same notice as for single lessons: sessions inside it are left as they are.
            var cutoff = asTeacher ? now : now + SchedulingRules.StudentCancelNotice;
            var future = await db.LessonSessions
                .Where(session => session.RecurringBookingId == booking.Id && session.Status != SessionStatus.Cancelled && session.StartUtc > cutoff)
                .ToListAsync(ct);
            foreach (var session in future)
            {
                session.Status = SessionStatus.Cancelled;
                session.ChangedByUserId = userId;
            }

            var ids = future.ConvertAll(session => session.Id);
            await db.SlotReservations.Where(item => ids.Contains(item.LessonSessionId)).ExecuteDeleteAsync(ct);
            booking.Status = RecurringBookingStatus.Ended;
            await db.SaveChangesAsync(ct);
            return future.Count;
        }, cancellationToken);
    }

    private Task<LessonSession?> FindAsync(Guid sessionId, Guid userId, bool asTeacher, CancellationToken cancellationToken) =>
        db.LessonSessions.FirstOrDefaultAsync(
            session => session.Id == sessionId && (asTeacher ? session.TeacherId == userId : session.StudentId == userId),
            cancellationToken);

    private async Task<Result<SessionDto>> GetAsync(Guid sessionId, bool asTeacher, CancellationToken cancellationToken)
    {
        var row = await SchedulingQueries.SessionRows(db).FirstOrDefaultAsync(item => item.Id == sessionId, cancellationToken);
        return row is null
            ? Error.NotFound(ErrorCodes.Booking.SessionNotFound, "Lesson not found.")
            : SchedulingQueries.ToDto(row, asTeacher, clock.UtcNow);
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
