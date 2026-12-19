using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Scheduling;
using ETutor.Domain.Users;
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Scheduling;

/// <summary>
/// Private-lesson requests (design section 7). Pending requests reserve nothing; approval materializes sessions and
/// their slot reservations in one transaction, so two approvals racing for the same time can't both commit.
/// </summary>
public sealed class BookingService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IDatabaseErrors databaseErrors,
    IValidator<CreateBookingRequest> createValidator,
    IValidator<ApproveBookingRequest> approveValidator,
    IValidator<BookingDecisionRequest> decisionValidator,
    Users.GuardianConsentService consents,
    ILogger<BookingService> logger)
{
    // ---- Student

    /// <summary>The first lesson of each slot in UTC; nothing is saved or reserved.</summary>
    public async Task<Result<IReadOnlyList<BookingSlotPreviewDto>>> PreviewAsync(CreateBookingRequest request, CancellationToken cancellationToken)
    {
        if (await createValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<IReadOnlyList<BookingSlotPreviewDto>>.Failure(invalid);
        }

        var timeZoneId = await db.Courses.AsNoTracking()
            .Where(item => item.Id == request.CourseId && item.Status == ContentStatus.Published
                && item.Teacher!.VerificationStatus == TeacherVerificationStatus.Verified)
            .Select(item => item.Teacher!.User!.TimeZoneId)
            .FirstOrDefaultAsync(cancellationToken);
        if (timeZoneId is null)
        {
            return Error.NotFound(ErrorCodes.Booking.CourseNotAvailable, "Course not found.");
        }

        return request.Slots.Select(slot => new BookingSlotPreviewDto(
                slot.Day,
                slot.Start,
                slot.DurationMinutes,
                SchedulingQueries.FutureOccurrences(
                    request.StartDate, request.EndDate, slot.Day, slot.Start, slot.DurationMinutes, timeZoneId, clock.UtcNow)
                    .Select(occurrence => (DateTime?)occurrence.StartUtc).FirstOrDefault()))
            .ToList();
    }

    public async Task<Result<BookingRequestDto>> CreateAsync(CreateBookingRequest request, CancellationToken cancellationToken)
    {
        if (await createValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<BookingRequestDto>.Failure(invalid);
        }

        if (await consents.EnsureAllowedAsync(currentUser.RequireUserId(), cancellationToken) is { } consentNeeded)
        {
            return consentNeeded;
        }

        // Any student may ask for lessons in a published course of a verified teacher (decision D14).
        var course = await db.Courses.AsNoTracking()
            .Where(item => item.Id == request.CourseId && item.Status == ContentStatus.Published
                && item.Teacher!.VerificationStatus == TeacherVerificationStatus.Verified)
            .Select(item => new { item.TeacherId, item.Teacher!.IsAcceptingStudents, item.Teacher.User!.TimeZoneId })
            .FirstOrDefaultAsync(cancellationToken);
        if (course is null)
        {
            return Error.NotFound(ErrorCodes.Booking.CourseNotAvailable, "Course not found.");
        }

        if (!course.IsAcceptingStudents)
        {
            return Error.BusinessRule(ErrorCodes.Booking.NotAcceptingStudents, "This teacher is not accepting new students right now.");
        }

        var studentId = currentUser.RequireUserId();
        var today = SchedulingQueries.Today(clock.UtcNow, course.TimeZoneId);
        if (!SchedulingRules.IsValidPeriod(today, request.StartDate, request.EndDate))
        {
            return Error.Validation(
                ErrorCodes.Booking.InvalidPeriod,
                $"The lessons must start today or later and last at most {SchedulingRules.MaxBookingWeeks} weeks.",
                "endDate");
        }

        var slots = request.Slots.Select(slot => (slot.Day, slot.Start, (int)slot.DurationMinutes)).ToList();
        if (slots.Distinct().Count() != slots.Count || SchedulingRules.SlotsOverlap(slots))
        {
            return Error.Validation(ErrorCodes.Booking.InvalidSlots, "Two of the lessons overlap.", "slots");
        }

        var windows = await SchedulingQueries.WindowsAsync(db, course.TeacherId, cancellationToken);
        if (!slots.TrueForAll(slot => SchedulingRules.FitsAvailability(windows, slot.Day, slot.Start, slot.Item3)))
        {
            return Error.BusinessRule(ErrorCodes.Booking.OutsideAvailability, "Each lesson must fit in one of the teacher's available times.");
        }

        var hasSessions = slots.Exists(slot => SchedulingQueries.FutureOccurrences(
            request.StartDate, request.EndDate, slot.Day, slot.Start, slot.Item3, course.TimeZoneId, clock.UtcNow).Count > 0);
        if (!hasSessions)
        {
            return Error.Validation(ErrorCodes.Booking.NoSessions, "No lesson falls inside these dates.", "startDate");
        }

        var duplicate = await db.BookingRequests.AnyAsync(
            item => item.StudentId == studentId && item.CourseId == request.CourseId && item.Status == BookingRequestStatus.Pending,
            cancellationToken);
        if (duplicate)
        {
            return Error.Conflict(ErrorCodes.Booking.AlreadyRequested, "You already have a pending request for this course.");
        }

        var booking = new BookingRequest
        {
            Id = Guid.NewGuid(),
            TeacherId = course.TeacherId,
            StudentId = studentId,
            CourseId = request.CourseId,
            StartDate = request.StartDate,
            EndDate = request.EndDate,
            TimeZoneId = course.TimeZoneId,
            Mode = request.Mode,
            StudentNote = Clean(request.Note),
            RequestedAtUtc = clock.UtcNow,
            Slots = [.. request.Slots.Select(slot => new BookingRequestSlot
            {
                Id = Guid.NewGuid(),
                DayOfWeek = slot.Day,
                StartLocalTime = slot.Start,
                DurationMinutes = slot.DurationMinutes,
            })],
        };
        db.BookingRequests.Add(booking);
        await db.SaveChangesAsync(cancellationToken);
        SchedulingLog.Requested(logger, booking.Id, booking.TeacherId);
        return await GetAsync(booking.Id, asTeacher: false, cancellationToken);
    }

    public async Task<IReadOnlyList<BookingRequestDto>> MineAsync(CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        return await ListAsync(db.BookingRequests.Where(item => item.StudentId == studentId), asTeacher: false, cancellationToken);
    }

    public async Task<Result<BookingRequestDto>> WithdrawAsync(Guid requestId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        var booking = await db.BookingRequests.FirstOrDefaultAsync(item => item.Id == requestId && item.StudentId == studentId, cancellationToken);
        if (booking is null)
        {
            return Error.NotFound(ErrorCodes.Booking.RequestNotFound, "Request not found.");
        }

        if (booking.Status != BookingRequestStatus.Pending)
        {
            return Error.Conflict(ErrorCodes.Booking.NotPending, "This request has already been decided.");
        }

        booking.Status = BookingRequestStatus.Withdrawn;
        booking.DecidedAtUtc = clock.UtcNow;
        await db.SaveChangesAsync(cancellationToken);
        SchedulingLog.Decided(logger, booking.Id, nameof(BookingRequestStatus.Withdrawn));
        return await GetAsync(booking.Id, asTeacher: false, cancellationToken);
    }

    // ---- Teacher

    public async Task<IReadOnlyList<BookingRequestDto>> IncomingAsync(BookingRequestStatus? status, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        var query = db.BookingRequests.Where(item => item.TeacherId == teacherId);
        if (status is not null)
        {
            query = query.Where(item => item.Status == status);
        }

        return await ListAsync(query, asTeacher: true, cancellationToken);
    }

    /// <summary>
    /// Approves the chosen slots. One transaction: the request must still be pending (row version), each slot must still
    /// fit the teacher's availability, sessions skip the teacher's time off, every session reserves its 15-minute cells
    /// for both people, and the student's enrollment is created or approved (decision D14).
    /// </summary>
    public async Task<Result<BookingRequestDto>> ApproveAsync(Guid requestId, ApproveBookingRequest request, CancellationToken cancellationToken)
    {
        if (await approveValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<BookingRequestDto>.Failure(invalid);
        }

        var teacherId = currentUser.RequireUserId();
        var result = await db.ExecuteInTransactionAsync<Guid>(async ct =>
        {
            var booking = await db.BookingRequests.Include(item => item.Slots)
                .FirstOrDefaultAsync(item => item.Id == requestId && item.TeacherId == teacherId, ct);
            if (booking is null)
            {
                return Error.NotFound(ErrorCodes.Booking.RequestNotFound, "Request not found.");
            }

            if (booking.Status != BookingRequestStatus.Pending)
            {
                return Error.Conflict(ErrorCodes.Booking.NotPending, "This request has already been decided.");
            }

            var chosen = booking.Slots.Where(slot => request.SlotIds.Contains(slot.Id)).ToList();
            if (chosen.Count != request.SlotIds.Distinct().Count())
            {
                return Error.Validation(ErrorCodes.Booking.InvalidSlots, "Choose lessons from this request.", "slotIds");
            }

            var windows = await SchedulingQueries.WindowsAsync(db, teacherId, ct);
            if (!chosen.TrueForAll(slot => SchedulingRules.FitsAvailability(windows, slot.DayOfWeek, slot.StartLocalTime, slot.DurationMinutes)))
            {
                return Error.BusinessRule(ErrorCodes.Booking.OutsideAvailability, "A chosen lesson is no longer inside your available times.");
            }

            var now = clock.UtcNow;
            var timeOff = (await db.TimeOff.AsNoTracking()
                    .Where(item => item.TeacherId == teacherId && item.EndUtc > now)
                    .Select(item => new { item.StartUtc, item.EndUtc })
                    .ToListAsync(ct))
                .ConvertAll(item => new UtcRange(item.StartUtc, item.EndUtc));

            var sessions = new List<LessonSession>();
            foreach (var slot in chosen)
            {
                var recurring = new RecurringBooking
                {
                    Id = Guid.NewGuid(),
                    BookingRequestSlotId = slot.Id,
                    TeacherId = teacherId,
                    StudentId = booking.StudentId,
                    DayOfWeek = slot.DayOfWeek,
                    StartLocalTime = slot.StartLocalTime,
                    DurationMinutes = slot.DurationMinutes,
                    TimeZoneId = booking.TimeZoneId,
                    StartDate = booking.StartDate,
                    EndDate = booking.EndDate,
                    Mode = booking.Mode,
                    MeetingUrl = booking.Mode == LessonMode.Online ? Clean(request.MeetingUrl) : null,
                    Location = booking.Mode == LessonMode.InPerson ? Clean(request.Location) : null,
                };
                db.RecurringBookings.Add(recurring);
                var occurrences = SchedulingQueries.FutureOccurrences(
                        booking.StartDate, booking.EndDate, slot.DayOfWeek, slot.StartLocalTime, slot.DurationMinutes, booking.TimeZoneId, now)
                    .Where(occurrence => !timeOff.Exists(off => off.Overlaps(occurrence)));
                sessions.AddRange(occurrences.Select(occurrence => NewSession(recurring, occurrence)));
            }

            if (sessions.Count == 0)
            {
                return Error.BusinessRule(ErrorCodes.Booking.NoSessions, "No lesson is left to schedule in this period.");
            }

            if (await HasReservationConflictAsync(sessions, ct))
            {
                SchedulingLog.SlotConflict(logger, booking.Id);
                return SlotUnavailable();
            }

            db.LessonSessions.AddRange(sessions);
            db.SlotReservations.AddRange(sessions.SelectMany(Reservations));
            await EnsureEnrollmentAsync(booking.CourseId, booking.StudentId, now, ct);

            booking.Status = BookingRequestStatus.Approved;
            booking.DecisionNote = Clean(request.Note);
            booking.DecidedAtUtc = now;
            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
            {
                // A parallel approval took one of these times first; this transaction rolls back completely.
                SchedulingLog.SlotConflict(logger, booking.Id);
                return SlotUnavailable();
            }

            SchedulingLog.Approved(logger, booking.Id, chosen.Count, sessions.Count);
            return booking.Id;
        }, cancellationToken);

        return result.IsSuccess
            ? await GetAsync(result.Value, asTeacher: true, cancellationToken)
            : Result<BookingRequestDto>.Failure(result.Errors);
    }

    public async Task<Result<BookingRequestDto>> RejectAsync(Guid requestId, BookingDecisionRequest request, CancellationToken cancellationToken)
    {
        if (await decisionValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<BookingRequestDto>.Failure(invalid);
        }

        var teacherId = currentUser.RequireUserId();
        var booking = await db.BookingRequests.FirstOrDefaultAsync(item => item.Id == requestId && item.TeacherId == teacherId, cancellationToken);
        if (booking is null)
        {
            return Error.NotFound(ErrorCodes.Booking.RequestNotFound, "Request not found.");
        }

        if (booking.Status != BookingRequestStatus.Pending)
        {
            return Error.Conflict(ErrorCodes.Booking.NotPending, "This request has already been decided.");
        }

        // A separate enrollment request is left untouched (design 7.1).
        booking.Status = BookingRequestStatus.Rejected;
        booking.DecisionNote = Clean(request.Note);
        booking.DecidedAtUtc = clock.UtcNow;
        await db.SaveChangesAsync(cancellationToken);
        SchedulingLog.Decided(logger, booking.Id, nameof(BookingRequestStatus.Rejected));
        return await GetAsync(booking.Id, asTeacher: true, cancellationToken);
    }

    // ---- Helpers

    internal static LessonSession NewSession(RecurringBooking recurring, UtcRange occurrence) => new()
    {
        Id = Guid.NewGuid(),
        RecurringBookingId = recurring.Id,
        TeacherId = recurring.TeacherId,
        StudentId = recurring.StudentId,
        OriginalStartUtc = occurrence.StartUtc,
        StartUtc = occurrence.StartUtc,
        EndUtc = occurrence.EndUtc,
    };

    /// <summary>One row per person per 15-minute cell: the database's double-booking guard.</summary>
    internal static IEnumerable<SlotReservation> Reservations(LessonSession session) =>
        SchedulingRules.Cells(new UtcRange(session.StartUtc, session.EndUtc))
            .SelectMany(cell => new[]
            {
                new SlotReservation { UserId = session.TeacherId, SlotStartUtc = cell, LessonSessionId = session.Id },
                new SlotReservation { UserId = session.StudentId, SlotStartUtc = cell, LessonSessionId = session.Id },
            });

    internal static Error SlotUnavailable() =>
        Error.Conflict(ErrorCodes.Booking.SlotUnavailable, "One of these times was just booked. Reload and choose again.");

    /// <summary>A friendly early answer; the primary key still decides when two approvals race.</summary>
    private async Task<bool> HasReservationConflictAsync(List<LessonSession> sessions, CancellationToken cancellationToken)
    {
        var first = sessions.Min(session => session.StartUtc);
        var last = sessions.Max(session => session.EndUtc);
        var people = new[] { sessions[0].TeacherId, sessions[0].StudentId };
        var taken = (await db.SlotReservations.AsNoTracking()
                .Where(item => people.Contains(item.UserId) && item.SlotStartUtc >= first && item.SlotStartUtc < last)
                .Select(item => new { item.UserId, item.SlotStartUtc })
                .ToListAsync(cancellationToken))
            .Select(item => (item.UserId, item.SlotStartUtc))
            .ToHashSet();
        return sessions.SelectMany(Reservations).Any(item => taken.Contains((item.UserId, item.SlotStartUtc)));
    }

    /// <summary>Decision D14: approving a booking leaves the student with an Approved enrollment in the course.</summary>
    private async Task EnsureEnrollmentAsync(Guid courseId, Guid studentId, DateTime now, CancellationToken cancellationToken)
    {
        var active = await db.Enrollments.FirstOrDefaultAsync(
            item => item.CourseId == courseId && item.StudentId == studentId
                && (item.Status == EnrollmentStatus.Pending || item.Status == EnrollmentStatus.Approved),
            cancellationToken);
        if (active is null)
        {
            db.Enrollments.Add(new Enrollment
            {
                Id = Guid.NewGuid(),
                CourseId = courseId,
                StudentId = studentId,
                Status = EnrollmentStatus.Approved,
                RequestedAtUtc = now,
                DecidedAtUtc = now,
            });
        }
        else if (active.Status == EnrollmentStatus.Pending)
        {
            active.Status = EnrollmentStatus.Approved;
            active.DecidedAtUtc = now;
        }
    }

    private async Task<Result<BookingRequestDto>> GetAsync(Guid requestId, bool asTeacher, CancellationToken cancellationToken)
    {
        var items = await ListAsync(db.BookingRequests.Where(item => item.Id == requestId), asTeacher, cancellationToken);
        return items.Count == 0 ? Error.NotFound(ErrorCodes.Booking.RequestNotFound, "Request not found.") : items[0];
    }

    private async Task<IReadOnlyList<BookingRequestDto>> ListAsync(IQueryable<BookingRequest> query, bool asTeacher, CancellationToken cancellationToken)
    {
        var rows = await query.AsNoTracking()
            .OrderByDescending(item => item.RequestedAtUtc)
            .Take(200)
            .Select(item => new
            {
                Request = item,
                Slots = item.Slots.OrderBy(slot => slot.DayOfWeek).ThenBy(slot => slot.StartLocalTime).ToList(),
                TeacherName = db.UserProfiles.Where(user => user.Id == item.TeacherId).Select(user => user.DisplayName).First(),
                StudentName = db.UserProfiles.Where(user => user.Id == item.StudentId).Select(user => user.DisplayName).First(),
                CourseTitle = db.Courses.Where(course => course.Id == item.CourseId).Select(course => course.Title).First(),
            })
            .ToListAsync(cancellationToken);
        if (rows.Count == 0)
        {
            return [];
        }

        var slotIds = rows.SelectMany(row => row.Slots.Select(slot => slot.Id)).ToList();
        var approved = await db.RecurringBookings.AsNoTracking()
            .Where(booking => slotIds.Contains(booking.BookingRequestSlotId))
            .Select(booking => new
            {
                booking.BookingRequestSlotId,
                Sessions = booking.Sessions.Count(session => session.Status != SessionStatus.Cancelled),
            })
            .ToDictionaryAsync(booking => booking.BookingRequestSlotId, booking => booking.Sessions, cancellationToken);

        var conflicts = asTeacher
            ? await PendingConflictsAsync(
                [.. rows.Where(row => row.Request.Status == BookingRequestStatus.Pending).Select(row => (row.Request, row.Slots))], cancellationToken)
            : [];

        return rows.ConvertAll(row => new BookingRequestDto(
            row.Request.Id,
            row.Request.TeacherId,
            row.TeacherName,
            row.Request.StudentId,
            row.StudentName,
            row.Request.CourseId,
            row.CourseTitle,
            row.Request.Status,
            row.Request.StartDate,
            row.Request.EndDate,
            row.Request.TimeZoneId,
            row.Request.Mode,
            row.Request.StudentNote,
            row.Request.DecisionNote,
            row.Request.RequestedAtUtc,
            row.Request.DecidedAtUtc,
            row.Slots.Sum(slot => approved.GetValueOrDefault(slot.Id)),
            row.Slots.ConvertAll(slot => new BookingSlotDto(
                slot.Id,
                slot.DayOfWeek,
                slot.StartLocalTime,
                slot.DurationMinutes,
                approved.ContainsKey(slot.Id),
                conflicts.Contains(slot.Id)))));
    }

    /// <summary>
    /// Pending slots that would clash with lessons already booked for the teacher or the student, or with another
    /// pending request to the same teacher (design 7.2: the teacher's list flags them).
    /// </summary>
    private async Task<HashSet<Guid>> PendingConflictsAsync(
        List<(BookingRequest Request, List<BookingRequestSlot> Slots)> pending, CancellationToken cancellationToken)
    {
        HashSet<Guid> conflicts = [];
        if (pending.Count == 0)
        {
            return conflicts;
        }

        var now = clock.UtcNow;
        var people = pending.Select(item => item.Request.TeacherId).Concat(pending.Select(item => item.Request.StudentId)).Distinct().ToList();
        var booked = (await db.LessonSessions.AsNoTracking()
                .Where(session => session.Status != SessionStatus.Cancelled && session.EndUtc > now
                    && (people.Contains(session.TeacherId) || people.Contains(session.StudentId)))
                .Select(session => new { session.TeacherId, session.StudentId, session.StartUtc, session.EndUtc })
                .ToListAsync(cancellationToken))
            .ConvertAll(session => (session.TeacherId, session.StudentId, Range: new UtcRange(session.StartUtc, session.EndUtc)));

        var slots = pending.SelectMany(item => item.Slots.Select(slot => (item.Request, Slot: slot))).ToList();
        foreach (var (request, slot) in slots)
        {
            var occurrences = SchedulingQueries.FutureOccurrences(
                request.StartDate, request.EndDate, slot.DayOfWeek, slot.StartLocalTime, slot.DurationMinutes, request.TimeZoneId, now);
            var clashesWithBooked = booked.Exists(session =>
                (session.TeacherId == request.TeacherId || session.StudentId == request.StudentId || session.TeacherId == request.StudentId)
                && occurrences.Any(occurrence => occurrence.Overlaps(session.Range)));
            var clashesWithPending = slots.Exists(other =>
                other.Request.Id != request.Id && other.Request.TeacherId == request.TeacherId
                && SchedulingRules.WeeklyOverlap(
                    (slot.DayOfWeek, slot.StartLocalTime, slot.DurationMinutes, request.StartDate, request.EndDate),
                    (other.Slot.DayOfWeek, other.Slot.StartLocalTime, other.Slot.DurationMinutes, other.Request.StartDate, other.Request.EndDate)));
            if (clashesWithBooked || clashesWithPending)
            {
                conflicts.Add(slot.Id);
            }
        }

        return conflicts;
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
