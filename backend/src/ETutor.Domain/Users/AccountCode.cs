namespace ETutor.Domain.Users;

public enum AccountCodePurpose
{
    VerifyEmail = 1,
    ResetPassword = 2,
}

/// <summary>
/// A short one-time code emailed to the user to prove they control their address (email verification,
/// password reset). Only a salted SHA-256 hash is stored. A code is single-use, expires after
/// <see cref="Lifetime"/> and stops working after <see cref="MaxFailedAttempts"/> wrong guesses.
/// Requesting a new code replaces the previous one of the same purpose.
/// </summary>
public sealed class AccountCode
{
    public const int Digits = 6;
    public const int HashLength = 32;
    public const int MaxFailedAttempts = 5;
    public static readonly TimeSpan Lifetime = TimeSpan.FromMinutes(15);

    /// <summary>Minimum time between two codes of the same purpose for one user.</summary>
    public static readonly TimeSpan ResendCooldown = TimeSpan.FromSeconds(60);

    public Guid Id { get; set; }

    public Guid UserId { get; set; }

    public AccountCodePurpose Purpose { get; set; }

    public required byte[] CodeHash { get; set; }

    public DateTime CreatedAtUtc { get; set; }

    public DateTime ExpiresAtUtc { get; set; }

    public int FailedAttempts { get; set; }

    public DateTime? UsedAtUtc { get; set; }

    public bool IsUsable(DateTime utcNow) =>
        UsedAtUtc is null && ExpiresAtUtc > utcNow && FailedAttempts < MaxFailedAttempts;
}
