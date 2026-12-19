using ETutor.Api.Common;
using ETutor.Application.Users;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>
/// Public settings the app reads before anyone signs in (decision D43): whether teachers can sign up and, in
/// single-teacher mode, the fixed country, curriculum, subject and the teacher whose courses students see.
/// Names follow the Accept-Language header.
/// </summary>
[AllowAnonymous]
[Route(ApiRoutes.V1 + "/app-config")]
public sealed class AppConfigController(SingleTeacherMode singleTeacher) : ApiControllerBase
{
    [HttpGet]
    [ProducesResponseType<ApiResponse<AppConfigDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<AppConfigDto>>> Get(CancellationToken cancellationToken) =>
        OkResponse(await singleTeacher.GetConfigAsync(cancellationToken));
}
