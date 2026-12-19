using System.Security.Cryptography;
using System.Text;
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

/// <summary>Product name used in account emails (bound from the "Branding" section).</summary>
public sealed class AccountEmailOptions
{
    public string ProductName { get; set; } = "E-Tutor";
}

/// <summary>
/// Email verification and password reset with emailed one-time codes (decision D21).
/// Responses never reveal whether an email is registered: "forgot password" always succeeds, and a wrong
/// code, an unknown email and an expired code all give the same <c>auth.invalid_code</c> error.
/// </summary>
public sealed class AccountCodeService(
    IAppDbContext db,
    IIdentityService identity,
    IEmailSender email,
    ICurrentUser currentUser,
    ProfileQueries profiles,
    IClock clock,
    IOptions<AccountEmailOptions> options,
    IValidator<ForgotPasswordRequest> forgotValidator,
    IValidator<ResetPasswordRequest> resetValidator,
    IValidator<VerifyEmailRequest> verifyValidator,
    ILogger<AccountCodeService> logger)
{
    /// <summary>Sends a new verification code to the signed-in user. 422 <c>auth.try_again_later</c> within the cooldown.</summary>
    public async Task<Result<bool>> ResendVerificationAsync(CancellationToken cancellationToken)
    {
        var account = await identity.FindActiveAccountAsync(currentUser.RequireUserId(), cancellationToken);
        if (account is null)
        {
            return Error.NotFound(ErrorCodes.Profile.NotFound, "Profile not found.");
        }

        if (account.EmailConfirmed)
        {
            return true;
        }

        return await SendAsync(account, AccountCodePurpose.VerifyEmail, cancellationToken)
            ? true
            : Error.BusinessRule(ErrorCodes.Auth.TryAgainLater, "A code was sent a moment ago. Wait a minute before asking again.");
    }

    /// <summary>Sends the first verification code after registration. Never fails the registration.</summary>
    public async Task SendWelcomeVerificationAsync(IdentityAccount account, CancellationToken cancellationToken) =>
        await SendAsync(account, AccountCodePurpose.VerifyEmail, cancellationToken);

    public async Task<Result<MeDto>> VerifyEmailAsync(VerifyEmailRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await verifyValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<MeDto>.Failure(invalid);
        }

        var account = await identity.FindActiveAccountAsync(currentUser.RequireUserId(), cancellationToken);
        if (account is null)
        {
            return Error.NotFound(ErrorCodes.Profile.NotFound, "Profile not found.");
        }

        if (!account.EmailConfirmed)
        {
            if (!await ConsumeAsync(account.UserId, AccountCodePurpose.VerifyEmail, request.Code, cancellationToken))
            {
                return InvalidCode();
            }

            await identity.ConfirmEmailAsync(account.UserId, cancellationToken);
            UserLog.EmailVerified(logger, account.UserId);
        }

        return await profiles.GetMeAsync(account with { EmailConfirmed = true }, cancellationToken);
    }

    /// <summary>Emails a reset code if the account exists. Always succeeds (no account enumeration).</summary>
    public async Task<Result<bool>> ForgotPasswordAsync(ForgotPasswordRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await forgotValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<bool>.Failure(invalid);
        }

        var account = await identity.FindByEmailAsync(request.Email, cancellationToken);
        if (account is not null)
        {
            await SendAsync(account, AccountCodePurpose.ResetPassword, cancellationToken);
        }

        return true;
    }

    /// <summary>
    /// Sets a new password when the code matches. Signs the user out everywhere (all refresh tokens are
    /// revoked), clears any lockout and confirms the email, since the code proved control of the mailbox.
    /// </summary>
    public async Task<Result<bool>> ResetPasswordAsync(ResetPasswordRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await resetValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<bool>.Failure(invalid);
        }

        var account = await identity.FindByEmailAsync(request.Email, cancellationToken);
        if (account is null)
        {
            UserLog.CodeRejected(logger, null, AccountCodePurpose.ResetPassword, "unknown email");
            return InvalidCode();
        }

        // Check the code without using it up, so a weak new password can be corrected and retried.
        var code = await FindMatchingCodeAsync(account.UserId, AccountCodePurpose.ResetPassword, request.Code, cancellationToken);
        if (code is null)
        {
            return InvalidCode();
        }

        var reset = await identity.ResetPasswordAsync(account.UserId, request.NewPassword, cancellationToken);
        if (!reset.IsSuccess)
        {
            return reset;
        }

        var now = clock.UtcNow;
        await db.AccountCodes.Where(item => item.Id == code.Id)
            .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.UsedAtUtc, now), cancellationToken);
        var revoked = await db.RefreshTokens
            .Where(token => token.UserId == account.UserId && token.RevokedAtUtc == null)
            .ExecuteUpdateAsync(setters => setters.SetProperty(token => token.RevokedAtUtc, now), cancellationToken);
        await identity.ConfirmEmailAsync(account.UserId, cancellationToken);
        UserLog.PasswordReset(logger, account.UserId, revoked);
        return true;
    }

    /// <summary>Creates a code, replacing older ones of the same purpose, and emails it. False within the cooldown.</summary>
    private async Task<bool> SendAsync(IdentityAccount account, AccountCodePurpose purpose, CancellationToken cancellationToken)
    {
        var now = clock.UtcNow;
        var recent = await db.AccountCodes.AnyAsync(
            code => code.UserId == account.UserId && code.Purpose == purpose && code.CreatedAtUtc > now - AccountCode.ResendCooldown,
            cancellationToken);
        if (recent)
        {
            UserLog.CodeRejected(logger, account.UserId, purpose, "cooldown");
            return false;
        }

        await db.AccountCodes.Where(code => code.UserId == account.UserId && code.Purpose == purpose)
            .ExecuteDeleteAsync(cancellationToken);

        var value = RandomNumberGenerator.GetInt32(0, (int)Math.Pow(10, AccountCode.Digits))
            .ToString($"D{AccountCode.Digits}", System.Globalization.CultureInfo.InvariantCulture);
        var id = Guid.NewGuid();
        db.AccountCodes.Add(new AccountCode
        {
            Id = id,
            UserId = account.UserId,
            Purpose = purpose,
            CodeHash = Hash(id, value),
            CreatedAtUtc = now,
            ExpiresAtUtc = now + AccountCode.Lifetime,
        });
        await db.SaveChangesAsync(cancellationToken);

        var language = await db.UserProfiles.AsNoTracking().Where(user => user.Id == account.UserId)
            .Select(user => user.PreferredLanguage).FirstOrDefaultAsync(cancellationToken) ?? "en";
        try
        {
            await email.SendAsync(AccountEmails.Build(account.Email, purpose, value, language, options.Value.ProductName), cancellationToken);
            UserLog.CodeSent(logger, account.UserId, purpose);
        }
        catch (Exception exception) when (exception is not OperationCanceledException)
        {
            // The code stays valid; the user can ask again after the cooldown.
            UserLog.EmailFailed(logger, exception, account.UserId, purpose);
        }

        return true;
    }

    private async Task<bool> ConsumeAsync(Guid userId, AccountCodePurpose purpose, string value, CancellationToken cancellationToken)
    {
        var code = await FindMatchingCodeAsync(userId, purpose, value, cancellationToken);
        if (code is null)
        {
            return false;
        }

        var now = clock.UtcNow;
        var used = await db.AccountCodes.Where(item => item.Id == code.Id && item.UsedAtUtc == null)
            .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.UsedAtUtc, now), cancellationToken);
        return used == 1;
    }

    /// <summary>The usable code if <paramref name="value"/> matches it; a wrong guess counts toward the attempt limit.</summary>
    private async Task<AccountCode?> FindMatchingCodeAsync(
        Guid userId, AccountCodePurpose purpose, string value, CancellationToken cancellationToken)
    {
        var now = clock.UtcNow;
        var code = await db.AccountCodes.AsNoTracking()
            .Where(item => item.UserId == userId && item.Purpose == purpose)
            .OrderByDescending(item => item.CreatedAtUtc)
            .FirstOrDefaultAsync(cancellationToken);
        if (code is null || !code.IsUsable(now))
        {
            UserLog.CodeRejected(logger, userId, purpose, code is null ? "no code" : "not usable");
            return null;
        }

        if (!CryptographicOperations.FixedTimeEquals(code.CodeHash, Hash(code.Id, value.Trim())))
        {
            await db.AccountCodes.Where(item => item.Id == code.Id)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.FailedAttempts, item => item.FailedAttempts + 1), cancellationToken);
            UserLog.CodeRejected(logger, userId, purpose, "wrong code");
            return null;
        }

        return code;
    }

    private static byte[] Hash(Guid codeId, string value) =>
        SHA256.HashData(Encoding.UTF8.GetBytes($"{codeId:N}:{value}"));

    private static Error InvalidCode() =>
        Error.Validation(ErrorCodes.Auth.InvalidCode, "The code is wrong or has expired. Ask for a new one.", "code");
}

internal sealed class ForgotPasswordRequestValidator : AbstractValidator<ForgotPasswordRequest>
{
    public ForgotPasswordRequestValidator() =>
        CredentialRules.Email(RuleFor(request => request.Email));
}

internal sealed class ResetPasswordRequestValidator : AbstractValidator<ResetPasswordRequest>
{
    public ResetPasswordRequestValidator()
    {
        CredentialRules.Email(RuleFor(request => request.Email));
        RuleFor(request => request.Code).NotEmpty().Matches($"^\\s*[0-9]{{{AccountCode.Digits}}}\\s*$");
        CredentialRules.NewPassword(RuleFor(request => request.NewPassword));
    }
}

internal sealed class VerifyEmailRequestValidator : AbstractValidator<VerifyEmailRequest>
{
    public VerifyEmailRequestValidator() =>
        RuleFor(request => request.Code).NotEmpty().Matches($"^\\s*[0-9]{{{AccountCode.Digits}}}\\s*$");
}
