using ETutor.Application.Abstractions;

namespace ETutor.Api.Security;

/// <summary>
/// The web app sends <c>X-Client-Platform: web</c>. A client claiming to be a browser only shortens its own session,
/// so the header needs no trust. No request (server commands) means not a browser.
/// </summary>
internal sealed class HttpClientPlatform(IHttpContextAccessor accessor) : IClientPlatform
{
    public const string HeaderName = "X-Client-Platform";

    public bool IsBrowser =>
        string.Equals(accessor.HttpContext?.Request.Headers[HeaderName].ToString(), "web", StringComparison.OrdinalIgnoreCase);
}
