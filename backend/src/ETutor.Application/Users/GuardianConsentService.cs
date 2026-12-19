using System.Net;
using System.Security.Cryptography;
using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Domain.Users;
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ETutor.Application.Users;

/// <summary>Where emailed links point (the API's public address, e.g. https://api.example.com).</summary>
public sealed class PublicUrlOptions
{
    public const string SectionName = "App";

    public string PublicBaseUrl { get; set; } = "http://localhost:5258";
}

/// <summary>What the guardian's page shows.</summary>
public sealed record ConsentPageModel(string StudentName, string ProductName, string Language, bool AlreadyGiven, bool Expired);

/// <summary>
/// Guardian consent for students under 18 (decision D38). At sign-up an under-18 student names a parent or guardian,
/// who gets an email with a link to a short page in the API where they agree. Until then the student can browse but
/// can't ask to join courses or book lessons. The link is single-purpose, unguessable (256-bit token, stored hashed)
/// and expires after 14 days; the student can send a new one.
/// </summary>
public sealed partial class GuardianConsentService(
    IAppDbContext db,
    IEmailSender email,
    ICurrentUser currentUser,
    IClock clock,
    IOptions<PublicUrlOptions> urls,
    IOptions<AccountEmailOptions> branding,
    IValidator<GuardianConsentRequest> validator,
    ILogger<GuardianConsentService> logger)
{
    public async Task<(GuardianConsentStatus Status, string? GuardianEmail)> StatusAsync(Guid studentId, CancellationToken cancellationToken)
    {
        var isMinor = await db.StudentProfiles.AsNoTracking().Where(student => student.UserId == studentId)
            .Select(student => (bool?)student.IsMinor).FirstOrDefaultAsync(cancellationToken);
        if (isMinor != true)
        {
            return (GuardianConsentStatus.NotRequired, null);
        }

        var latest = await db.GuardianConsents.AsNoTracking().Where(consent => consent.StudentId == studentId)
            .OrderByDescending(consent => consent.ConsentedAtUtc != null).ThenByDescending(consent => consent.RequestedAtUtc)
            .Select(consent => new { consent.GuardianEmail, consent.ConsentedAtUtc })
            .FirstOrDefaultAsync(cancellationToken);
        return (latest?.ConsentedAtUtc is null ? GuardianConsentStatus.Pending : GuardianConsentStatus.Given, latest?.GuardianEmail);
    }

    /// <summary>Null when the student may join courses and book lessons; otherwise the error to return.</summary>
    public async Task<Error?> EnsureAllowedAsync(Guid studentId, CancellationToken cancellationToken) =>
        (await StatusAsync(studentId, cancellationToken)).Status == GuardianConsentStatus.Pending
            ? Error.BusinessRule(ErrorCodes.Profile.GuardianConsentRequired,
                "A parent or guardian needs to agree before you can join courses or book lessons.")
            : null;

    /// <summary>Sends the first request after registration. Never fails the registration.</summary>
    public Task SendFirstAsync(Guid studentId, string guardianEmail, CancellationToken cancellationToken) =>
        SendAsync(studentId, guardianEmail, cancellationToken);

    /// <summary>The student sends the request again, possibly to another address. 422 within a minute of the last one.</summary>
    public async Task<Result<bool>> ResendAsync(GuardianConsentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await validator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<bool>.Failure(invalid);
        }

        var studentId = currentUser.RequireUserId();
        var status = await StatusAsync(studentId, cancellationToken);
        if (status.Status != GuardianConsentStatus.Pending)
        {
            return true;
        }

        var recent = await db.GuardianConsents.AnyAsync(
            consent => consent.StudentId == studentId && consent.RequestedAtUtc > clock.UtcNow - AccountCode.ResendCooldown, cancellationToken);
        if (recent)
        {
            return Error.BusinessRule(ErrorCodes.Auth.TryAgainLater, "An email was sent a moment ago. Wait a minute before sending another.");
        }

        await SendAsync(studentId, request.GuardianEmail.Trim(), cancellationToken);
        return true;
    }

    public async Task<ConsentPageModel?> PageAsync(string token, CancellationToken cancellationToken)
    {
        var hash = Hash(token);
        var consent = await db.GuardianConsents.AsNoTracking().Where(item => item.TokenHash == hash)
            .Select(item => new
            {
                item.ConsentedAtUtc,
                item.ExpiresAtUtc,
                Name = db.UserProfiles.Where(user => user.Id == item.StudentId).Select(user => user.DisplayName).First(),
                Language = db.UserProfiles.Where(user => user.Id == item.StudentId).Select(user => user.PreferredLanguage).First(),
            })
            .FirstOrDefaultAsync(cancellationToken);
        return consent is null
            ? null
            : new ConsentPageModel(consent.Name, branding.Value.ProductName, consent.Language,
                consent.ConsentedAtUtc is not null, consent.ConsentedAtUtc is null && consent.ExpiresAtUtc <= clock.UtcNow);
    }

    /// <summary>The guardian agreed. Idempotent; false for an unknown or expired link.</summary>
    public async Task<bool> ConfirmAsync(string token, CancellationToken cancellationToken)
    {
        var hash = Hash(token);
        var now = clock.UtcNow;
        var consent = await db.GuardianConsents.FirstOrDefaultAsync(item => item.TokenHash == hash, cancellationToken);
        if (consent is null || (consent.ConsentedAtUtc is null && consent.ExpiresAtUtc <= now))
        {
            return false;
        }

        if (consent.ConsentedAtUtc is null)
        {
            consent.ConsentedAtUtc = now;
            await db.SaveChangesAsync(cancellationToken);
            LogConsented(logger, consent.StudentId);
        }

        return true;
    }

    private async Task SendAsync(Guid studentId, string guardianEmail, CancellationToken cancellationToken)
    {
        var token = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var now = clock.UtcNow;
        await db.GuardianConsents.Where(item => item.StudentId == studentId && item.ConsentedAtUtc == null).ExecuteDeleteAsync(cancellationToken);
        db.GuardianConsents.Add(new GuardianConsent
        {
            Id = Guid.NewGuid(),
            StudentId = studentId,
            GuardianEmail = guardianEmail,
            TokenHash = Hash(token),
            RequestedAtUtc = now,
            ExpiresAtUtc = now + GuardianConsent.LinkLifetime,
        });
        await db.SaveChangesAsync(cancellationToken);

        var student = await db.UserProfiles.AsNoTracking().Where(user => user.Id == studentId)
            .Select(user => new { user.DisplayName, user.PreferredLanguage }).FirstAsync(cancellationToken);
        var link = $"{urls.Value.PublicBaseUrl.TrimEnd('/')}/consent/{token}";
        try
        {
            await email.SendAsync(GuardianEmails.Request(guardianEmail, student.DisplayName, link, student.PreferredLanguage, branding.Value.ProductName),
                cancellationToken);
            LogRequested(logger, studentId);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            LogEmailFailed(logger, exception, studentId);
        }
    }

    private static byte[] Hash(string token) => SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(token ?? string.Empty));

    [LoggerMessage(EventId = 2014, EventName = "consent.requested", Level = LogLevel.Information,
        Message = "Asked a guardian to agree for student {StudentId}")]
    private static partial void LogRequested(ILogger logger, Guid studentId);

    [LoggerMessage(EventId = 2015, EventName = "consent.given", Level = LogLevel.Information,
        Message = "A guardian agreed for student {StudentId}")]
    private static partial void LogConsented(ILogger logger, Guid studentId);

    [LoggerMessage(EventId = 2016, EventName = "consent.email_failed", Level = LogLevel.Error,
        Message = "Could not email the guardian of student {StudentId}")]
    private static partial void LogEmailFailed(ILogger logger, Exception exception, Guid studentId);
}

