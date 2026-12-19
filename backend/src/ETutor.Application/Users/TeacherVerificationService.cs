using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Users;

public sealed record TeacherReviewItem(
    Guid UserId,
    string DisplayName,
    string Email,
    string Headline,
    bool EmailVerified,
    TeacherVerificationStatus Status,
    DateTime CreatedAtUtc);

/// <summary>
/// Teacher verification for operators (known limitation L10), used by the <c>teachers</c> command of the API
/// tool. Verified teachers become visible in discovery (decision D5). A teacher must have confirmed their
/// email before they can be verified. Every change is logged with the teacher's ID.
/// </summary>
public sealed partial class TeacherVerificationService(
    IAppDbContext db,
    IIdentityService identity,
    IClock clock,
    ILogger<TeacherVerificationService> logger)
{
    public async Task<IReadOnlyList<TeacherReviewItem>> ListAsync(TeacherVerificationStatus? status, CancellationToken cancellationToken)
    {
        var teachers = await db.TeacherProfiles.AsNoTracking()
            .Where(teacher => status == null || teacher.VerificationStatus == status)
            .OrderBy(teacher => teacher.User!.CreatedAtUtc)
            .Select(teacher => new
            {
                teacher.UserId,
                teacher.User!.DisplayName,
                teacher.Headline,
                teacher.VerificationStatus,
                teacher.User.CreatedAtUtc,
            })
            .ToListAsync(cancellationToken);

        var items = new List<TeacherReviewItem>(teachers.Count);
        foreach (var teacher in teachers)
        {
            var account = await identity.FindActiveAccountAsync(teacher.UserId, cancellationToken);
            items.Add(new TeacherReviewItem(
                teacher.UserId,
                teacher.DisplayName,
                account?.Email ?? "(locked out)",
                teacher.Headline,
                account?.EmailConfirmed ?? false,
                teacher.VerificationStatus,
                teacher.CreatedAtUtc));
        }

        return items;
    }

    public async Task<Result<TeacherVerificationStatus>> SetStatusAsync(
        string email, TeacherVerificationStatus status, CancellationToken cancellationToken)
    {
        var account = await identity.FindByEmailAsync(email, cancellationToken);
        if (account is null || !account.Roles.Contains(RoleNames.Teacher))
        {
            return Error.NotFound(ErrorCodes.Teacher.NotFound, "No teacher account has this email.");
        }

        if (status == TeacherVerificationStatus.Verified && !account.EmailConfirmed)
        {
            return Error.BusinessRule(ErrorCodes.Teacher.EmailNotVerified, "The teacher hasn't confirmed their email yet.");
        }

        var teacher = await db.TeacherProfiles.FirstAsync(item => item.UserId == account.UserId, cancellationToken);
        var previous = teacher.VerificationStatus;
        teacher.VerificationStatus = status;
        teacher.VerifiedAtUtc = status == TeacherVerificationStatus.Verified ? clock.UtcNow : null;
        await db.SaveChangesAsync(cancellationToken);
        LogChanged(logger, account.UserId, previous, status);
        return status;
    }

    [LoggerMessage(EventId = 2011, EventName = "teacher.verification.changed", Level = LogLevel.Warning,
        Message = "Teacher {UserId} verification changed from {Previous} to {Status} by an operator")]
    private static partial void LogChanged(ILogger logger, Guid userId, TeacherVerificationStatus previous, TeacherVerificationStatus status);
}
