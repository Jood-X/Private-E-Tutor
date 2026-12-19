using System.ComponentModel.DataAnnotations;
using ETutor.Api.Common;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.IntegrationTests.Infrastructure;

/// <summary>Endpoints that exist only inside the test host to exercise cross-cutting behavior.</summary>
[Microsoft.AspNetCore.Authorization.AllowAnonymous]
[Route("api/v1/test-only")]
public sealed class TestOnlyController : ApiControllerBase
{
    public const string SecretDetail = "SELECT * FROM Secrets WHERE Password = 'p@ss'";

    [HttpGet("throw")]
    public IActionResult Throw() => throw new InvalidOperationException(SecretDetail + Request.Path);

    /// <summary>The client address the API sees (after any forwarded-headers processing).</summary>
    [HttpGet("client-ip")]
    public ActionResult<ApiResponse<string>> ClientIp() => OkResponse(HttpContext.Connection.RemoteIpAddress?.ToString() ?? "none");

    [HttpPost("echo")]
    public ActionResult<ApiResponse<EchoRequest>> Echo(EchoRequest request) => OkResponse(request);
}

public sealed record EchoRequest([Required] string? Name, [Range(1, 10)] int Count);