internal sealed class GuardianConsentRequestValidator : AbstractValidator<GuardianConsentRequest>
{
    public GuardianConsentRequestValidator() => CredentialRules.Email(RuleFor(request => request.GuardianEmail));
}

/// <summary>The guardian's email (English or Arabic, the student's language). The student's name is HTML-encoded.</summary>
internal static class GuardianEmails
{
    public static EmailMessage Request(string to, string studentName, string link, string language, string productName)
    {
        var arabic = string.Equals(language, "ar", StringComparison.OrdinalIgnoreCase);
        var subject = arabic ? $"موافقة على استخدام {studentName} لتطبيق {productName}" : $"Please approve {studentName}'s {productName} account";
        var body = arabic
            ? $"أنشأ {studentName} حسابًا في {productName}، وهو تطبيق للدروس الخصوصية مع معلمين موثّقين. لأنه دون 18 عامًا، نحتاج إلى موافقة أحد الوالدين أو الوصي قبل أن ينضم إلى المساقات أو يحجز الحصص."
            : $"{studentName} created a {productName} account, an app for private lessons with verified teachers. Because they are under 18, a parent or guardian needs to agree before they join courses or book lessons.";
        var action = arabic ? "للموافقة، افتح هذا الرابط:" : "To agree, open this link:";
        var expiry = arabic ? "ينتهي الرابط خلال 14 يومًا. إذا لم تعرف هذا الطالب، تجاهل هذه الرسالة." : "The link expires in 14 days. If you don't know this student, ignore this email.";
        var text = $"{body}\n\n{action}\n{link}\n\n{expiry}\n";
        var html =
            $"<!DOCTYPE html><html lang=\"{(arabic ? "ar" : "en")}\" dir=\"{(arabic ? "rtl" : "ltr")}\"><body style=\"font-family:Arial,sans-serif;color:#0f172a\">" +
            $"<p>{WebUtility.HtmlEncode(body)}</p><p><a href=\"{WebUtility.HtmlEncode(link)}\">{WebUtility.HtmlEncode(action)}</a></p>" +
            $"<p style=\"color:#475569\">{WebUtility.HtmlEncode(expiry)}</p></body></html>";
        return new EmailMessage(to, subject, text, html, arabic ? "ar" : "en");
    }
}
