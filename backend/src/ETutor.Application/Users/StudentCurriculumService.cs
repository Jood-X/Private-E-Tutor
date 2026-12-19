using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Users;

/// <summary>
/// Changes a student's curriculum for an operator (decision D42), used by the <c>students</c> command of the API tool.
/// Students choose their curriculum at sign-up and can't change it in the app; this is for the rare student who really
/// moves to another school system. The new curriculum must be offered in the student's country, and the grade and
/// stream must belong to it. Subjects are cleared so the student picks them again in the app. Every change is logged.
/// </summary>
public sealed partial class StudentCurriculumService(
    IAppDbContext db,
    IIdentityService identity,
    StudyPlanRules studyPlan,
    ILogger<StudentCurriculumService> logger)
{
    public async Task<Result<string>> ChangeAsync(
        string email, int curriculumId, int gradeLevelId, int? streamId, CancellationToken cancellationToken)
    {
        var account = await identity.FindByEmailAsync(email, cancellationToken);
        if (account is null || !account.Roles.Contains(RoleNames.Student))
        {
            return Error.NotFound(ErrorCodes.Profile.NotFound, "No student account has this email.");
        }

        var student = await db.StudentProfiles
            .Include(profile => profile.Subjects)
            .Include(profile => profile.User)
            .FirstAsync(profile => profile.UserId == account.UserId, cancellationToken);
        var planErrors = await studyPlan.ValidateAsync(
            student.User!.CountryId, curriculumId, gradeLevelId, streamId, [], cancellationToken);
        if (planErrors.Count > 0)
        {
            return Result<string>.Failure(planErrors);
        }

        var previous = student.CurriculumId;
        student.CurriculumId = curriculumId;
        student.GradeLevelId = gradeLevelId;
        student.StreamId = streamId;
        student.Subjects.Clear();
        await db.SaveChangesAsync(cancellationToken);

        LogChanged(logger, account.UserId, previous, curriculumId);
        return await db.Curricula.Where(curriculum => curriculum.Id == curriculumId)
            .Select(curriculum => curriculum.Code)
            .FirstAsync(cancellationToken);
    }

    [LoggerMessage(EventId = 2012, EventName = "student.curriculum.changed", Level = LogLevel.Warning,
        Message = "Student {UserId} curriculum changed from {Previous} to {Curriculum} by an operator")]
    private static partial void LogChanged(ILogger logger, Guid userId, int previous, int curriculum);
}
