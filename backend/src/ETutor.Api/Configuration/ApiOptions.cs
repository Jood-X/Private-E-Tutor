using System.ComponentModel.DataAnnotations;

namespace ETutor.Api.Configuration;

/// <summary>User-visible product branding. The product name is provisional, so it lives only in configuration.</summary>
public sealed class BrandingOptions
{
    public const string SectionName = "Branding";

    [Required]
    public string ProductName { get; init; } = string.Empty;
}

/// <summary>
/// Trust X-Forwarded-For/-Proto from these reverse proxies only (known limitation L7). Off by default: with no
/// proxy in front, honouring the header would let any client choose its own IP and dodge rate limits.
/// </summary>
public sealed class ForwardedHeadersSettings
{
    public const string SectionName = "ForwardedHeaders";

    public bool Enabled { get; init; }

    /// <summary>Proxy IP addresses, e.g. "10.0.0.4".</summary>
    public IReadOnlyList<string> KnownProxies { get; init; } = [];

    /// <summary>Proxy networks in CIDR form, e.g. "10.0.0.0/24".</summary>
    public IReadOnlyList<string> KnownNetworks { get; init; } = [];
}

/// <summary>Origins allowed to call the API from a browser. Native mobile apps are unaffected by CORS.</summary>
public sealed class CorsOptions
{
    public const string SectionName = "Cors";

    public IReadOnlyList<string> AllowedOrigins { get; init; } = [];
}

/// <summary>Per-client fixed-window limit applied to every endpoint.</summary>
public sealed class RateLimitingOptions
{
    public const string SectionName = "RateLimiting";

    [Range(1, 100_000)]
    public int PermitLimit { get; init; }

    [Range(1, 3600)]
    public int WindowSeconds { get; init; }

    /// <summary>Per-client limit for credential endpoints (sign-in, registration, refresh) per window.</summary>
    [Range(1, 100_000)]
    public int AuthPermitLimit { get; init; }
}
