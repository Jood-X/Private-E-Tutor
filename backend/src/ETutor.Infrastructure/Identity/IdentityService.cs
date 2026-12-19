using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using Microsoft.AspNetCore.Identity;

namespace ETutor.Infrastructure.Identity;

/// <summary><see cref="IIdentityService"/> backed by ASP.NET Core Identity (PBKDF2 hashing, lockout, roles).</summary>
internal sealed class IdentityService(UserManager<ApplicationUser> users) : IIdentityService
{
    /// <summary>
    /// Hash checked when the email is unknown, so a failed sign-in takes about as long whether or not
    /// the account exists (reduces account enumeration through timing).
    /// </summary>
    private static readonly Lazy<string> DummyHash = new(() =>
        new PasswordHasher<ApplicationUser>().HashPassword(new ApplicationUser(), Guid.NewGuid().ToString()));

    public async Task<Result<IdentityAccount>> CreateAccountAsync(
        string email, string password, string role, CancellationToken cancellationToken)
    {
        var user = new ApplicationUser { Id = Guid.NewGuid(), UserName = email.Trim(), Email = email.Trim() };
        var created = await users.CreateAsync(user, password);
        if (!created.Succeeded)
        {
            return Result<IdentityAccount>.Failure(MapErrors(created.Errors));
        }

        var roleAdded = await users.AddToRoleAsync(user, role);
        if (!roleAdded.Succeeded)
        {
            throw new InvalidOperationException($"Could not assign role '{role}': {string.Join(", ", roleAdded.Errors.Select(e => e.Code))}");
        }

        return new IdentityAccount(user.Id, user.Email!, [role], user.EmailConfirmed);
    }

    public async Task<Result<IdentityAccount>> CheckCredentialsAsync(string email, string password, CancellationToken cancellationToken)
    {
        var user = await users.FindByEmailAsync(email.Trim());
        if (user is null)
        {
            _ = new PasswordHasher<ApplicationUser>().VerifyHashedPassword(new ApplicationUser(), DummyHash.Value, password);
            return InvalidCredentials();
        }

        if (await users.IsLockedOutAsync(user))
        {
            return LockedOut();
        }

        if (!await users.CheckPasswordAsync(user, password))
        {
            await users.AccessFailedAsync(user);
            return await users.IsLockedOutAsync(user) ? LockedOut() : InvalidCredentials();
        }

        await users.ResetAccessFailedCountAsync(user);
        return await ToAccountAsync(user);
    }

    public async Task<IdentityAccount?> FindActiveAccountAsync(Guid userId, CancellationToken cancellationToken)
    {
        var user = await users.FindByIdAsync(userId.ToString());
        if (user is null || await users.IsLockedOutAsync(user))
        {
            return null;
        }

        return await ToAccountAsync(user);
    }

    public async Task<IdentityAccount?> FindByEmailAsync(string email, CancellationToken cancellationToken)
    {
        var user = await users.FindByEmailAsync(email.Trim());
        return user is null ? null : await ToAccountAsync(user);
    }

    public async Task ConfirmEmailAsync(Guid userId, CancellationToken cancellationToken)
    {
        var user = await users.FindByIdAsync(userId.ToString()) ?? throw new InvalidOperationException("Unknown user.");
        if (user.EmailConfirmed)
        {
            return;
        }

        user.EmailConfirmed = true;
        var updated = await users.UpdateAsync(user);
        if (!updated.Succeeded)
        {
            throw new InvalidOperationException($"Could not confirm email: {string.Join(", ", updated.Errors.Select(e => e.Code))}");
        }
    }

    public async Task<Result<bool>> ResetPasswordAsync(Guid userId, string newPassword, CancellationToken cancellationToken)
    {
        var user = await users.FindByIdAsync(userId.ToString()) ?? throw new InvalidOperationException("Unknown user.");
        foreach (var validator in users.PasswordValidators)
        {
            var valid = await validator.ValidateAsync(users, user, newPassword);
            if (!valid.Succeeded)
            {
                return Result<bool>.Failure(MapErrors(valid.Errors));
            }
        }

        // The emailed code was already checked, so no Identity reset token is needed. One update writes the
        // new hash, a new security stamp and the cleared lockout together.
        user.PasswordHash = users.PasswordHasher.HashPassword(user, newPassword);
        user.LockoutEnd = null;
        user.AccessFailedCount = 0;
        var updated = await users.UpdateSecurityStampAsync(user);
        if (!updated.Succeeded)
        {
            throw new InvalidOperationException($"Could not reset password: {string.Join(", ", updated.Errors.Select(e => e.Code))}");
        }

        return true;
    }

    public async Task EraseAsync(Guid userId, CancellationToken cancellationToken)
    {
        var user = await users.FindByIdAsync(userId.ToString()) ?? throw new InvalidOperationException("Unknown user.");
        var placeholder = $"deleted-{userId:N}@deleted.invalid";
        user.UserName = placeholder;
        user.NormalizedUserName = placeholder.ToUpperInvariant();
        user.Email = placeholder;
        user.NormalizedEmail = placeholder.ToUpperInvariant();
        user.EmailConfirmed = false;
        user.PasswordHash = null;
        user.PhoneNumber = null;
        user.LockoutEnabled = true;
        user.LockoutEnd = DateTimeOffset.MaxValue;
        var updated = await users.UpdateSecurityStampAsync(user);
        if (!updated.Succeeded)
        {
            throw new InvalidOperationException($"Could not erase the account: {string.Join(", ", updated.Errors.Select(e => e.Code))}");
        }
    }

    private async Task<IdentityAccount> ToAccountAsync(ApplicationUser user) =>
        new(user.Id, user.Email!, [.. await users.GetRolesAsync(user)], user.EmailConfirmed);

    private static List<Error> MapErrors(IEnumerable<IdentityError> errors)
    {
        var list = errors.ToList();
        if (list.Any(error => error.Code is nameof(IdentityErrorDescriber.DuplicateEmail) or nameof(IdentityErrorDescriber.DuplicateUserName)))
        {
            return [new Error(ErrorCodes.Auth.EmailTaken, "An account with this email already exists.", ErrorType.Conflict, "email")];
        }

        var passwordErrors = list.Where(error => error.Code.StartsWith("Password", StringComparison.Ordinal)).ToList();
        if (passwordErrors.Count > 0)
        {
            return [Error.Validation(ErrorCodes.Auth.WeakPassword, string.Join(" ", passwordErrors.Select(e => e.Description)), "password")];
        }

        return list.Select(error => Error.Validation(ErrorCodes.Common.ValidationFailed, error.Description, "email")).ToList();
    }

    private static Error InvalidCredentials() =>
        Error.Unauthorized(ErrorCodes.Auth.InvalidCredentials, "The email or password is incorrect.");

    private static Error LockedOut() =>
        Error.Unauthorized(ErrorCodes.Auth.LockedOut, "Too many failed attempts. Try again in a few minutes.");
}
