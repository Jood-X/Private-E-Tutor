using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Assessments;
using ETutor.Application.Courses;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>Assignments in the teacher's own courses and grading the work students hand in (other teachers' → 404).</summary>
[Authorize(Policy = Policies.Teacher)]
[Route(ApiRoutes.V1 + "/teacher")]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
public sealed class TeacherAssignmentsController(TeacherAssignmentService assignments) : ApiControllerBase
{
    [HttpGet("courses/{courseId:guid}/assignments")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<TeacherAssignmentSummaryDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<TeacherAssignmentSummaryDto>>>> List(Guid courseId, CancellationToken cancellationToken) =>
        FromResult(await assignments.ListAsync(courseId, cancellationToken));

    [HttpPost("courses/{courseId:guid}/assignments")]
    [ProducesResponseType<ApiResponse<TeacherAssignmentDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TeacherAssignmentDto>>> Create(
        Guid courseId, AssignmentRequest request, CancellationToken cancellationToken) =>
        FromResult(await assignments.CreateAsync(courseId, request, cancellationToken), StatusCodes.Status201Created);

    [HttpGet("assignments/{assignmentId:guid}")]
    [ProducesResponseType<ApiResponse<TeacherAssignmentDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<TeacherAssignmentDto>>> Get(Guid assignmentId, CancellationToken cancellationToken) =>
        FromResult(await assignments.GetAsync(assignmentId, cancellationToken));

    [HttpPut("assignments/{assignmentId:guid}")]
    [ProducesResponseType<ApiResponse<TeacherAssignmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TeacherAssignmentDto>>> Update(
        Guid assignmentId, AssignmentRequest request, CancellationToken cancellationToken) =>
        FromResult(await assignments.UpdateAsync(assignmentId, request, cancellationToken));

    [HttpPut("assignments/{assignmentId:guid}/status")]
    [ProducesResponseType<ApiResponse<TeacherAssignmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<TeacherAssignmentDto>>> ChangeStatus(
        Guid assignmentId, ChangeStatusRequest request, CancellationToken cancellationToken) =>
        FromResult(await assignments.ChangeStatusAsync(assignmentId, request.Status, cancellationToken));

    [HttpDelete("assignments/{assignmentId:guid}")]
    [ProducesResponseType<ApiResponse<bool>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<bool>>> Delete(Guid assignmentId, CancellationToken cancellationToken) =>
        FromResult(await assignments.DeleteAsync(assignmentId, cancellationToken));

    [HttpGet("assignments/{assignmentId:guid}/submissions")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<SubmissionSummaryDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<SubmissionSummaryDto>>>> Submissions(
        Guid assignmentId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.SubmissionsAsync(assignmentId, cancellationToken));
    }

    [HttpGet("submissions/{submissionId:guid}")]
    [ProducesResponseType<ApiResponse<SubmissionDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<SubmissionDto>>> Submission(Guid submissionId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.GetSubmissionAsync(submissionId, cancellationToken));
    }

    [HttpPut("submissions/{submissionId:guid}/grade")]
    [ProducesResponseType<ApiResponse<SubmissionDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<SubmissionDto>>> Grade(
        Guid submissionId, GradeRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await assignments.GradeAsync(submissionId, request, cancellationToken));
    }

    /// <summary>A file the student attached. Answers with the file itself on success; failures use the envelope.</summary>
    [HttpGet("submissions/{submissionId:guid}/files/{fileId:guid}")]
    [Produces("application/pdf", "image/png", "image/jpeg", "application/json")]
    [ProducesResponseType(StatusCodes.Status200OK)]
    public async Task<IActionResult> File(Guid submissionId, Guid fileId, CancellationToken cancellationToken)
    {
        var result = await assignments.OpenFileAsync(submissionId, fileId, cancellationToken);
        if (!result.IsSuccess)
        {
            return FromResult(result).Result!;
        }

        Response.Headers.CacheControl = "private, no-store";
        var file = result.Value;
        return File(file.Content, file.ContentType, file.FileName, enableRangeProcessing: true);
    }
}
