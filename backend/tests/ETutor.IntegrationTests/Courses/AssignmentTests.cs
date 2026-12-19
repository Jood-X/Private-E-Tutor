using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using ETutor.Application.Assessments;
using ETutor.Application.Courses;
using ETutor.Application.Enrollments;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class AssignmentTests(ApiFactory factory)
{
    private static readonly byte[] TinyPdf = Encoding.ASCII.GetBytes("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n");
    private static readonly byte[] TinyPng = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52];

    private sealed record Scenario(PublishedCourse Course, HttpClient Student, Guid EnrollmentId, Guid AssignmentId);

    private static AssignmentRequest Settings(DateTime? due = null, decimal maxPoints = 10m) =>
        new("Lab report", "Describe the experiment.", null, null, null, due, maxPoints);

    private static MultipartFormDataContent Upload(byte[] bytes, string fileName, string contentType)
    {
        var file = new ByteArrayContent(bytes);
        file.Headers.ContentType = new MediaTypeHeaderValue(contentType);
        return new MultipartFormDataContent { { file, "file", fileName } };
    }

    private async Task<HttpClient> ApprovedStudentAsync(PublishedCourse course, Action<Guid>? enrollment = null)
    {
        var student = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        var request = await student.ReadOkAsync<MyEnrollmentDto>(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)));
        await course.TeacherClient.ReadOkAsync<TeacherEnrollmentDto>(
            await course.TeacherClient.PostAsJsonAsync($"/api/v1/teacher/enrollments/{request.Id}/approve", new DecisionRequest(null)));
        enrollment?.Invoke(request.Id);
        return student;
    }

    /// <summary>A published assignment (10 points) and an approved student.</summary>
    private async Task<Scenario> PublishedAssignmentAsync(AssignmentRequest? settings = null)
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        var assignment = await teacher.ReadOkAsync<TeacherAssignmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.CourseId}/assignments", settings ?? Settings()));
        await teacher.ReadOkAsync<TeacherAssignmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assignments/{assignment.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));
        var enrollmentId = Guid.Empty;
        var student = await ApprovedStudentAsync(course, id => enrollmentId = id);
        return new Scenario(course, student, enrollmentId, assignment.Id);
    }

    private static Task<HttpResponseMessage> SaveTextAsync(Scenario scenario, string? text) =>
        scenario.Student.PutAsJsonAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission", new SubmissionTextRequest(text));

    private static Task<HttpResponseMessage> AddFileAsync(Scenario scenario, byte[] bytes, string name, string type) =>
        scenario.Student.PostAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/files", Upload(bytes, name, type));

    private static Task<HttpResponseMessage> SubmitAsync(Scenario scenario) =>
        scenario.Student.PostAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/submit", null);

    private static async Task<List<SubmissionSummaryDto>> TeacherListAsync(Scenario scenario) =>
        await scenario.Course.TeacherClient.ReadOkAsync<List<SubmissionSummaryDto>>(
            await scenario.Course.TeacherClient.GetAsync($"/api/v1/teacher/assignments/{scenario.AssignmentId}/submissions"));

    [Fact]
    public async Task FullFlow_DraftHandInGrade_AndTheStudentSeesTheGrade()
    {
        var scenario = await PublishedAssignmentAsync();
        var teacher = scenario.Course.TeacherClient;

        var listed = Assert.Single(await scenario.Student.ReadOkAsync<List<StudentAssignmentSummaryDto>>(
            await scenario.Student.GetAsync($"/api/v1/learning/courses/{scenario.Course.CourseId}/assignments")));
        Assert.Equal((10m, true, (SubmissionStatus?)null), (listed.MaxPoints, listed.AcceptsWork, listed.SubmissionStatus));

        // A draft stays private to the student.
        var draft = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "The ball fell at 9.8 m/s²."));
        Assert.Equal(SubmissionStatus.Draft, draft.Submission!.Status);
        Assert.Empty(await TeacherListAsync(scenario));

        var withFile = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await AddFileAsync(scenario, TinyPng, "graph.png", "application/octet-stream"));
        var file = Assert.Single(withFile.Submission!.Files);
        Assert.Equal(("graph.png", "image/png"), (file.FileName, file.ContentType)); // type from the bytes, not the client

        var submittedResponse = await SubmitAsync(scenario);
        Assert.Contains("no-store", submittedResponse.Headers.CacheControl!.ToString(), StringComparison.Ordinal);
        var submitted = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(submittedResponse);
        Assert.Equal((SubmissionStatus.Submitted, false, (decimal?)null), (submitted.Submission!.Status, submitted.Submission.IsLate, submitted.Submission.Grade));

        // The teacher sees it, opens it and the file, and grades it.
        var row = Assert.Single(await TeacherListAsync(scenario));
        Assert.Equal((SubmissionStatus.Submitted, 1), (row.Status, row.FileCount));
        var download = await teacher.GetAsync($"/api/v1/teacher/submissions/{row.Id}/files/{file.Id}");
        Assert.Equal(HttpStatusCode.OK, download.StatusCode);
        Assert.Equal("image/png", download.Content.Headers.ContentType!.MediaType);
        Assert.Equal(TinyPng, await download.Content.ReadAsByteArrayAsync());

        var graded = await teacher.ReadOkAsync<SubmissionDto>(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/submissions/{row.Id}/grade", new GradeRequest(8.5m, "  Good graph; label the axes.  ")));
        Assert.Equal((SubmissionStatus.Graded, 8.5m, "Good graph; label the axes."), (graded.Status, graded.Grade, graded.Feedback));

        var mine = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(
            await scenario.Student.GetAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}"));
        Assert.Equal((8.5m, "Good graph; label the axes."), (mine.Submission!.Grade, mine.Submission.Feedback));

        // Graded work is final for the student.
        await CourseScenario.AssertErrorAsync(await SaveTextAsync(scenario, "changed"), HttpStatusCode.UnprocessableEntity, "assignment.already_graded");
        await CourseScenario.AssertErrorAsync(
            await scenario.Student.DeleteAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/files/{file.Id}"),
            HttpStatusCode.UnprocessableEntity, "assignment.already_graded");

        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.True(await db.DailyActivity.AnyAsync(day => day.EnrollmentId == scenario.EnrollmentId));
    }

    [Fact]
    public async Task Files_AreCheckedByTheirBytes_LimitedInNumber_AndPrivate()
    {
        var scenario = await PublishedAssignmentAsync();

        await CourseScenario.AssertErrorAsync(
            await AddFileAsync(scenario, Encoding.ASCII.GetBytes("MZ not a pdf"), "notes.pdf", "application/pdf"),
            HttpStatusCode.BadRequest, "assignment.invalid_file");

        StudentAssignmentDto state = null!;
        for (var index = 0; index < AssignmentRules.MaxFiles; index++)
        {
            state = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await AddFileAsync(scenario, TinyPdf, $"page{index}.pdf", "application/pdf"));
        }

        Assert.Equal(AssignmentRules.MaxFiles, state.Submission!.Files.Count);
        await CourseScenario.AssertErrorAsync(
            await AddFileAsync(scenario, TinyPdf, "one-more.pdf", "application/pdf"), HttpStatusCode.UnprocessableEntity, "assignment.too_many_files");

        var first = state.Submission.Files[0];
        var own = await scenario.Student.GetAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/files/{first.Id}");
        Assert.Equal(HttpStatusCode.OK, own.StatusCode);

        // Another student of the same course can't read it, even with the IDs.
        var other = await ApprovedStudentAsync(scenario.Course);
        Assert.Equal(HttpStatusCode.NotFound,
            (await other.GetAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/files/{first.Id}")).StatusCode);

        var removed = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(
            await scenario.Student.DeleteAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}/submission/files/{first.Id}"));
        Assert.Equal(AssignmentRules.MaxFiles - 1, removed.Submission!.Files.Count);
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.False(await db.StoredFiles.AnyAsync(item => item.Id == first.Id));
    }

    [Fact]
    public async Task HandingIn_NeedsContent_LateWorkIsMarked_AndChangesMakeItADraftAgain()
    {
        var scenario = await PublishedAssignmentAsync();
        await CourseScenario.AssertErrorAsync(await SubmitAsync(scenario), HttpStatusCode.UnprocessableEntity, "assignment.empty_submission");
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "   "));
        await CourseScenario.AssertErrorAsync(await SubmitAsync(scenario), HttpStatusCode.UnprocessableEntity, "assignment.empty_submission");

        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "First version"));
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SubmitAsync(scenario));
        Assert.Single(await TeacherListAsync(scenario));

        // Editing handed-in work takes it back to a draft until it's handed in again.
        var edited = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "Second version"));
        Assert.Equal(SubmissionStatus.Draft, edited.Submission!.Status);
        Assert.Empty(await TeacherListAsync(scenario));

        // The due date passes (the teacher moves it into the past); work is still accepted, marked late.
        await scenario.Course.TeacherClient.ReadOkAsync<TeacherAssignmentDto>(await scenario.Course.TeacherClient.PutAsJsonAsync(
            $"/api/v1/teacher/assignments/{scenario.AssignmentId}", Settings(due: DateTime.UtcNow.AddHours(-1))));
        var late = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SubmitAsync(scenario));
        Assert.Equal((SubmissionStatus.Submitted, true, "Second version"), (late.Submission!.Status, late.Submission.IsLate, late.Submission.BodyText));
        Assert.True(Assert.Single(await TeacherListAsync(scenario)).IsLate);
    }

    [Fact]
    public async Task TeacherRules_GradesWithinPoints_StatusAndDelete_AndQuizEndpointsIgnoreAssignments()
    {
        var scenario = await PublishedAssignmentAsync();
        var teacher = scenario.Course.TeacherClient;
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "Answer"));
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SubmitAsync(scenario));
        var row = Assert.Single(await TeacherListAsync(scenario));

        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/submissions/{row.Id}/grade", new GradeRequest(11m, null)),
            HttpStatusCode.BadRequest, "assignment.invalid_grade");
        await teacher.ReadOkAsync<SubmissionDto>(await teacher.PutAsJsonAsync($"/api/v1/teacher/submissions/{row.Id}/grade", new GradeRequest(9m, null)));
        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/assignments/{scenario.AssignmentId}", Settings(maxPoints: 5m)),
            HttpStatusCode.BadRequest, "assignment.invalid_grade");

        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/assignments/{scenario.AssignmentId}/status", new ChangeStatusRequest(ContentStatus.Draft)),
            HttpStatusCode.UnprocessableEntity, "assignment.has_submissions");
        await teacher.ReadOkAsync<TeacherAssignmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assignments/{scenario.AssignmentId}/status", new ChangeStatusRequest(ContentStatus.Archived)));

        // The quiz endpoints don't see assignments, and quizzes can't be created as assignments.
        Assert.Equal(HttpStatusCode.NotFound, (await teacher.GetAsync($"/api/v1/teacher/assessments/{scenario.AssignmentId}")).StatusCode);
        Assert.Empty(await teacher.ReadOkAsync<List<TeacherAssessmentSummaryDto>>(
            await teacher.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/assessments")));
        var asQuiz = new AssessmentRequest(AssessmentKind.Assignment, "x", "", null, null, null, null, null, null, false, false,
            ReviewPolicy.AfterSubmit, AttemptScoring.Highest, null);
        Assert.Equal(HttpStatusCode.BadRequest,
            (await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/assessments", asQuiz)).StatusCode);

        // A draft nobody worked on can be deleted.
        var draft = await teacher.ReadOkAsync<TeacherAssignmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/assignments", Settings()));
        Assert.True(await teacher.ReadOkAsync<bool>(await teacher.DeleteAsync($"/api/v1/teacher/assignments/{draft.Id}")));
    }

    [Fact]
    public async Task Access_OnlyApprovedStudentsAndTheOwningTeacher_ArchivedIsReadOnly()
    {
        var scenario = await PublishedAssignmentAsync();
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SaveTextAsync(scenario, "Answer"));
        await scenario.Student.ReadOkAsync<StudentAssignmentDto>(await SubmitAsync(scenario));
        var row = Assert.Single(await TeacherListAsync(scenario));

        // A student who isn't enrolled, and another teacher, get 404.
        var stranger = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await stranger.GetAsync($"/api/v1/learning/courses/{scenario.Course.CourseId}/assignments")).StatusCode);
        var otherCourse = await factory.PublishedCourseAsync();
        Assert.Equal(HttpStatusCode.NotFound,
            (await otherCourse.TeacherClient.GetAsync($"/api/v1/teacher/submissions/{row.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await scenario.Student.GetAsync($"/api/v1/teacher/submissions/{row.Id}")).StatusCode);

        // Archived: the student who worked on it still sees it, but can't change it.
        await scenario.Course.TeacherClient.ReadOkAsync<TeacherAssignmentDto>(await scenario.Course.TeacherClient.PutAsJsonAsync(
            $"/api/v1/teacher/assignments/{scenario.AssignmentId}/status", new ChangeStatusRequest(ContentStatus.Archived)));
        var archived = await scenario.Student.ReadOkAsync<StudentAssignmentDto>(
            await scenario.Student.GetAsync($"/api/v1/learning/assignments/{scenario.AssignmentId}"));
        Assert.False(archived.AcceptsWork);
        await CourseScenario.AssertErrorAsync(await SaveTextAsync(scenario, "late edit"), HttpStatusCode.UnprocessableEntity, "assessment.not_open");

        // A drafted (unpublished) assignment is invisible to students.
        var hidden = await scenario.Course.TeacherClient.ReadOkAsync<TeacherAssignmentDto>(await scenario.Course.TeacherClient.PostAsJsonAsync(
            $"/api/v1/teacher/courses/{scenario.Course.CourseId}/assignments", Settings()));
        Assert.Equal(HttpStatusCode.NotFound, (await scenario.Student.GetAsync($"/api/v1/learning/assignments/{hidden.Id}")).StatusCode);
    }

    [Fact]
    public async Task InfectedSubmissionFiles_AreRefused()
    {
        var scenario = await PublishedAssignmentAsync();
        var infected = Encoding.ASCII.GetBytes(@"%PDF-1.4 X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*");

        var response = await AddFileAsync(scenario, infected, "homework.pdf", "application/pdf");

        await CourseScenario.AssertErrorAsync(response, HttpStatusCode.BadRequest, "file.infected");
    }
}
