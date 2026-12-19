using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Scheduling;
using ETutor.Domain.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Users;

// ---- Export (decision D38)

public sealed record AccountExportDto(
    DateTime ExportedAtUtc,
    ExportProfileDto Profile,
    IReadOnlyList<ExportEnrollmentDto> Enrollments,
    IReadOnlyList<ExportAttemptDto> QuizAttempts,
    IReadOnlyList<ExportSubmissionDto> AssignmentSubmissions,
    IReadOnlyList<ExportBookingDto> LessonRequests,
    IReadOnlyList<ExportSessionDto> Lessons,
    IReadOnlyList<ExportCourseDto> CoursesTaught);

public sealed record ExportProfileDto(
    string Email,
    string Role,
    string DisplayName,
    string PreferredLanguage,
    string TimeZoneId,
    string CountryCode,
    DateTime CreatedAtUtc,
    string? TeacherHeadline,
    string? TeacherBio,
    string? StudentGradeCode,
    IReadOnlyList<string> StudentSubjectCodes);

public sealed record ExportEnrollmentDto(string Course, EnrollmentStatus Status, string? RequestMessage, DateTime RequestedAtUtc, DateTime? DecidedAtUtc, int LessonsCompleted);

public sealed record ExportAttemptDto(string Assessment, AttemptStatus Status, DateTime StartedAtUtc, DateTime? SubmittedAtUtc, decimal? Score, decimal MaxScore);

public sealed record ExportSubmissionDto(string Assignment, SubmissionStatus Status, string? Text, IReadOnlyList<string> Files, DateTime? SubmittedAtUtc, decimal? Grade, string? Feedback);

public sealed record ExportBookingDto(string Course, BookingRequestStatus Status, DateOnly StartDate, DateOnly EndDate, string? Note, DateTime RequestedAtUtc);

public sealed record ExportSessionDto(string Course, DateTime StartUtc, DateTime EndUtc, SessionStatus Status);

public sealed record ExportCourseDto(string Title, ContentStatus Status, DateTime CreatedAtUtc);

public sealed record DeleteAccountRequest(string Password);

