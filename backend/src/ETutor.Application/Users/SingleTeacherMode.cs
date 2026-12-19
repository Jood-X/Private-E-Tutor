using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

namespace ETutor.Application.Users;

/// <summary>
/// Single-teacher mode (decision D43): the platform serves one teacher's students in one country, curriculum and
/// subject. Off by default, so the multi-teacher features stay available for later.
/// </summary>
public sealed class SingleTeacherOptions
{
    public const string SectionName = "SingleTeacher";

    public bool Enabled { get; set; }

    /// <summary>ISO code of the only country students sign up in.</summary>
    public string CountryCode { get; set; } = "OM";

    /// <summary>Catalog code of the only curriculum.</summary>
    public string CurriculumCode { get; set; } = "om-bilingual";

    /// <summary>Catalog code of the only subject.</summary>
    public string SubjectCode { get; set; } = "mathematics";

    /// <summary>The teacher's account email; their courses are the ones students see. Empty until the account exists.</summary>
    public string TeacherEmail { get; set; } = string.Empty;
}

/// <summary>What the app needs to know before anyone signs in (public).</summary>
public sealed record AppConfigDto(bool TeacherSignupOpen, SingleTeacherDto? SingleTeacher);

/// <summary>The fixed study plan and the teacher, in single-teacher mode.</summary>
public sealed record SingleTeacherDto(
    string CountryCode,
    string CountryName,
    string TimeZoneId,
    int CurriculumId,
    string CurriculumName,
    int SubjectId,
    string SubjectName,
    Guid? TeacherId);

/// <summary>Resolves the single-teacher settings against the catalog and enforces them at sign-up.</summary>
public sealed class SingleTeacherMode(
    IAppDbContext db,
    IIdentityService identity,
    IRequestLanguage language,
    IOptions<SingleTeacherOptions> options)
{
    private SingleTeacherOptions Settings => options.Value;

    public bool Enabled => Settings.Enabled;

    public async Task<AppConfigDto> GetConfigAsync(CancellationToken cancellationToken)
    {
        if (!Enabled)
        {
            return new AppConfigDto(TeacherSignupOpen: true, SingleTeacher: null);
        }

        var plan = await ResolveAsync(cancellationToken);
        var isoCode = Settings.CountryCode.ToUpperInvariant();
        var country = await db.Countries.AsNoTracking()
            .Where(item => item.IsoCode == isoCode)
            .Select(item => new { item.Name, item.DefaultTimeZoneId })
            .SingleOrDefaultAsync(cancellationToken)
            ?? throw new InvalidOperationException($"SingleTeacher:CountryCode '{Settings.CountryCode}' is not in the catalog.");
        Guid? teacherId = null;
        if (!string.IsNullOrWhiteSpace(Settings.TeacherEmail)
            && await identity.FindByEmailAsync(Settings.TeacherEmail, cancellationToken) is { } account
            && account.Roles.Contains(RoleNames.Teacher))
        {
            teacherId = account.UserId;
        }

        return new AppConfigDto(
            TeacherSignupOpen: false,
            new SingleTeacherDto(
                Settings.CountryCode.ToUpperInvariant(),
                country.Name.Resolve(language.Code),
                country.DefaultTimeZoneId,
                plan.CurriculumId,
                plan.CurriculumName,
                plan.SubjectId,
                plan.SubjectName,
                teacherId));
    }

    /// <summary>A student's study plan must be the configured one: country, curriculum and exactly the one subject.</summary>
    public async Task<Error?> CheckStudentAsync(
        string countryCode, int curriculumId, IReadOnlyCollection<int> subjectIds, CancellationToken cancellationToken)
    {
        if (!Enabled)
        {
            return null;
        }

        var plan = await ResolveAsync(cancellationToken);
        var matches = string.Equals(countryCode, Settings.CountryCode, StringComparison.OrdinalIgnoreCase)
            && curriculumId == plan.CurriculumId
            && subjectIds.Count == 1 && subjectIds.Contains(plan.SubjectId);
        return matches
            ? null
            : Error.BusinessRule(ErrorCodes.Profile.OutsideSingleTeacher, "Sign-up is open only for the configured country, curriculum and subject.");
    }

    /// <summary>In single-teacher mode a student's subjects stay exactly the one configured subject.</summary>
    public async Task<Error?> CheckSubjectsAsync(IReadOnlyCollection<int> subjectIds, CancellationToken cancellationToken)
    {
        if (!Enabled)
        {
            return null;
        }

        var plan = await ResolveAsync(cancellationToken);
        return subjectIds.Count == 1 && subjectIds.Contains(plan.SubjectId)
            ? null
            : Error.BusinessRule(ErrorCodes.Profile.OutsideSingleTeacher, "Only the configured subject can be chosen.");
    }

    private async Task<(int CurriculumId, string CurriculumName, int SubjectId, string SubjectName)> ResolveAsync(
        CancellationToken cancellationToken)
    {
        var curriculum = await db.Curricula.AsNoTracking()
            .Where(item => item.Code == Settings.CurriculumCode)
            .Select(item => new { item.Id, item.Name })
            .SingleOrDefaultAsync(cancellationToken)
            ?? throw new InvalidOperationException($"SingleTeacher:CurriculumCode '{Settings.CurriculumCode}' is not in the catalog.");
        var subject = await db.Subjects.AsNoTracking()
            .Where(item => item.Code == Settings.SubjectCode)
            .Select(item => new { item.Id, item.Name })
            .SingleOrDefaultAsync(cancellationToken)
            ?? throw new InvalidOperationException($"SingleTeacher:SubjectCode '{Settings.SubjectCode}' is not in the catalog.");
        return (curriculum.Id, curriculum.Name.Resolve(language.Code), subject.Id, subject.Name.Resolve(language.Code));
    }
}
