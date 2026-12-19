using System.Net;
using System.Net.Http.Json;
using System.Text.RegularExpressions;
using ETutor.Application.Enrollments;
using ETutor.Application.Users;
using ETutor.Domain.Users;
using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;

namespace ETutor.IntegrationTests.Users;

[Collection(ApiTestGroup.Name)]
public sealed partial class GuardianConsentTests(ApiFactory factory)
{
    [GeneratedRegex(@"/consent/([A-Za-z0-9_\-]+)")]
    private static partial Regex ConsentLink();

    [Fact]
    public async Task UnderEighteen_NeedsAGuardian_WhoAgreesFromTheEmailedLink()
    {
        var course = await factory.PublishedCourseAsync();
        var guardian = AuthClient.UniqueEmail("parent");
        var request = AuthClient.Student() with { IsMinor = true, GuardianEmail = guardian };
        var registered = await factory.CreateClient().RegisterStudentAsync(request);
        Assert.Equal((GuardianConsentStatus.Pending, guardian), (registered.User.GuardianConsent, registered.User.GuardianEmail));

        var student = factory.Authorized(registered.AccessToken);
        await CourseScenario.AssertErrorAsync(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)),
            HttpStatusCode.UnprocessableEntity, "profile.guardian_consent_required");

        var mail = Assert.Single(factory.Emails.To(guardian));
        var token = ConsentLink().Match(mail.TextBody).Groups[1].Value;
        var page = await factory.CreateClient().GetAsync($"/consent/{token}");
        Assert.Equal(HttpStatusCode.OK, page.StatusCode);
        Assert.Contains("Lina", await page.Content.ReadAsStringAsync(), StringComparison.Ordinal);
        Assert.Contains("default-src 'none'", page.Headers.GetValues("Content-Security-Policy").Single(), StringComparison.Ordinal);

        var agreed = await factory.CreateClient().PostAsync($"/consent/{token}", null);
        Assert.Contains("Thank you", await agreed.Content.ReadAsStringAsync(), StringComparison.Ordinal);

        var me = (await (await student.GetAsync("/api/v1/me")).ReadEnvelopeAsync<MeDto>()).Data!;
        Assert.Equal(GuardianConsentStatus.Given, me.GuardianConsent);
        Assert.Equal(HttpStatusCode.Created,
            (await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null))).StatusCode);

        var unknown = await factory.CreateClient().GetAsync("/consent/not-a-real-token");
        Assert.Contains("expired or been replaced", await unknown.Content.ReadAsStringAsync(), StringComparison.Ordinal);
    }

    [Fact]
    public async Task UnderEighteen_RequiresTheGuardiansOwnEmail()
    {
        var email = AuthClient.UniqueEmail("kid");
        var missing = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/register/student",
            AuthClient.Student(email) with { IsMinor = true });
        var same = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/register/student",
            AuthClient.Student(email) with { IsMinor = true, GuardianEmail = email });

        Assert.Equal(HttpStatusCode.BadRequest, missing.StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, same.StatusCode);
    }

    [Fact]
    public async Task AdultStudents_DontNeedConsent()
    {
        var registered = await factory.CreateClient().RegisterStudentAsync();

        Assert.Equal(GuardianConsentStatus.NotRequired, registered.User.GuardianConsent);
    }
}