/// <summary>
/// The signed-in user's own data: a full export (JSON) and account deletion (decision D38).
/// Deletion erases what identifies the person and their free text, ends what is still open (requests, future lessons,
/// published courses), and keeps learning records anonymised so teachers' grade books and class statistics stay
/// correct. Sign-in becomes impossible at once; the password is asked again first.
/// </summary>
public sealed partial class AccountDataService(
    IAppDbContext db,
    IIdentityService identity,
    IFileStorage storage,
    ICurrentUser currentUser,
    IClock clock,
    ILogger<AccountDataService> logger)
{
    public const string DeletedName = "Deleted user";

    public async Task<Result<AccountExportDto>> ExportAsync(CancellationToken cancellationToken)
    {
        var userId = currentUser.RequireUserId();
        var account = await identity.FindActiveAccountAsync(userId, cancellationToken);
        var profile = await db.UserProfiles.AsNoTracking().Where(user => user.Id == userId)
            .Select(user => new
            {
                user.DisplayName,
                user.PreferredLanguage,
                user.TimeZoneId,
                Country = user.Country!.IsoCode,
                user.CreatedAtUtc,
                Headline = user.Teacher == null ? null : user.Teacher.Headline,
                Bio = user.Teacher == null ? null : user.Teacher.Bio,
                Grade = user.Student == null ? null : user.Student.GradeLevel!.Code,
                Subjects = user.Student == null
                    ? new List<string>()
                    : user.Student.Subjects.Select(subject => subject.Subject!.Code).ToList(),
            })
            .FirstOrDefaultAsync(cancellationToken);
        if (account is null || profile is null)
        {
            return Error.NotFound(ErrorCodes.Profile.NotFound, "Profile not found.");
        }

        var enrollments = await db.Enrollments.AsNoTracking().Where(item => item.StudentId == userId)
            .OrderBy(item => item.RequestedAtUtc)
            .Select(item => new ExportEnrollmentDto(
                item.Course!.Title, item.Status, item.RequestMessage, item.RequestedAtUtc, item.DecidedAtUtc,
                db.LessonProgress.Count(progress => progress.EnrollmentId == item.Id
                                                    && progress.Status == Domain.Progress.LessonProgressStatus.Completed)))
            .ToListAsync(cancellationToken);
        var attempts = await db.Attempts.AsNoTracking().Where(item => item.StudentId == userId)
            .OrderBy(item => item.StartedAtUtc)
            .Select(item => new ExportAttemptDto(item.Assessment!.Title, item.Status, item.StartedAtUtc, item.SubmittedAtUtc, item.Score, item.MaxScore))
            .ToListAsync(cancellationToken);
        var submissions = await db.AssignmentSubmissions.AsNoTracking().Where(item => item.StudentId == userId)
            .OrderBy(item => item.CreatedAtUtc)
            .Select(item => new ExportSubmissionDto(
                db.Assessments.Where(assessment => assessment.Id == item.AssessmentId).Select(assessment => assessment.Title).First(),
                item.Status,
                item.BodyText,
                db.SubmissionFiles.Where(link => link.SubmissionId == item.Id).Select(link => link.File!.OriginalFileName).ToList(),
                item.SubmittedAtUtc,
                item.Grade,
                item.Feedback))
            .ToListAsync(cancellationToken);
        var bookings = await db.BookingRequests.AsNoTracking().Where(item => item.StudentId == userId || item.TeacherId == userId)
            .OrderBy(item => item.RequestedAtUtc)
            .Select(item => new ExportBookingDto(db.Courses.Where(course => course.Id == item.CourseId).Select(course => course.Title).First(), item.Status, item.StartDate, item.EndDate, item.StudentNote, item.RequestedAtUtc))
            .ToListAsync(cancellationToken);
        var sessions = await SchedulingSessionsAsync(userId, cancellationToken);
        var courses = await db.Courses.AsNoTracking().Where(course => course.TeacherId == userId)
            .OrderBy(course => course.CreatedAtUtc)
            .Select(course => new ExportCourseDto(course.Title, course.Status, course.CreatedAtUtc))
            .ToListAsync(cancellationToken);

        LogExported(logger, userId);
        return new AccountExportDto(
            clock.UtcNow,
            new ExportProfileDto(
                account.Email,
                account.Roles.Contains(RoleNames.Teacher) ? RoleNames.Teacher : RoleNames.Student,
                profile.DisplayName,
                profile.PreferredLanguage,
                profile.TimeZoneId,
                profile.Country,
                profile.CreatedAtUtc,
                profile.Headline,
                profile.Bio,
                profile.Grade,
                profile.Subjects),
            enrollments,
            attempts,
            submissions,
            bookings,
            sessions,
            courses);
    }

    private Task<List<ExportSessionDto>> SchedulingSessionsAsync(Guid userId, CancellationToken cancellationToken) =>
        (from session in db.LessonSessions.AsNoTracking()
         join booking in db.RecurringBookings on session.RecurringBookingId equals booking.Id
         join slot in db.BookingRequestSlots on booking.BookingRequestSlotId equals slot.Id
         join request in db.BookingRequests on slot.BookingRequestId equals request.Id
         where session.StudentId == userId || session.TeacherId == userId
         orderby session.StartUtc
         select new ExportSessionDto(db.Courses.Where(course => course.Id == request.CourseId).Select(course => course.Title).First(), session.StartUtc, session.EndUtc, session.Status))
        .ToListAsync(cancellationToken);

    public async Task<Result<bool>> DeleteAsync(DeleteAccountRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        var userId = currentUser.RequireUserId();
        var account = await identity.FindActiveAccountAsync(userId, cancellationToken);
        if (account is null)
        {
            return Error.NotFound(ErrorCodes.Profile.NotFound, "Profile not found.");
        }

        // The password is asked again, so a borrowed unlocked phone can't delete the account.
        var check = await identity.CheckCredentialsAsync(account.Email, request.Password ?? string.Empty, cancellationToken);
        if (!check.IsSuccess)
        {
            return Error.Validation(ErrorCodes.Auth.InvalidCredentials, "The password is incorrect.", "password");
        }

        var now = clock.UtcNow;
        var filesToDelete = new List<string>();
        var result = await db.ExecuteInTransactionAsync<bool>(async ct =>
        {
            // Open things end.
            await db.Enrollments.Where(item => item.StudentId == userId
                                               && (item.Status == EnrollmentStatus.Pending || item.Status == EnrollmentStatus.Approved))
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(item => item.Status, EnrollmentStatus.Withdrawn)
                    .SetProperty(item => item.DecidedAtUtc, now), ct);
            await db.Enrollments.Where(item => item.Course!.TeacherId == userId && item.Status == EnrollmentStatus.Pending)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(item => item.Status, EnrollmentStatus.Rejected)
                    .SetProperty(item => item.DecidedAtUtc, now), ct);
            await db.BookingRequests.Where(item => (item.StudentId == userId || item.TeacherId == userId)
                                                   && item.Status == BookingRequestStatus.Pending)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(item => item.Status, BookingRequestStatus.Withdrawn)
                    .SetProperty(item => item.DecidedAtUtc, now), ct);
            var futureSessions = db.LessonSessions.Where(item => (item.StudentId == userId || item.TeacherId == userId)
                                                                 && item.Status != SessionStatus.Cancelled
                                                                 && item.StartUtc > now);
            await db.SlotReservations.Where(reservation => futureSessions.Any(session => session.Id == reservation.LessonSessionId))
                .ExecuteDeleteAsync(ct);
            await futureSessions.ExecuteUpdateAsync(setters => setters
                .SetProperty(item => item.Status, SessionStatus.Cancelled)
                .SetProperty(item => item.ChangedByUserId, userId)
                .SetProperty(item => item.ChangeReason, "Account deleted"), ct);
            await db.RecurringBookings.Where(item => (item.StudentId == userId || item.TeacherId == userId)
                                                     && item.Status == RecurringBookingStatus.Active)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.Status, RecurringBookingStatus.Ended), ct);
            await db.Courses.Where(course => course.TeacherId == userId && course.Status == ContentStatus.Published)
                .ExecuteUpdateAsync(setters => setters.SetProperty(course => course.Status, ContentStatus.Archived), ct);
            await db.AvailabilityRules.Where(item => item.TeacherId == userId).ExecuteDeleteAsync(ct);
            await db.TimeOff.Where(item => item.TeacherId == userId).ExecuteDeleteAsync(ct);

            // Free text and files go.
            await db.Enrollments.Where(item => item.StudentId == userId)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.RequestMessage, (string?)null), ct);
            await db.BookingRequests.Where(item => item.StudentId == userId)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.StudentNote, (string?)null), ct);
            await db.AssignmentSubmissions.Where(item => item.StudentId == userId)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.BodyText, (string?)null), ct);
            var submissionFiles = await db.SubmissionFiles
                .Where(link => db.AssignmentSubmissions.Any(item => item.Id == link.SubmissionId && item.StudentId == userId))
                .Select(link => new { link.FileId, link.File!.StorageKey })
                .ToListAsync(ct);
            var fileIds = submissionFiles.Select(file => file.FileId).ToList();
            await db.SubmissionFiles.Where(link => fileIds.Contains(link.FileId)).ExecuteDeleteAsync(ct);
            await db.StoredFiles.Where(file => fileIds.Contains(file.Id)).ExecuteDeleteAsync(ct);
            filesToDelete.AddRange(submissionFiles.Select(file => file.StorageKey));

            // What identifies the person goes.
            await db.UserProfiles.Where(user => user.Id == userId)
                .ExecuteUpdateAsync(setters => setters.SetProperty(user => user.DisplayName, DeletedName), ct);
            await db.TeacherProfiles.Where(teacher => teacher.UserId == userId)
                .ExecuteUpdateAsync(setters => setters
                    .SetProperty(teacher => teacher.Headline, DeletedName)
                    .SetProperty(teacher => teacher.Bio, string.Empty)
                    .SetProperty(teacher => teacher.IsAcceptingStudents, false)
                    .SetProperty(teacher => teacher.VerificationStatus, TeacherVerificationStatus.Rejected), ct);
            await db.RefreshTokens.Where(token => token.UserId == userId).ExecuteDeleteAsync(ct);
            await db.AccountCodes.Where(code => code.UserId == userId).ExecuteDeleteAsync(ct);
            await db.GuardianConsents.Where(consent => consent.StudentId == userId).ExecuteDeleteAsync(ct);
            await identity.EraseAsync(userId, ct);
            return true;
        }, cancellationToken);
        if (!result.IsSuccess)
        {
            return result;
        }

        foreach (var key in filesToDelete)
        {
            await storage.DeleteAsync(key, CancellationToken.None);
        }

        LogDeleted(logger, userId);
        return true;
    }

    [LoggerMessage(EventId = 2012, EventName = "account.exported", Level = LogLevel.Information,
        Message = "User {UserId} exported their data")]
    private static partial void LogExported(ILogger logger, Guid userId);

    [LoggerMessage(EventId = 2013, EventName = "account.deleted", Level = LogLevel.Warning,
        Message = "User {UserId} deleted their account; personal data erased, records anonymised")]
    private static partial void LogDeleted(ILogger logger, Guid userId);
}
