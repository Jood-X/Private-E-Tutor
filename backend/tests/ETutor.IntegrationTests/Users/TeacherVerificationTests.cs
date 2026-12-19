using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Users;
using ETutor.Domain.Users;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Users;

[Collection(ApiTestGroup.Name)]
public sealed class TeacherVerificationTests(ApiFactory factory)
{
    [Fact]
    public async Task Operators_VerifyTeachers_OnlyAfterTheyConfirmTheirEmail()
    {
        var registered = await factory.CreateClient().RegisterTeacherAsync();
        var email = registered.User.Email;
        using var scope = factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<TeacherVerificationService>();

        var pending = await service.ListAsync(TeacherVerificationStatus.Pending, CancellationToken.None);
        var listed = Assert.Single(pending, item => item.UserId == registered.User.Id);
        Assert.False(listed.EmailVerified);

        var tooEarly = await service.SetStatusAsync(email, TeacherVerificationStatus.Verified, CancellationToken.None);
        Assert.Equal("teacher.email_not_verified", tooEarly.Errors[0].Code);

        var verify = await factory.Authorized(registered.AccessToken)
            .PostAsJsonAsync("/api/v1/me/email/verify", new VerifyEmailRequest(factory.Emails.LatestCode(email)));
        Assert.Equal(HttpStatusCode.OK, verify.StatusCode);

        // A fresh scope, as each run of the operator command has (the first one cached the unconfirmed account).
        using var later = factory.Services.CreateScope();
        service = later.ServiceProvider.GetRequiredService<TeacherVerificationService>();
        var verified = await service.SetStatusAsync(email, TeacherVerificationStatus.Verified, CancellationToken.None);
        Assert.Equal(TeacherVerificationStatus.Verified, verified.Value);
        var me = await (await factory.Authorized(registered.AccessToken).GetAsync("/api/v1/me")).ReadEnvelopeAsync<MeDto>();
        Assert.Equal(TeacherVerificationStatus.Verified, me.Data!.Teacher!.VerificationStatus);
        Assert.DoesNotContain(await service.ListAsync(TeacherVerificationStatus.Pending, CancellationToken.None),
            item => item.UserId == registered.User.Id);

        var student = await factory.CreateClient().RegisterStudentAsync();
        var notATeacher = await service.SetStatusAsync(student.User.Email, TeacherVerificationStatus.Verified, CancellationToken.None);
        Assert.Equal("teacher.not_found", notATeacher.Errors[0].Code);
    }
}
