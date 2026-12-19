using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Users;
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Users;

/// <summary>
/// Creates student and teacher accounts. The identity account, profile rows and the first refresh
/// token are written in one transaction, so a failure never leaves a half-created user.
/// </summary>
public sealed class RegistrationService(
    IAppDbContext db,
    IIdentityService identity,
    StudyPlanRules studyPlan,
    TokenIssuer tokenIssuer,
    ProfileQueries profiles,
    AccountCodeService codes,
    GuardianConsentService consents,
    SingleTeacherMode singleTeacher,
    IClock clock,
    IValidator<RegisterStudentRequest> studentValidator,
    IValidator<RegisterTeacherRequest> teacherValidator,
    ILogger<RegistrationService> logger)
{
    public async Task<Result<AuthResponse>> RegisterStudentAsync(RegisterStudentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await studentValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<AuthResponse>.Failure(invalid);
        }

        if (await singleTeacher.CheckStudentAsync(request.CountryCode, request.CurriculumId, request.SubjectIds, cancellationToken) is { } outside)
        {
            return outside;
        }

        var country = await studyPlan.ResolveCountryAsync(request.CountryCode, cancellationToken);
        if (!country.IsSuccess)
        {
            return Result<AuthResponse>.Failure(country.Errors);
        }

        var planErrors = await studyPlan.ValidateAsync(
            country.Value, request.CurriculumId, request.GradeLevelId, request.StreamId, request.SubjectIds, cancellationToken);
        if (planErrors.Count > 0)
        {
            return Result<AuthResponse>.Failure(planErrors);
        }

        var result = await db.ExecuteInTransactionAsync(async ct =>
        {
            var account = await identity.CreateAccountAsync(request.Email, request.Password, RoleNames.Student, ct);
            if (!account.IsSuccess)
            {
                return Result<AuthResponse>.Failure(account.Errors);
            }

            var userId = account.Value.UserId;
            db.UserProfiles.Add(NewProfile(userId, request.DisplayName, request.PreferredLanguage, request.TimeZoneId, country.Value));
            var student = new StudentProfile
            {
                UserId = userId,
                CurriculumId = request.CurriculumId,
                GradeLevelId = request.GradeLevelId,
                StreamId = request.StreamId,
                IsMinor = request.IsMinor,
            };
            foreach (var subjectId in request.SubjectIds)
            {
                student.Subjects.Add(new StudentSubject { StudentId = userId, SubjectId = subjectId });
            }

            db.StudentProfiles.Add(student);
            await db.SaveChangesAsync(ct);
            UserLog.Registered(logger, userId, RoleNames.Student);
            return await SignInAsync(account.Value, ct);
        }, cancellationToken);
        if (result.IsSuccess && request.IsMinor && !string.IsNullOrWhiteSpace(request.GuardianEmail))
        {
            await consents.SendFirstAsync(result.Value.User.Id, request.GuardianEmail.Trim(), cancellationToken);
            result = result.Value with { User = result.Value.User with { GuardianEmail = request.GuardianEmail.Trim() } };
        }

        return await AfterRegistrationAsync(result, cancellationToken);
    }

    public async Task<Result<AuthResponse>> RegisterTeacherAsync(RegisterTeacherRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await teacherValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<AuthResponse>.Failure(invalid);
        }

        // Single-teacher mode: the one teacher's account is created by an operator (teachers create, D43).
        if (singleTeacher.Enabled)
        {
            return Error.BusinessRule(ErrorCodes.Auth.TeacherSignupClosed, "Teacher sign-up is closed.");
        }

        var country = await studyPlan.ResolveCountryAsync(request.CountryCode, cancellationToken);
        if (!country.IsSuccess)
        {
            return Result<AuthResponse>.Failure(country.Errors);
        }

        var result = await db.ExecuteInTransactionAsync(async ct =>
        {
            var account = await identity.CreateAccountAsync(request.Email, request.Password, RoleNames.Teacher, ct);
            if (!account.IsSuccess)
            {
                return Result<AuthResponse>.Failure(account.Errors);
            }

            var userId = account.Value.UserId;
            db.UserProfiles.Add(NewProfile(userId, request.DisplayName, request.PreferredLanguage, request.TimeZoneId, country.Value));

            // New teachers start Pending and stay hidden from discovery until verified (decision D5).
            db.TeacherProfiles.Add(new TeacherProfile { UserId = userId, Headline = request.Headline.Trim() });
            await db.SaveChangesAsync(ct);
            UserLog.Registered(logger, userId, RoleNames.Teacher);
            return await SignInAsync(account.Value, ct);
        }, cancellationToken);
        return await AfterRegistrationAsync(result, cancellationToken);
    }

    /// <summary>
    /// Creates a teacher account for an operator (the <c>teachers create</c> command, D43): already verified and
    /// accepting students, with a random password nobody knows. The teacher gets a password-reset email and chooses
    /// their own password with "Forgot password" in the app (which also confirms their email).
    /// </summary>
    public async Task<Result<Guid>> CreateTeacherForOperatorAsync(
        string email, string displayName, string countryCode, CancellationToken cancellationToken)
    {
        var country = await studyPlan.ResolveCountryAsync(countryCode, cancellationToken);
        if (!country.IsSuccess)
        {
            return Result<Guid>.Failure(country.Errors);
        }

        var timeZoneId = await db.Countries.Where(item => item.Id == country.Value)
            .Select(item => item.DefaultTimeZoneId)
            .FirstAsync(cancellationToken);
        var password = "Set-" + Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(24)) + "a1";
        var result = await db.ExecuteInTransactionAsync(async ct =>
        {
            var account = await identity.CreateAccountAsync(email.Trim(), password, RoleNames.Teacher, ct);
            if (!account.IsSuccess)
            {
                return Result<Guid>.Failure(account.Errors);
            }

            var userId = account.Value.UserId;
            db.UserProfiles.Add(NewProfile(userId, displayName, "en", timeZoneId, country.Value));
            db.TeacherProfiles.Add(new TeacherProfile
            {
                UserId = userId,
                Headline = string.Empty,
                VerificationStatus = TeacherVerificationStatus.Verified,
                VerifiedAtUtc = clock.UtcNow,
                IsAcceptingStudents = true,
            });
            await db.SaveChangesAsync(ct);
            UserLog.Registered(logger, userId, RoleNames.Teacher);
            return Result<Guid>.Success(userId);
        }, cancellationToken);

        if (result.IsSuccess)
        {
            await codes.ForgotPasswordAsync(new ForgotPasswordRequest(email.Trim()), cancellationToken);
        }

        return result;
    }

    /// <summary>Emails the first verification code once the account is committed (D21).</summary>
    private async Task<Result<AuthResponse>> AfterRegistrationAsync(Result<AuthResponse> result, CancellationToken cancellationToken)
    {
        if (result.IsSuccess)
        {
            var user = result.Value.User;
            await codes.SendWelcomeVerificationAsync(new IdentityAccount(user.Id, user.Email, [user.Role]), cancellationToken);
        }

        return result;
    }

    private async Task<Result<AuthResponse>> SignInAsync(IdentityAccount account, CancellationToken cancellationToken)
    {
        var tokens = await tokenIssuer.IssueAsync(account, familyId: Guid.NewGuid(), cancellationToken);
        var me = await profiles.GetMeAsync(account, cancellationToken);
        return me.IsSuccess
            ? new AuthResponse(tokens.Access.Value, tokens.Access.ExpiresAtUtc, tokens.Refresh.Value, tokens.Refresh.ExpiresAtUtc, me.Value)
            : Result<AuthResponse>.Failure(me.Errors);
    }

    private static UserProfile NewProfile(Guid userId, string displayName, string language, string timeZoneId, int countryId) => new()
    {
        Id = userId,
        DisplayName = displayName.Trim(),
        PreferredLanguage = language.ToLowerInvariant(),
        TimeZoneId = timeZoneId,
        CountryId = countryId,
    };
}
