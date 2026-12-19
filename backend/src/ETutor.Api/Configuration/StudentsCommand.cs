using System.Globalization;
using ETutor.Application.Users;

namespace ETutor.Api.Configuration;

/// <summary>
/// Operator command for the rare student who changes school system (decision D42); students can't change their
/// curriculum in the app. Run on the server with the API's own configuration and database access:
/// <code>
/// dotnet run --project src/ETutor.Api -- students set-curriculum student@example.com &lt;curriculumId&gt; &lt;gradeLevelId&gt; [streamId]
/// </code>
/// IDs come from the catalog API (<c>/api/v1/catalog/countries/{code}/curricula</c> and its grade levels and streams).
/// </summary>
internal static class StudentsCommand
{
    public const string Name = "students";

    public static async Task<int> RunAsync(WebApplication app, IReadOnlyList<string> args)
    {
        if (args.Count is < 4 or > 5 || args[0] != "set-curriculum"
            || !TryParse(args[2], out var curriculumId) || !TryParse(args[3], out var gradeLevelId))
        {
            return Usage();
        }

        int? streamId = null;
        if (args.Count == 5)
        {
            if (!TryParse(args[4], out var stream))
            {
                return Usage();
            }

            streamId = stream;
        }

        await using var scope = app.Services.CreateAsyncScope();
        var service = scope.ServiceProvider.GetRequiredService<StudentCurriculumService>();
        var result = await service.ChangeAsync(args[1], curriculumId, gradeLevelId, streamId, CancellationToken.None);
        if (!result.IsSuccess)
        {
            foreach (var error in result.Errors)
            {
                Console.Error.WriteLine($"Not changed: {error.Message} ({error.Code})");
            }

            return 1;
        }

        Console.WriteLine($"{args[1]} now follows {result.Value}. Their subjects were cleared: they choose them again in the app.");
        return 0;
    }

    private static bool TryParse(string value, out int id) =>
        int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out id) && id > 0;

    private static int Usage()
    {
        Console.Error.WriteLine("Usage: students set-curriculum <email> <curriculumId> <gradeLevelId> [streamId]");
        return 2;
    }
}
