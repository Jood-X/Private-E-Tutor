using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Users;
using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Users;

/// <summary>The API in single-teacher mode (D43): Oman, the bilingual curriculum, Mathematics, one teacher.</summary>
public sealed class SingleTeacherApiFactory : ApiFactory
{
    public const string TeacherEmail = "maths.teacher@etutor.test";

    protected override string DatabaseSuffix => "_SingleTeacher";

    protected override void ConfigureSettings(IWebHostBuilder builder)
    {
        builder.UseSetting("SingleTeacher:Enabled", "true");
        builder.UseSetting("SingleTeacher:TeacherEmail", TeacherEmail);
    }
}

[CollectionDefinition(Name)]
public sealed class SingleTeacherTestGroup : ICollectionFixture<SingleTeacherApiFactory>
{
    public const string Name = "single-teacher";
}

[Collection(SingleTeacherTestGroup.Name)]
public sealed class SingleTeacherModeTests(SingleTeacherApiFactory factory)
{
    private const int OmaniBilingual = 11;
    private const int BilingualGrade11 = 1111;
    private const int Mathematics = 1;
    private const int Physics = 2;

    private static RegisterStudentRequest OmaniStudent(int[] subjects, int curriculumId = OmaniBilingual, int gradeId = BilingualGrade11) => new(
        AuthClient.UniqueEmail("omani"), AuthClient.Password, "Maryam", "en", "Asia/Muscat", "OM", curriculumId, gradeId, null, subjects);

    [Fact]
    public async Task OnlyTheConfiguredStudyPlan_CanSignUp_AndTeachersCannot()
    {
        var client = factory.CreateClient();

        var omani = await client.PostAsJsonAsync("/api/v1/auth/register/student", OmaniStudent([Mathematics]));
        Assert.Equal(HttpStatusCode.Created, omani.StatusCode);

        var otherSubject = await client.PostAsJsonAsync("/api/v1/auth/register/student", OmaniStudent([Mathematics, Physics]));
        await CourseScenario.AssertErrorAsync(otherSubject, HttpStatusCode.UnprocessableEntity, "profile.outside_single_teacher");

        var tawjihi = await client.PostAsJsonAsync("/api/v1/auth/register/student", AuthClient.Student());
        await CourseScenario.AssertErrorAsync(tawjihi, HttpStatusCode.UnprocessableEntity, "profile.outside_single_teacher");

        var teacher = await client.PostAsJsonAsync("/api/v1/auth/register/teacher", AuthClient.Teacher());
        await CourseScenario.AssertErrorAsync(teacher, HttpStatusCode.UnprocessableEntity, "auth.teacher_signup_closed");

        // Signed-in students keep exactly the one subject.
        var auth = (await omani.ReadEnvelopeAsync<AuthResponse>()).Data!;
        var addPhysics = await factory.Authorized(auth.AccessToken).PutAsJsonAsync(
            "/api/v1/me/student", new UpdateStudentStudyRequest(OmaniBilingual, BilingualGrade11, null, [Mathematics, Physics]));
        await CourseScenario.AssertErrorAsync(addPhysics, HttpStatusCode.UnprocessableEntity, "profile.outside_single_teacher");
    }

    [Fact]
    public async Task AppConfig_DescribesTheFixedPlan_AndFindsTheTeacherOnceCreated()
    {
        var client = factory.CreateClient();
        client.DefaultRequestHeaders.AcceptLanguage.ParseAdd("en");

        var before = (await (await client.GetAsync("/api/v1/app-config")).ReadEnvelopeAsync<AppConfigDto>()).Data!;
        Assert.False(before.TeacherSignupOpen);
        Assert.Equal(("OM", "Oman", "Asia/Muscat", OmaniBilingual, "Omani Bilingual Schools", Mathematics, "Mathematics"),
            (before.SingleTeacher!.CountryCode, before.SingleTeacher.CountryName, before.SingleTeacher.TimeZoneId,
                before.SingleTeacher.CurriculumId, before.SingleTeacher.CurriculumName, before.SingleTeacher.SubjectId,
                before.SingleTeacher.SubjectName));

        using (var scope = factory.Services.CreateScope())
        {
            var registration = scope.ServiceProvider.GetRequiredService<RegistrationService>();
            var created = await registration.CreateTeacherForOperatorAsync(SingleTeacherApiFactory.TeacherEmail, "Ms. Aisha", "OM", CancellationToken.None);
            Assert.True(created.IsSuccess, string.Join(", ", created.Errors.Select(error => error.Code)));
        }

        Assert.Single(factory.Emails.To(SingleTeacherApiFactory.TeacherEmail)); // the password-reset code
        var after = (await (await client.GetAsync("/api/v1/app-config")).ReadEnvelopeAsync<AppConfigDto>()).Data!;
        Assert.NotNull(after.SingleTeacher!.TeacherId);

        // Verified right away, so students can open the teacher's page.
        var student = (await (await client.PostAsJsonAsync("/api/v1/auth/register/student", OmaniStudent([Mathematics]))).ReadEnvelopeAsync<AuthResponse>()).Data!;
        var page = await factory.Authorized(student.AccessToken).GetAsync($"/api/v1/teachers/{after.SingleTeacher.TeacherId}");
        Assert.Equal(HttpStatusCode.OK, page.StatusCode);
    }
}
