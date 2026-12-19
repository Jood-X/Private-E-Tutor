using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;
using Xunit.Abstractions;

namespace ETutor.IntegrationTests.Load;

/// <summary>
/// Phase 7b.3: the busiest endpoints send the same number of SQL commands whether their lists hold one item or four,
/// so nothing queries once per row (N+1). A new hot endpoint belongs in <see cref="Endpoints"/>.
/// </summary>
[Collection(ApiTestGroup.Name)]
public sealed class QueryCountTests(ApiFactory factory, ITestOutputHelper output)
{
    private static IEnumerable<(string Who, string Path)> Endpoints(ScaledScenario scenario)
    {
        var course = scenario.CourseIds[0];
        var lesson = scenario.FirstCourseLessonIds[0];
        var quiz = scenario.QuizId;
        var teacher = scenario.TeacherId;
        var student = scenario.Students[0].Id;

        yield return ("student", "/api/v1/me");
        yield return ("student", "/api/v1/teachers?curriculumId=1");
        yield return ("student", $"/api/v1/teachers/{teacher}");
        yield return ("student", $"/api/v1/teachers/{teacher}/availability");
        yield return ("student", "/api/v1/learning/enrollments");
        yield return ("student", $"/api/v1/learning/courses/{course}");
        yield return ("student", $"/api/v1/learning/lessons/{lesson}");
        yield return ("student", $"/api/v1/learning/courses/{course}/assessments");
        yield return ("student", $"/api/v1/learning/assessments/{quiz}/attempts");
        yield return ("student", $"/api/v1/learning/courses/{course}/performance");
        yield return ("student", "/api/v1/learning/bookings");
        yield return ("student", "/api/v1/learning/sessions");
        yield return ("student", "/api/v1/me/export");

        yield return ("teacher", "/api/v1/teacher/courses");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}");
        yield return ("teacher", $"/api/v1/teacher/lessons/{lesson}");
        yield return ("teacher", "/api/v1/teacher/enrollments");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/topics");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/questions");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/assessments");
        yield return ("teacher", $"/api/v1/teacher/assessments/{quiz}");
        yield return ("teacher", $"/api/v1/teacher/assessments/{quiz}/results");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/performance");
        yield return ("teacher", $"/api/v1/teacher/courses/{course}/performance/students/{student}");
        yield return ("teacher", "/api/v1/teacher/availability");
        yield return ("teacher", "/api/v1/teacher/bookings");
        yield return ("teacher", "/api/v1/teacher/sessions");
    }

    [Fact]
    public async Task HotEndpoints_SendTheSameNumberOfQueries_ForOneItemOrMany()
    {
        var small = await ScaledScenario.BuildAsync(factory, new ScenarioSize(Courses: 1, LessonsPerCourse: 1, Students: 1, Questions: 1, Bookings: 1));
        var large = await ScaledScenario.BuildAsync(factory, new ScenarioSize(Courses: 4, LessonsPerCourse: 4, Students: 4, Questions: 4, Bookings: 4));

        var smallCounts = await CountAsync(small);
        var largeCounts = await CountAsync(large);

        var report = smallCounts.Keys
            .Select(key => $"{key}: {smallCounts[key]} → {largeCounts[key]}")
            .ToList();
        foreach (var line in report)
        {
            output.WriteLine(line);
        }

        Assert.All(smallCounts.Values, count => Assert.True(count > 0, "The SQL counter saw nothing."));
        var growing = smallCounts.Keys.Where(key => largeCounts[key] != smallCounts[key]).ToList();
        Assert.True(growing.Count == 0, "Query counts grow with the data:\n" + string.Join("\n", report));
    }

    /// <summary>Endpoint (by position, the same for both sizes) → SQL commands for one request.</summary>
    private async Task<Dictionary<string, int>> CountAsync(ScaledScenario scenario)
    {
        Dictionary<string, int> counts = [];
        var index = 0;
        foreach (var (who, path) in Endpoints(scenario))
        {
            var client = who == "teacher" ? scenario.Teacher : scenario.Students[0].Client;
            factory.Sql.Reset();
            var response = await client.GetAsync(path);
            Assert.True(response.IsSuccessStatusCode, $"{path}: {(int)response.StatusCode} {await response.Content.ReadAsStringAsync()}");
            counts[$"{index++:00} {who} {Template(path, scenario)}"] = factory.Sql.Count;
        }

        return counts;
    }

    private static string Template(string path, ScaledScenario scenario) => path
        .Replace(scenario.CourseIds[0].ToString(), "{course}", StringComparison.Ordinal)
        .Replace(scenario.FirstCourseLessonIds[0].ToString(), "{lesson}", StringComparison.Ordinal)
        .Replace(scenario.QuizId.ToString(), "{quiz}", StringComparison.Ordinal)
        .Replace(scenario.TeacherId.ToString(), "{teacher}", StringComparison.Ordinal)
        .Replace(scenario.Students[0].Id.ToString(), "{student}", StringComparison.Ordinal);
}
