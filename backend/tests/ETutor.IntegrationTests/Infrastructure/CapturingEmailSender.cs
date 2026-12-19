using System.Collections.Concurrent;
using System.Text.RegularExpressions;
using ETutor.Application.Abstractions;

namespace ETutor.IntegrationTests.Infrastructure;

/// <summary>Keeps every email in memory so tests can read the codes (no files, no network).</summary>
public sealed partial class CapturingEmailSender : IEmailSender
{
    private readonly ConcurrentQueue<EmailMessage> messages = new();

    public Task SendAsync(EmailMessage message, CancellationToken cancellationToken)
    {
        messages.Enqueue(message);
        return Task.CompletedTask;
    }

    public IReadOnlyList<EmailMessage> To(string email) =>
        [.. messages.Where(message => string.Equals(message.To, email, StringComparison.OrdinalIgnoreCase))];

    /// <summary>The code in the newest email to <paramref name="email"/>.</summary>
    public string LatestCode(string email)
    {
        var sent = To(email);
        var last = sent.Count > 0 ? sent[^1] : throw new InvalidOperationException($"No email was sent to {email}.");
        return CodePattern().Match(last.TextBody).Groups[1].Value;
    }

    [GeneratedRegex(@"^(\d{6})$", RegexOptions.Multiline)]
    private static partial Regex CodePattern();
}
