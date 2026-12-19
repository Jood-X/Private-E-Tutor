using Microsoft.Extensions.Logging;

namespace ETutor.Application.Users;

/// <summary>
/// Security and account events (EventId range 2000-2099). Only opaque user IDs are logged:
/// never emails, passwords or tokens.
/// </summary>
internal static partial class UserLog
{
    [LoggerMessage(EventId = 2000, EventName = "auth.registered", Level = LogLevel.Information,
        Message = "Account {UserId} registered as {Role}")]
    public static partial void Registered(ILogger logger, Guid userId, string role);

    [LoggerMessage(EventId = 2001, EventName = "auth.login.succeeded", Level = LogLevel.Information,
        Message = "User {UserId} signed in")]
    public static partial void LoginSucceeded(ILogger logger, Guid userId);

    [LoggerMessage(EventId = 2002, EventName = "auth.login.failed", Level = LogLevel.Warning,
        Message = "Sign-in failed with {ErrorCode}")]
    public static partial void LoginFailed(ILogger logger, string errorCode);

    [LoggerMessage(EventId = 2003, EventName = "auth.refresh.reuse_detected", Level = LogLevel.Warning,
        Message = "Refresh token reuse detected for user {UserId}; token family {FamilyId} revoked")]
    public static partial void RefreshReuseDetected(ILogger logger, Guid userId, Guid familyId);

    [LoggerMessage(EventId = 2004, EventName = "auth.refresh.rejected", Level = LogLevel.Information,
        Message = "Refresh rejected: {Reason}")]
    public static partial void RefreshRejected(ILogger logger, string reason);

    [LoggerMessage(EventId = 2005, EventName = "auth.logout", Level = LogLevel.Information,
        Message = "Token family {FamilyId} signed out")]
    public static partial void LoggedOut(ILogger logger, Guid familyId);

    [LoggerMessage(EventId = 2006, EventName = "auth.code.sent", Level = LogLevel.Information,
        Message = "Sent a {Purpose} code to user {UserId}")]
    public static partial void CodeSent(ILogger logger, Guid userId, ETutor.Domain.Users.AccountCodePurpose purpose);

    [LoggerMessage(EventId = 2007, EventName = "auth.code.rejected", Level = LogLevel.Warning,
        Message = "Rejected a {Purpose} code for user {UserId} ({Reason})")]
    public static partial void CodeRejected(ILogger logger, Guid? userId, ETutor.Domain.Users.AccountCodePurpose purpose, string reason);

    [LoggerMessage(EventId = 2008, EventName = "auth.email.verified", Level = LogLevel.Information,
        Message = "User {UserId} verified their email")]
    public static partial void EmailVerified(ILogger logger, Guid userId);

    [LoggerMessage(EventId = 2009, EventName = "auth.password.reset", Level = LogLevel.Information,
        Message = "User {UserId} reset their password; {Revoked} sessions signed out")]
    public static partial void PasswordReset(ILogger logger, Guid userId, int revoked);

    [LoggerMessage(EventId = 2010, EventName = "auth.email.failed", Level = LogLevel.Error,
        Message = "Could not send a {Purpose} email to user {UserId}")]
    public static partial void EmailFailed(ILogger logger, Exception exception, Guid userId, ETutor.Domain.Users.AccountCodePurpose purpose);
}
