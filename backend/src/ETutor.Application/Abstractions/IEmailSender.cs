namespace ETutor.Application.Abstractions;

/// <summary>An email ready to send. <see cref="TextBody"/> is always set; <see cref="HtmlBody"/> is optional.</summary>
public sealed record EmailMessage(string To, string Subject, string TextBody, string? HtmlBody, string Language);

/// <summary>
/// Sends email. Development writes messages to a local folder; production uses SMTP with the provider
/// the owner configures at deployment (see docs/setup.md). Implementations must never log the body.
/// </summary>
public interface IEmailSender
{
    Task SendAsync(EmailMessage message, CancellationToken cancellationToken);
}
