namespace ETutor.Domain.Users;

public enum GuardianConsentStatus
{
    /// <summary>The student said they are 18 or older.</summary>
    NotRequired,

    /// <summary>Under 18 and the guardian hasn't agreed yet.</summary>
    Pending,

    Given,
}

/// <summary>
/// A request to a parent or guardian to agree that a student under 18 uses the app (decision D38). The guardian
/// gets an emailed link; only a SHA-256 hash of its token is stored. A newer request replaces older ones.
/// </summary>
public sealed class GuardianConsent
{
    public const int GuardianEmailMax = 256;
    public const int HashLength = 32;
    public static readonly TimeSpan LinkLifetime = TimeSpan.FromDays(14);

    public Guid Id { get; set; }

    public Guid StudentId { get; set; }

    public required string GuardianEmail { get; set; }

    public required byte[] TokenHash { get; set; }

    public DateTime RequestedAtUtc { get; set; }

    public DateTime ExpiresAtUtc { get; set; }

    public DateTime? ConsentedAtUtc { get; set; }
}
