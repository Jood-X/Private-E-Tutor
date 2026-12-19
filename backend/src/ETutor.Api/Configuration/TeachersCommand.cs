using System.Globalization;
using ETutor.Application.Users;
using ETutor.Domain.Users;

namespace ETutor.Api.Configuration;

/// <summary>
/// Operator command for teacher verification (known limitation L10), run on the server with the API's own
/// configuration and database access:
/// <code>
/// dotnet run --project src/ETutor.Api -- teachers list [pending|verified|rejected|all]
/// dotnet run --project src/ETutor.Api -- teachers verify teacher@example.com
/// dotnet run --project src/ETutor.Api -- teachers reject teacher@example.com
/// dotnet run --project src/ETutor.Api -- teachers create teacher@example.com "Display name" [countryCode]
/// </code>
/// <c>create</c> makes a verified teacher account (single-teacher mode, D43) and emails them a password-reset code.
/// </summary>
internal static class TeachersCommand
{
    public const string Name = "teachers";

    public static async Task<int> RunAsync(WebApplication app, IReadOnlyList<string> args)
    {
        await using var scope = app.Services.CreateAsyncScope();
        var service = scope.ServiceProvider.GetRequiredService<TeacherVerificationService>();
        var action = args.Count > 0 ? args[0] : "list";
        switch (action)
        {
            case "list":
                var filter = args.Count > 1 ? args[1] : "pending";
                if (!TryParseFilter(filter, out var status))
                {
                    return Usage();
                }

                var teachers = await service.ListAsync(status, CancellationToken.None);
                Console.WriteLine(teachers.Count == 0 ? $"No {filter} teachers." : $"{teachers.Count} {filter} teacher(s):");
                foreach (var teacher in teachers)
                {
                    var email = teacher.EmailVerified ? teacher.Email : teacher.Email + " (email not confirmed)";
                    Console.WriteLine(string.Create(CultureInfo.InvariantCulture,
                        $"  {teacher.Status,-8} {teacher.CreatedAtUtc:yyyy-MM-dd}  {teacher.DisplayName}  <{email}>  {teacher.Headline}"));
                }

                return 0;

            case "verify" or "reject" when args.Count == 2:
                var target = action == "verify" ? TeacherVerificationStatus.Verified : TeacherVerificationStatus.Rejected;
                var result = await service.SetStatusAsync(args[1], target, CancellationToken.None);
                if (!result.IsSuccess)
                {
                    Console.Error.WriteLine($"Not changed: {result.Errors[0].Message} ({result.Errors[0].Code})");
                    return 1;
                }

                Console.WriteLine($"{args[1]} is now {result.Value}.");
                return 0;

            case "create" when args.Count is 3 or 4:
                var registration = scope.ServiceProvider.GetRequiredService<RegistrationService>();
                var options = scope.ServiceProvider.GetRequiredService<Microsoft.Extensions.Options.IOptions<SingleTeacherOptions>>().Value;
                var countryCode = args.Count == 4 ? args[3] : options.CountryCode;
                var created = await registration.CreateTeacherForOperatorAsync(args[1], args[2], countryCode, CancellationToken.None);
                if (!created.IsSuccess)
                {
                    Console.Error.WriteLine($"Not created: {created.Errors[0].Message} ({created.Errors[0].Code})");
                    return 1;
                }

                Console.WriteLine($"Created verified teacher {args[1]}. A password-reset email was sent: in the app, use");
                Console.WriteLine("\"Forgot password\" with this email to choose a password (it also confirms the email).");
                if (options.Enabled && !string.Equals(options.TeacherEmail, args[1], StringComparison.OrdinalIgnoreCase))
                {
                    Console.WriteLine($"Set SingleTeacher:TeacherEmail to {args[1]} so students see this teacher's courses.");
                }

                return 0;

            default:
                return Usage();
        }
    }

    private static bool TryParseFilter(string filter, out TeacherVerificationStatus? status)
    {
        status = filter switch
        {
            "pending" => TeacherVerificationStatus.Pending,
            "verified" => TeacherVerificationStatus.Verified,
            "rejected" => TeacherVerificationStatus.Rejected,
            _ => null,
        };
        return status is not null || filter == "all";
    }

    private static int Usage()
    {
        Console.Error.WriteLine(
            "Usage: teachers list [pending|verified|rejected|all] | teachers verify <email> | teachers reject <email>"
            + " | teachers create <email> <name> [countryCode]");
        return 2;
    }
}
