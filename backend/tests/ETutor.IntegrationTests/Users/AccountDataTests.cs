using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Enrollments;
using ETutor.Application.Users;
using ETutor.Domain.Enrollments;
using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;

namespace ETutor.IntegrationTests.Users;

[Collection(ApiTestGroup.Name)]
public sealed class AccountDataTests(ApiFactory factory)
{
    private async Task<(PublishedCourse Course, AuthResponse Student, Guid EnrollmentId)> EnrolledStudentAsync()
    {
        var course = await factory.PublishedCourseAsync();
        var student = await factory.CreateClient().RegisterStudentAsync();
        var client = factory.Authorized(student.AccessToken);
        var enrollment = await client.ReadOkAsync<MyEnrollmentDto>(await client.PostAsJsonAsync(
            $"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest("My phone is 0790000000")));
        await course.TeacherClient.ReadOkAsync<TeacherEnrollmentDto>(await course.TeacherClient.PostAsJsonAsync(
            $"/api/v1/teacher/enrollments/{enrollment.Id}/approve", new DecisionRequest(null)));
        return (course, student, enrollment.Id);
    }

    [Fact]
    public async Task Export_ContainsTheProfileAndLearningRecords()
    {
        var (_, student, _) = await EnrolledStudentAsync();

        var response = await factory.Authorized(student.AccessToken).GetAsync("/api/v1/me/export");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.True(response.Headers.CacheControl?.NoStore);
        var export = (await response.ReadEnvelopeAsync<AccountExportDto>()).Data!;
        Assert.Equal(student.User.Email, export.Profile.Email);
        Assert.Equal("Student", export.Profile.Role);
        var enrollment = Assert.Single(export.Enrollments);
        Assert.Equal((EnrollmentStatus.Approved, "My phone is 0790000000"), (enrollment.Status, enrollment.RequestMessage));
    }

    [Fact]
    public async Task Delete_NeedsThePassword_ThenErasesTheAccount_AndKeepsAnAnonymousRecord()
    {
        var (course, student, enrollmentId) = await EnrolledStudentAsync();
        var client = factory.Authorized(student.AccessToken);

        var wrong = await client.PostAsJsonAsync("/api/v1/me/delete", new DeleteAccountRequest("Not-the-password-1"));
        Assert.Equal(HttpStatusCode.BadRequest, wrong.StatusCode);

        var deleted = await client.PostAsJsonAsync("/api/v1/me/delete", new DeleteAccountRequest(AuthClient.Password));
        Assert.Equal(HttpStatusCode.NoContent, deleted.StatusCode);

        // Nobody can sign in, and the session is gone.
        var login = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new LoginRequest(student.User.Email, AuthClient.Password));
        Assert.Equal(HttpStatusCode.Unauthorized, login.StatusCode);
        var refresh = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(student.RefreshToken));
        Assert.Equal(HttpStatusCode.Unauthorized, refresh.StatusCode);

        // The teacher's record stays, without the name or the message.
        var history = await course.TeacherClient.GetAsync("/api/v1/teacher/enrollments?status=Withdrawn");
        var page = (await history.ReadEnvelopeAsync<ETutor.Application.Common.PagedResult<TeacherEnrollmentDto>>()).Data!;
        var record = Assert.Single(page.Items, item => item.Id == enrollmentId);
        Assert.Equal((AccountDataService.DeletedName, (string?)null), (record.StudentName, record.RequestMessage));

        // The email address can be used again.
        var again = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/register/student", AuthClient.Student(student.User.Email));
        Assert.Equal(HttpStatusCode.Created, again.StatusCode);
    }
}
