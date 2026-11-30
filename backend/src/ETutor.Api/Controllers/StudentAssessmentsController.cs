using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Assessments;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>
/// Quizzes and mock exams for approved students. Responses never contain the answer key unless the assessment's review
/// policy allows it; scoring happens only here. Attempt responses are private (<c>no-store</c>).
/// </summary>
[Authorize(Policy = Policies.Student)]
[Route(ApiRoutes.V1 + "/learning")]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
public sealed class StudentAssessmentsController(AttemptService attempts) : ApiControllerBase
{
    [HttpGet("courses/{courseId:guid}/assessments")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<StudentAssessmentDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<StudentAssessmentDto>>>> ForCourse(Guid courseId, CancellationToken cancellationToken) =>
        FromResult(await attempts.ListForCourseAsync(courseId, cancellationToken));

    [HttpGet("assessments/{assessmentId:guid}/attempts")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<AttemptSummaryDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<AttemptSummaryDto>>>> MyAttempts(Guid assessmentId, CancellationToken cancellationToken) =>
        FromResult(await attempts.ListMineAsync(assessmentId, cancellationToken));

    /// <summary>Starts an attempt, or resumes the open one. 422 when the assessment isn't open or no attempts are left.</summary>
    [HttpPost("assessments/{assessmentId:guid}/attempts")]
    [ProducesResponseType<ApiResponse<AttemptDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<AttemptDto>>> Start(Guid assessmentId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await attempts.StartAsync(assessmentId, cancellationToken));
    }

    [HttpGet("attempts/{attemptId:guid}")]
    [ProducesResponseType<ApiResponse<AttemptDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<AttemptDto>>> Attempt(Guid attemptId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await attempts.GetAsync(attemptId, cancellationToken));
    }

    /// <summary>Saves the selected options for one question. 422 <c>assessment.time_up</c> after the deadline.</summary>
    [HttpPut("attempts/{attemptId:guid}/answers/{questionId:guid}")]
    [ProducesResponseType<ApiResponse<AttemptDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<AttemptDto>>> Answer(
        Guid attemptId, Guid questionId, AnswerRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await attempts.AnswerAsync(attemptId, questionId, request, cancellationToken));
    }

    [HttpPost("attempts/{attemptId:guid}/submit")]
    [ProducesResponseType<ApiResponse<AttemptDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<AttemptDto>>> Submit(Guid attemptId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await attempts.SubmitAsync(attemptId, cancellationToken));
    }

    private void NoStore() => Response.Headers.CacheControl = "private, no-store";
}
