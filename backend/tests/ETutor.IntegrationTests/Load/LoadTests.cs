using System.Diagnostics;
using System.Globalization;
using System.Text;
using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;
using Xunit.Abstractions;

namespace ETutor.IntegrationTests.Load;

/// <summary>Runs only when ETUTOR_LOAD=1: the load test takes minutes and fills the test database.</summary>
public sealed class LoadFactAttribute : FactAttribute
{
    public LoadFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("ETUTOR_LOAD") != "1")
        {
            Skip = "Set ETUTOR_LOAD=1 to run the load test (docs/setup.md, Quality gate).";
        }
    }
}

/// <summary>
/// Phase 7b.3: response times of the busiest endpoints with a realistic amount of data, one request at a time and
/// with 16 at once. Runs in process (API + SQL Server, no network), so it measures the server's own work.
/// Writes a Markdown table to ETUTOR_LOAD_REPORT when that is set.
/// </summary>
[Collection(ApiTestGroup.Name)]
public sealed class LoadTests(ApiFactory factory, ITestOutputHelper output)
{
    /// <summary>Slowest acceptable 95th percentile with 16 requests at once.</summary>
    private const double BudgetMilliseconds = 500;

    private const int Concurrency = 16;
    private const int SequentialRequests = 40;
    private const int ConcurrentRequests = 320;

    [LoadFact]
    public async Task HotEndpoints_StayFast_WithARealisticAmountOfData()
    {
        var setup = Stopwatch.StartNew();
        // Other teachers, so discovery has something to filter and page through.
        for (var index = 0; index < 40; index++)
        {
            await factory.PublishedCourseAsync();
        }

        var scenario = await ScaledScenario.BuildAsync(
            factory,
            new ScenarioSize(Courses: 8, LessonsPerCourse: 20, Students: 240, Questions: 30, Bookings: ScaledScenario.MaxBookings),
            parallelism: 8);
        var setupSeconds = setup.Elapsed.TotalSeconds;
        output.WriteLine($"Setup: {setupSeconds:F0} s");

        var rows = new List<string>();
        var overBudget = new List<string>();
        foreach (var (who, path) in Endpoints(scenario))
        {
            var clients = who == "teacher"
                ? [scenario.Teacher]
                : scenario.Students.Select(student => student.Client).ToArray();

            for (var warmUp = 0; warmUp < 3; warmUp++)
            {
                await GetAsync(clients[0], path);
            }

            var sequential = new List<double>();
            for (var index = 0; index < SequentialRequests; index++)
            {
                sequential.Add(await GetAsync(clients[index % clients.Length], path));
            }

            var concurrent = new List<double>();
            var wall = Stopwatch.StartNew();
            await Parallel.ForEachAsync(
                Enumerable.Range(0, ConcurrentRequests),
                new ParallelOptions { MaxDegreeOfParallelism = Concurrency },
                async (index, _) =>
                {
                    var elapsed = await GetAsync(clients[index % clients.Length], path);
                    lock (concurrent)
                    {
                        concurrent.Add(elapsed);
                    }
                });
            var throughput = ConcurrentRequests / wall.Elapsed.TotalSeconds;

            var p95 = Percentile(concurrent, 95);
            rows.Add(string.Create(CultureInfo.InvariantCulture,
                $"| `{Template(path, scenario)}` | {Percentile(sequential, 50):F0} | {Percentile(sequential, 95):F0} | {Percentile(concurrent, 50):F0} | {p95:F0} | {throughput:F0} |"));
            if (p95 > BudgetMilliseconds)
            {
                overBudget.Add($"{path}: p95 {p95:F0} ms");
            }
        }

        var report = new StringBuilder()
            .AppendLine(CultureInfo.InvariantCulture, $"Data: 41 teachers, 48 courses; the measured teacher has 8 courses x 20 lessons, 240 students (1,920 enrollments), a 30-question quiz taken by every student, 4 weekly lesson series. Setup {setupSeconds:F0} s.")
            .AppendLine()
            .AppendLine("| Endpoint | 1 at a time p50 (ms) | p95 | 16 at once p50 (ms) | p95 | Requests/s (16 at once) |")
            .AppendLine("|---|---|---|---|---|---|");
        rows.ForEach(row => report.AppendLine(row));
        output.WriteLine(report.ToString());
        if (Environment.GetEnvironmentVariable("ETUTOR_LOAD_REPORT") is { Length: > 0 } reportPath)
        {
            await File.WriteAllTextAsync(reportPath, report.ToString());
        }

        Assert.True(overBudget.Count == 0, "Over budget:\n" + string.Join("\n", overBudget));
    }

    private static IEnumerable<(string Who, string Path)> Endpoints(ScaledScenario scenario)
    {
        var course = scenario.CourseIds[0];
        var lesson = scenario.FirstCourseLessonIds[0];
        var quiz = scenario.QuizId;
        var student = scenario.Students[0].Id;

        yield return ("student", "/api/v1/teachers?curriculumId=1");
        yield return ("student", "/api/v1/learning/enrollments");
        yield return ("student", $"/api/v1/learning/courses/{course}");
        yield return ("student", $"/api/v1/learning/lessons/{lesson}");
        yield return ("student", $"/api/v1/learning/courses/{course}/assessments");
        yield return ("student", $"/api/v1/learning/courses/{course}/performance");
        yield return ("student", "/api/v1/learning/sessions");
        yield return ("student", "/api/v1/me/export");
        yield return ("teacher", "/api/v1/teacher/courses");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}");
        yield return ("teacher", "/api/v1/teacher/enrollments");
        yield return ("teacher", $"/api/v1/teacher/assessments/{quiz}/results");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/performance");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/performance/students/{student}");
        yield return ("teacher", "/api/v1/teacher/sessions");
    }

    private static async Task<double> GetAsync(HttpClient client, string path)
    {
        var watch = Stopwatch.StartNew();
        var response = await client.GetAsync(path);
        await response.Content.ReadAsByteArrayAsync();
        watch.Stop();
        Assert.True(response.IsSuccessStatusCode, $"{path}: {(int)response.StatusCode}");
        return watch.Elapsed.TotalMilliseconds;
    }

    private static double Percentile(List<double> values, int percentile)
    {
        var sorted = values.Order().ToList();
        var rank = (int)Math.Ceiling(percentile / 100.0 * sorted.Count) - 1;
        return sorted[Math.Clamp(rank, 0, sorted.Count - 1)];
    }

    private static string Template(string path, ScaledScenario scenario) => path
        .Replace(scenario.CourseIds[0].ToString(), "{course}", StringComparison.Ordinal)
        .Replace(scenario.FirstCourseLessonIds[0].ToString(), "{lesson}", StringComparison.Ordinal)
        .Replace(scenario.QuizId.ToString(), "{quiz}", StringComparison.Ordinal)
        .Replace(scenario.Students[0].Id.ToString(), "{student}", StringComparison.Ordinal);
}
