using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Courses;
using ETutor.Application.Enrollments;
using ETutor.Application.Learning;
using ETutor.Application.Progress;
using ETutor.Application.Videos;
using ETutor.Domain.Progress;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class ProgressTests(ApiFactory factory)
{
    private sealed record Setup(PublishedCourse Course, HttpClient Student, Guid EnrollmentId);

    /// <summary>A published course (one lesson) and a student whose enrollment the teacher approved.</summary>
    private async Task<Setup> ApprovedStudentAsync()
    {
        var course = await factory.PublishedCourseAsync();
        var student = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        var enrollment = await student.ReadOkAsync<MyEnrollmentDto>(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)));
        await course.TeacherClient.ReadOkAsync<TeacherEnrollmentDto>(
            await course.TeacherClient.PostAsJsonAsync($"/api/v1/teacher/enrollments/{enrollment.Id}/approve", new DecisionRequest(null)));
        return new Setup(course, student, enrollment.Id);
    }

    private static async Task<ResourceDto> AddVideoAsync(PublishedCourse course, string assetId, bool required = true) =>
        (await course.TeacherClient.ReadOkAsync<LessonDetailDto>(await course.TeacherClient.PostAsJsonAsync(
            $"/api/v1/teacher/lessons/{course.LessonId}/resources/video", new VideoResourceRequest(assetId, null, required))))
        .Resources[^1];

    private static async Task<ResourceDto> AddLinkAsync(PublishedCourse course, bool required = true) =>
        (await course.TeacherClient.ReadOkAsync<LessonDetailDto>(await course.TeacherClient.PostAsJsonAsync(
            $"/api/v1/teacher/lessons/{course.LessonId}/resources/link", new LinkResourceRequest("Worksheet", "https://example.com/sheet", required))))
        .Resources[^1];

    private static Task<HttpResponseMessage> ReportAsync(HttpClient student, Guid resourceId, int position, int? duration, params (int From, int To)[] segments) =>
        student.PostAsJsonAsync(
            $"/api/v1/learning/resources/{resourceId}/progress",
            new VideoProgressReport([.. segments.Select(segment => new WatchedSegment(segment.From, segment.To))], position, duration));

    [Fact]
    public async Task OpeningALesson_StartsIt_ButNeverCompletesIt()
    {
        var setup = await ApprovedStudentAsync();

        var progress = await setup.Student.ReadOkAsync<LessonProgressDto>(
            await setup.Student.PostAsync($"/api/v1/learning/lessons/{setup.Course.LessonId}/open", null));

        Assert.Equal(LessonProgressStatus.InProgress, progress.Status);
        Assert.Null(progress.CompletedAtUtc);
        var mine = Assert.Single(await setup.Student.ReadOkAsync<List<MyEnrollmentDto>>(await setup.Student.GetAsync("/api/v1/learning/enrollments")));
        Assert.Equal((0, 1), (mine.CompletedLessons, mine.TotalLessons));
    }

    [Fact]
    public async Task WatchingNinetyPercentOfTheRequiredVideo_CompletesTheLesson_AndEveryViewSeesIt()
    {
        var setup = await ApprovedStudentAsync();
        var video = await AddVideoAsync(setup.Course, FakeVideoProvider.NewId()); // 600 s

        var half = await setup.Student.ReadOkAsync<LessonProgressDto>(await ReportAsync(setup.Student, video.Id, 300, 600, (0, 300)));
        Assert.Equal((50m, false, LessonProgressStatus.InProgress), (half.Resources.Single().CoveragePercent, half.Resources.Single().IsCompleted, half.Status));

        var done = await setup.Student.ReadOkAsync<LessonProgressDto>(await ReportAsync(setup.Student, video.Id, 540, 600, (300, 540)));
        Assert.Equal((90m, true, 540), (done.Resources.Single().CoveragePercent, done.Resources.Single().IsCompleted, done.Resources.Single().PositionSeconds));
        Assert.Equal(LessonProgressStatus.Completed, done.Status);

        // Course outline, "My learning" and the teacher's student list all agree.
        var course = await setup.Student.ReadOkAsync<StudentCourseDto>(await setup.Student.GetAsync($"/api/v1/learning/courses/{setup.Course.CourseId}"));
        Assert.Equal(LessonProgressStatus.Completed, course.Units!.Single().Lessons.Single().Status);
        Assert.Equal((1, 1), (course.CompletedLessons, course.TotalLessons));
        var students = await setup.Course.TeacherClient.ReadOkAsync<PagedResultEnvelope<TeacherEnrollmentDto>>(
            await setup.Course.TeacherClient.GetAsync($"/api/v1/teacher/enrollments?courseId={setup.Course.CourseId}&status=Approved"));
        var row = Assert.Single(students.Items);
        Assert.Equal((1, 1), (row.CompletedLessons, row.TotalLessons));
        Assert.NotNull(row.LastActivityAtUtc);

        // One day of activity with the watched time and the completed lesson.
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var day = await db.DailyActivity.SingleAsync(item => item.EnrollmentId == setup.EnrollmentId);
        Assert.Equal((540, (short)1), (day.ActiveSeconds, day.LessonsCompleted));
    }

    [Fact]
    public async Task RewatchingAndSeeking_DoNotInflateCoverage()
    {
        var setup = await ApprovedStudentAsync();
        var video = await AddVideoAsync(setup.Course, FakeVideoProvider.NewId());

        await ReportAsync(setup.Student, video.Id, 300, 600, (0, 300));
        await ReportAsync(setup.Student, video.Id, 300, 600, (0, 300));
        var progress = await setup.Student.ReadOkAsync<LessonProgressDto>(await ReportAsync(setup.Student, video.Id, 120, 600, (100, 200)));

        Assert.Equal((50m, 120), (progress.Resources.Single().CoveragePercent, progress.Resources.Single().PositionSeconds));
        Assert.Equal(LessonProgressStatus.InProgress, progress.Status);
    }

    [Fact]
    public async Task ALessonNeedsAllItsRequiredResources_OptionalOnesDontCount()
    {
        var setup = await ApprovedStudentAsync();
        var video = await AddVideoAsync(setup.Course, FakeVideoProvider.NewId());
        var link = await AddLinkAsync(setup.Course);
        await AddLinkAsync(setup.Course, required: false);

        var afterVideo = await setup.Student.ReadOkAsync<LessonProgressDto>(await ReportAsync(setup.Student, video.Id, 600, 600, (0, 600)));
        Assert.Equal(LessonProgressStatus.InProgress, afterVideo.Status);

        var afterLink = await setup.Student.ReadOkAsync<LessonProgressDto>(
            await setup.Student.PostAsync($"/api/v1/learning/resources/{link.Id}/complete", null));
        Assert.Equal(LessonProgressStatus.Completed, afterLink.Status);
        Assert.True(afterLink.Resources.Single(resource => resource.ResourceId == link.Id).IsCompleted);
    }

    [Fact]
    public async Task NotesOnlyLessons_AreMarkedDone_OthersCompleteThroughTheirResources()
    {
        var setup = await ApprovedStudentAsync();
        var completeUrl = $"/api/v1/learning/lessons/{setup.Course.LessonId}/complete";

        var done = await setup.Student.ReadOkAsync<LessonProgressDto>(await setup.Student.PostAsync(completeUrl, null));
        Assert.Equal(LessonProgressStatus.Completed, done.Status);

        var other = await ApprovedStudentAsync();
        await AddLinkAsync(other.Course);
        await CourseScenario.AssertErrorAsync(
            await other.Student.PostAsync($"/api/v1/learning/lessons/{other.Course.LessonId}/complete", null),
            HttpStatusCode.UnprocessableEntity, "progress.required_resources_pending");
    }

    [Fact]
    public async Task OnlyApprovedStudentsRecordProgress()
    {
        var course = await factory.PublishedCourseAsync();
        var video = await AddVideoAsync(course, FakeVideoProvider.NewId());
        var pending = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        await pending.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null));

        Assert.Equal(HttpStatusCode.NotFound, (await pending.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/open", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ReportAsync(pending, video.Id, 10, 600, (0, 10))).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await course.TeacherClient.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/open", null)).StatusCode);
    }

    [Fact]
    public async Task ImplausibleOrMisdirectedReports_AreRefused()
    {
        var setup = await ApprovedStudentAsync();
        var video = await AddVideoAsync(setup.Course, FakeVideoProvider.NewId());
        var link = await AddLinkAsync(setup.Course);

        await CourseScenario.AssertErrorAsync(await ReportAsync(setup.Student, video.Id, 700, 600, (0, 700)), HttpStatusCode.BadRequest, "common.validation_failed");
        await CourseScenario.AssertErrorAsync(await ReportAsync(setup.Student, video.Id, 5, 600, (10, 5)), HttpStatusCode.BadRequest, "common.validation_failed");
        await CourseScenario.AssertErrorAsync(await ReportAsync(setup.Student, link.Id, 5, 600, (0, 5)), HttpStatusCode.UnprocessableEntity, "progress.not_a_video");
        await CourseScenario.AssertErrorAsync(
            await setup.Student.PostAsync($"/api/v1/learning/resources/{video.Id}/complete", null),
            HttpStatusCode.UnprocessableEntity, "progress.video_completes_by_watching");
    }

    [Fact]
    public async Task WithoutAProviderDuration_ThePlayersDurationIsUsed()
    {
        var setup = await ApprovedStudentAsync();
        var assetId = FakeVideoProvider.NewId("nodur");
        var video = await AddVideoAsync(setup.Course, assetId);

        await CourseScenario.AssertErrorAsync(await ReportAsync(setup.Student, video.Id, 30, null, (0, 30)), HttpStatusCode.BadRequest, "progress.duration_unknown");
        var progress = await setup.Student.ReadOkAsync<LessonProgressDto>(await ReportAsync(setup.Student, video.Id, 30, 300, (0, 30)));

        Assert.Equal(10m, progress.Resources.Single().CoveragePercent);
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.Equal(300, await db.VideoAssets.Where(item => item.ProviderAssetId == assetId).Select(item => item.DurationSeconds).SingleAsync());
    }

    /// <summary>The paged-list shape (items only) for reading teacher lists.</summary>
    private sealed record PagedResultEnvelope<T>(IReadOnlyList<T> Items);
}
