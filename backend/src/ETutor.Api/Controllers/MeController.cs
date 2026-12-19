using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Users;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ETutor.Api.Controllers;

/// <summary>The signed-in user's own profile. There is no user ID in these routes by design.</summary>
[Authorize]
[Route(ApiRoutes.V1 + "/me")]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
public sealed class MeController(
    ProfileService profiles, AccountCodeService codes, AccountDataService accountData, GuardianConsentService consents) : ApiControllerBase
{
    [HttpGet]
    [ProducesResponseType<ApiResponse<MeDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<MeDto>>> Get(CancellationToken cancellationToken) =>
        FromResult(await profiles.GetMeAsync(cancellationToken));

    [HttpPut]
    [ProducesResponseType<ApiResponse<MeDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<MeDto>>> Update(UpdateProfileRequest request, CancellationToken cancellationToken) =>
        FromResult(await profiles.UpdateProfileAsync(request, cancellationToken));

    /// <summary>Confirms the email with the emailed code and returns the updated profile. 400 <c>auth.invalid_code</c>.</summary>
    [HttpPost("email/verify")]
    [EnableRateLimiting(Configuration.ServiceCollectionExtensions.AuthRateLimitPolicy)]
    [ProducesResponseType<ApiResponse<MeDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<MeDto>>> VerifyEmail(VerifyEmailRequest request, CancellationToken cancellationToken) =>
        FromResult(await codes.VerifyEmailAsync(request, cancellationToken));

    /// <summary>Emails a new verification code. 422 <c>auth.try_again_later</c> within a minute of the last one.</summary>
    [HttpPost("email/verification-code")]
    [EnableRateLimiting(Configuration.ServiceCollectionExtensions.AuthRateLimitPolicy)]
    [ProducesResponseType(StatusCodes.Status202Accepted)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<IActionResult> SendVerificationCode(CancellationToken cancellationToken)
    {
        var result = await codes.ResendVerificationAsync(cancellationToken);
        return result.IsSuccess ? Accepted() : FromResult(result).Result!;
    }

    /// <summary>Under-18 students: emails the guardian a new consent link (D38). 422 <c>auth.try_again_later</c> within a minute.</summary>
    [HttpPost("guardian-consent")]
    [Authorize(Policy = Policies.Student)]
    [EnableRateLimiting(Configuration.ServiceCollectionExtensions.AuthRateLimitPolicy)]
    [ProducesResponseType(StatusCodes.Status202Accepted)]
    public async Task<IActionResult> RequestGuardianConsent(GuardianConsentRequest request, CancellationToken cancellationToken)
    {
        var result = await consents.ResendAsync(request, cancellationToken);
        return result.IsSuccess ? Accepted() : FromResult(result).Result!;
    }

    /// <summary>Everything the app stores about the caller, as JSON (decision D38).</summary>
    [HttpGet("export")]
    [ProducesResponseType<ApiResponse<AccountExportDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<AccountExportDto>>> Export(CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await accountData.ExportAsync(cancellationToken));
    }

    /// <summary>Deletes the account after checking the password; 204. Every session ends (D38).</summary>
    [HttpPost("delete")]
    [EnableRateLimiting(Configuration.ServiceCollectionExtensions.AuthRateLimitPolicy)]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<IActionResult> Delete(DeleteAccountRequest request, CancellationToken cancellationToken)
    {
        var result = await accountData.DeleteAsync(request, cancellationToken);
        return result.IsSuccess ? NoContent() : FromResult(result).Result!;
    }

    [HttpPut("student")]
    [Authorize(Policy = Policies.Student)]
    [ProducesResponseType<ApiResponse<MeDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
    public async Task<ActionResult<ApiResponse<MeDto>>> UpdateStudy(
    UpdateStudentStudyRequest request, CancellationToken cancellationToken) =>
    FromResult(await profiles.UpdateStudentStudyAsync(request, cancellationToken));

    [HttpPut("teacher")]
    [Authorize(Policy = Policies.Teacher)]
    [ProducesResponseType<ApiResponse<MeDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
    public async Task<ActionResult<ApiResponse<MeDto>>> UpdateTeaching(
        UpdateTeacherProfileRequest request, CancellationToken cancellationToken) =>
        FromResult(await profiles.UpdateTeacherProfileAsync(request, cancellationToken));
}
