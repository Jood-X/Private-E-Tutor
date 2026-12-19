using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Users;
using ETutor.IntegrationTests.Infrastructure;

namespace ETutor.IntegrationTests.Users;

[Collection(ApiTestGroup.Name)]
public sealed class AccountCodeTests(ApiFactory factory)
{
    private const string VerifyRoute = "/api/v1/me/email/verify";
    private const string ResendRoute = "/api/v1/me/email/verification-code";
    private const string ForgotRoute = "/api/v1/auth/password/forgot";
    private const string ResetRoute = "/api/v1/auth/password/reset";
    private const string NewPassword = "Fresh-start-2027";

    [Fact]
    public async Task Registration_EmailsACode_ThatVerifiesTheEmailOnce()
    {
        var registered = await factory.CreateClient().RegisterStudentAsync();
        var email = registered.User.Email;
        Assert.False(registered.User.EmailVerified);
        var message = Assert.Single(factory.Emails.To(email));
        Assert.Equal("en", message.Language);
        var code = factory.Emails.LatestCode(email);
        Assert.Matches("^[0-9]{6}$", code);

        var client = factory.Authorized(registered.AccessToken);
        var wrong = await client.PostAsJsonAsync(VerifyRoute, new VerifyEmailRequest(code == "000000" ? "111111" : "000000"));
        Assert.Equal(HttpStatusCode.BadRequest, wrong.StatusCode);
        Assert.Equal("auth.invalid_code", (await wrong.ReadEnvelopeAsync<object>()).Errors![0].Code);

        var right = await client.PostAsJsonAsync(VerifyRoute, new VerifyEmailRequest(code));
        Assert.Equal(HttpStatusCode.OK, right.StatusCode);
        Assert.True((await right.ReadEnvelopeAsync<MeDto>()).Data!.EmailVerified);

        var me = await (await client.GetAsync("/api/v1/me")).ReadEnvelopeAsync<MeDto>();
        Assert.True(me.Data!.EmailVerified);

        // Verified accounts don't get more codes.
        Assert.Equal(HttpStatusCode.Accepted, (await client.PostAsync(ResendRoute, null)).StatusCode);
        Assert.Single(factory.Emails.To(email));
    }

    [Fact]
    public async Task Resend_IsRefusedWithinAMinute_AndArabicUsersGetArabicEmail()
    {
        var registered = await factory.CreateClient().RegisterTeacherAsync();

        var resend = await factory.Authorized(registered.AccessToken).PostAsync(ResendRoute, null);

        Assert.Equal(HttpStatusCode.UnprocessableEntity, resend.StatusCode);
        Assert.Equal("auth.try_again_later", (await resend.ReadEnvelopeAsync<object>()).Errors![0].Code);
        var message = Assert.Single(factory.Emails.To(registered.User.Email));
        Assert.Equal("ar", message.Language);
        Assert.Contains("dir=\"rtl\"", message.HtmlBody, StringComparison.Ordinal);
    }

    [Fact]
    public async Task ForgotPassword_AnswersTheSameForUnknownEmails_AndSendsNothing()
    {
        var unknown = AuthClient.UniqueEmail();

        var response = await factory.CreateClient().PostAsJsonAsync(ForgotRoute, new ForgotPasswordRequest(unknown));
        var reset = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(unknown, "123456", NewPassword));

        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        Assert.Empty(factory.Emails.To(unknown));
        Assert.Equal(HttpStatusCode.BadRequest, reset.StatusCode);
        Assert.Equal("auth.invalid_code", (await reset.ReadEnvelopeAsync<object>()).Errors![0].Code);
    }

    [Fact]
    public async Task ResetPassword_ChangesThePassword_SignsOutEverywhere_AndVerifiesTheEmail()
    {
        var registered = await factory.CreateClient().RegisterStudentAsync();
        var email = registered.User.Email;
        Assert.Equal(HttpStatusCode.Accepted, (await factory.CreateClient().PostAsJsonAsync(ForgotRoute, new ForgotPasswordRequest(email))).StatusCode);
        var code = factory.Emails.LatestCode(email);

        // A weak password is refused without using up the code.
        var weak = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(email, code, "abcdefgh"));
        Assert.Equal(HttpStatusCode.BadRequest, weak.StatusCode);
        Assert.Equal("auth.weak_password", (await weak.ReadEnvelopeAsync<object>()).Errors![0].Code);

        var reset = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(email, code, NewPassword));
        Assert.Equal(HttpStatusCode.NoContent, reset.StatusCode);

        var oldSession = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/refresh", new RefreshRequest(registered.RefreshToken));
        Assert.Equal(HttpStatusCode.Unauthorized, oldSession.StatusCode);
        var oldPassword = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new LoginRequest(email, AuthClient.Password));
        Assert.Equal(HttpStatusCode.Unauthorized, oldPassword.StatusCode);
        var login = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new LoginRequest(email, NewPassword));
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
        Assert.True((await login.ReadEnvelopeAsync<AuthResponse>()).Data!.User.EmailVerified);

        // The code is single-use.
        var again = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(email, code, "Another-pass-99"));
        Assert.Equal(HttpStatusCode.BadRequest, again.StatusCode);
    }

    [Fact]
    public async Task ResetCode_StopsWorkingAfterFiveWrongGuesses()
    {
        var registered = await factory.CreateClient().RegisterStudentAsync();
        var email = registered.User.Email;
        await factory.CreateClient().PostAsJsonAsync(ForgotRoute, new ForgotPasswordRequest(email));
        var code = factory.Emails.LatestCode(email);
        var wrong = code == "999999" ? "888888" : "999999";

        for (var attempt = 0; attempt < 5; attempt++)
        {
            var guess = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(email, wrong, NewPassword));
            Assert.Equal(HttpStatusCode.BadRequest, guess.StatusCode);
        }

        var right = await factory.CreateClient().PostAsJsonAsync(ResetRoute, new ResetPasswordRequest(email, code, NewPassword));
        Assert.Equal(HttpStatusCode.BadRequest, right.StatusCode);
        var login = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new LoginRequest(email, AuthClient.Password));
        Assert.Equal(HttpStatusCode.OK, login.StatusCode);
    }
}
