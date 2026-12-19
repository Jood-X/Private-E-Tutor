using System.ComponentModel.DataAnnotations;
using System.Net;
using System.Net.Mail;
using System.Net.Mime;
using System.Text;
using ETutor.Application.Abstractions;
using Microsoft.Extensions.Options;

namespace ETutor.Infrastructure.Email;

/// <summary>Where email goes. "Pickup" (development) writes .eml files to a folder; "Smtp" sends through a provider.</summary>
public sealed class EmailOptions
{
    public const string SectionName = "Email";
    public const string PickupMode = "Pickup";
    public const string SmtpMode = "Smtp";

    [Required]
    [RegularExpression("^(Pickup|Smtp)$")]
    public string Mode { get; init; } = PickupMode;

    [Required]
    [EmailAddress]
    public string FromAddress { get; init; } = "no-reply@etutor.local";

    public string FromName { get; init; } = "E-Tutor";

    /// <summary>Folder for <see cref="PickupMode"/>; relative paths are under the app's content root.</summary>
    public string PickupDirectory { get; init; } = "App_Data/emails";

    public SmtpSettings Smtp { get; init; } = new();

    public sealed class SmtpSettings
    {
        public string Host { get; init; } = string.Empty;

        [Range(1, 65535)]
        public int Port { get; init; } = 587;

        /// <summary>Use STARTTLS/TLS. Always true in production.</summary>
        public bool EnableSsl { get; init; } = true;

        public string UserName { get; init; } = string.Empty;

        /// <summary>Secret: set through user secrets or an environment variable, never in appsettings.</summary>
        public string Password { get; init; } = string.Empty;
    }
}

/// <summary>Development sender: each message becomes an .eml file you can open in any mail app.</summary>
internal sealed class PickupFolderEmailSender(IOptions<EmailOptions> options, Microsoft.Extensions.Hosting.IHostEnvironment environment)
    : IEmailSender
{
    public async Task SendAsync(EmailMessage message, CancellationToken cancellationToken)
    {
        var folder = Path.IsPathRooted(options.Value.PickupDirectory)
            ? options.Value.PickupDirectory
            : Path.Combine(environment.ContentRootPath, options.Value.PickupDirectory);
        Directory.CreateDirectory(folder);
        using var mail = SmtpEmailSender.ToMailMessage(message, options.Value);
        using var client = new SmtpClient
        {
            DeliveryMethod = SmtpDeliveryMethod.SpecifiedPickupDirectory,
            PickupDirectoryLocation = folder,
        };
        await client.SendMailAsync(mail, cancellationToken);
    }
}

/// <summary>Production sender: SMTP with TLS, so any provider (SendGrid, Mailgun, Amazon SES, Microsoft 365…) works.</summary>
internal sealed class SmtpEmailSender(IOptions<EmailOptions> options) : IEmailSender
{
    public async Task SendAsync(EmailMessage message, CancellationToken cancellationToken)
    {
        var settings = options.Value.Smtp;
        using var mail = ToMailMessage(message, options.Value);
        using var client = new SmtpClient(settings.Host, settings.Port)
        {
            EnableSsl = settings.EnableSsl,
            DeliveryMethod = SmtpDeliveryMethod.Network,
            Credentials = string.IsNullOrEmpty(settings.UserName) ? null : new NetworkCredential(settings.UserName, settings.Password),
        };
        await client.SendMailAsync(mail, cancellationToken);
    }

    internal static MailMessage ToMailMessage(EmailMessage message, EmailOptions options)
    {
        var mail = new MailMessage
        {
            From = new MailAddress(options.FromAddress, options.FromName, Encoding.UTF8),
            Subject = message.Subject,
            SubjectEncoding = Encoding.UTF8,
            Body = message.TextBody,
            BodyEncoding = Encoding.UTF8,
            IsBodyHtml = false,
        };
        mail.To.Add(new MailAddress(message.To));
        mail.Headers.Add("Content-Language", message.Language);
        if (message.HtmlBody is { } html)
        {
            mail.AlternateViews.Add(AlternateView.CreateAlternateViewFromString(html, Encoding.UTF8, MediaTypeNames.Text.Html));
        }

        return mail;
    }
}
