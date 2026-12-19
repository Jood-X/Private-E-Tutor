using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Users;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Users;

/// <summary>D42: the curriculum is chosen at sign-up; students can't change it, operators can.</summary>
[Collection(ApiTestGroup.Name)]
public sealed class CurriculumLockTests(ApiFactory factory)
{
    private const string MeRoute = "/api/v1/me";
    private const int Cambridge = 8;

    [Fact]
    public async Task Students_CannotChangeTheirCurriculum_ButCanChangeTheirGradeWithinIt()
    {
        var auth = await factory.CreateClient().RegisterStudentAsync();
        var student = factory.Authorized(auth.AccessToken);

        var switching = await student.PutAsJsonAsync(
            $"{MeRoute}/student", new UpdateStudentStudyRequest(Cambridge, AuthClient.CambridgeYear12, null, []));

        Assert.Equal(HttpStatusCode.UnprocessableEntity, switching.StatusCode);
        Assert.Equal("profile.curriculum_locked", (await switching.ReadEnvelopeAsync<object>()).Errors![0].Code);
        var unchanged = (await (await student.GetAsync(MeRoute)).ReadEnvelopeAsync<MeDto>()).Data!.Student!;
        Assert.Equal((AuthClient.Tawjihi, AuthClient.TawjihiGrade12), (unchanged.CurriculumId, unchanged.GradeLevelId));

        var newGrade = await student.PutAsJsonAsync(
            $"{MeRoute}/student", new UpdateStudentStudyRequest(AuthClient.Tawjihi, 111, null, [AuthClient.Physics]));
        Assert.Equal(HttpStatusCode.OK, newGrade.StatusCode);
    }

    [Fact]
    public async Task Operators_MoveAStudentToAnotherCurriculum_AndTheirSubjectsAreCleared()
    {
        var auth = await factory.CreateClient().RegisterStudentAsync();
        using var scope = factory.Services.CreateScope();
        var service = scope.ServiceProvider.GetRequiredService<StudentCurriculumService>();

        var wrongGrade = await service.ChangeAsync(auth.User.Email, Cambridge, AuthClient.TawjihiGrade12, null, CancellationToken.None);
        Assert.False(wrongGrade.IsSuccess);
        Assert.Equal("profile.grade_not_in_curriculum", wrongGrade.Errors[0].Code);

        var unknown = await service.ChangeAsync("nobody@etutor.test", Cambridge, AuthClient.CambridgeYear12, null, CancellationToken.None);
        Assert.Equal("profile.not_found", unknown.Errors[0].Code);

        var moved = await service.ChangeAsync(auth.User.Email, Cambridge, AuthClient.CambridgeYear12, null, CancellationToken.None);
        Assert.True(moved.IsSuccess, string.Join(", ", moved.Errors.Select(error => error.Code)));

        var study = (await (await factory.Authorized(auth.AccessToken).GetAsync(MeRoute)).ReadEnvelopeAsync<MeDto>()).Data!.Student!;
        Assert.Equal((Cambridge, AuthClient.CambridgeYear12), (study.CurriculumId, study.GradeLevelId));
        Assert.Empty(study.SubjectIds);
    }
}
