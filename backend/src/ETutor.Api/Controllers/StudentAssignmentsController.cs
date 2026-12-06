using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Assessments;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>
/// Assignments for approved students: save text and files as a draft, then hand in. Responses are private
/// (<c>no-store</c>). Grades and feedback appear once the teacher has graded the work.
/// </summary>
[Authorize(Policy = Policies.Student)]
[Route(ApiRoutes.V1 + "/learning")]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
public sealed class StudentAssignmentsController(StudentAssignmentService assignments) : ApiControllerBase
{
    // Room for one file plus the multipart framing.
    private const long MaxUploadRequestBytes = Domain.Assessments.AssignmentRules.MaxFileBytes + (1024 * 1024);

    [HttpGet("courses/{courseId:guid}/assignments")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<StudentAssignmentSummaryDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<StudentAssignmentSummaryDto>>>> ForCourse(
        Guid courseId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.ListForCourseAsync(courseId, cancellationToken));
    }

    [HttpGet("assignments/{assignmentId:guid}")]
    [ProducesResponseType<ApiResponse<StudentAssignmentDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<StudentAssignmentDto>>> Get(Guid assignmentId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.GetAsync(assignmentId, cancellationToken));
    }

    /// <summary>Saves the text of the student's work (a draft until handed in).</summary>
    [HttpPut("assignments/{assignmentId:guid}/submission")]
    [ProducesResponseType<ApiResponse<StudentAssignmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<StudentAssignmentDto>>> SaveText(
        Guid assignmentId, SubmissionTextRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.SaveTextAsync(assignmentId, request, cancellationToken));
    }

    /// <summary>Attaches a PDF, PNG or JPEG (up to 10 MB, 5 files).</summary>
    [HttpPost("assignments/{assignmentId:guid}/submission/files")]
    [RequestSizeLimit(MaxUploadRequestBytes)]
    [RequestFormLimits(MultipartBodyLengthLimit = MaxUploadRequestBytes)]
    [Consumes("multipart/form-data")]
    [ProducesResponseType<ApiResponse<StudentAssignmentDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<StudentAssignmentDto>>> AddFile(
        Guid assignmentId, IFormFile file, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(file);
        NoStore();
        await using var stream = file.OpenReadStream();
        var upload = new SubmissionUpload(file.FileName, file.Length, stream);
        return FromResult(await assignments.AddFileAsync(assignmentId, upload, cancellationToken), StatusCodes.Status201Created);
    }

    [HttpDelete("assignments/{assignmentId:guid}/submission/files/{fileId:guid}")]
    [ProducesResponseType<ApiResponse<StudentAssignmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<StudentAssignmentDto>>> RemoveFile(
        Guid assignmentId, Guid fileId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.RemoveFileAsync(assignmentId, fileId, cancellationToken));
    }

    /// <summary>Hands the work in. 422 when it is empty, graded, or the assignment isn't open.</summary>
    [HttpPost("assignments/{assignmentId:guid}/submission/submit")]
    [ProducesResponseType<ApiResponse<StudentAssignmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<StudentAssignmentDto>>> Submit(Guid assignmentId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.SubmitAsync(assignmentId, cancellationToken));
    }

    [HttpGet("assignments/{assignmentId:guid}/submission/files/{fileId:guid}")]
    [Produces("application/pdf", "image/png", "image/jpeg", "application/json")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public async Task<IActionResult> File(Guid assignmentId, Guid fileId, CancellationToken cancellationToken)
    {
        var result = await assignments.OpenFileAsync(assignmentId, fileId, cancellationToken);
        if (!result.IsSuccess)
        {
            return FromResult(result).Result!;
        }

        Response.Headers.CacheControl = "private, no-store";
        var file = result.Value;
        return File(file.Content, file.ContentType, file.FileName, enableRangeProcessing: true);
    }
}
