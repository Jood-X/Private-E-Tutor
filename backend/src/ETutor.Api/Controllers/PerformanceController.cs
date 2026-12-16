using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Assessments;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>
/// Performance by topic (D32): a student's own results, and the class view for the teacher's own courses. Both are private
/// (<c>no-store</c>); a course the caller can't see answers 404.
/// </summary>
[Route(ApiRoutes.V1)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
public sealed class PerformanceController(PerformanceService performance) : ApiControllerBase
{
    /// <summary>My results in a course I'm approved in, weakest group first.</summary>
    [Authorize(Policy = Policies.Student)]
    [HttpGet("learning/courses/{courseId:guid}/performance")]
    [ProducesResponseType<ApiResponse<CoursePerformanceDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<CoursePerformanceDto>>> Mine(Guid courseId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await performance.MineAsync(courseId, cancellationToken));
    }

    /// <summary>Each group across the approved students, and each student with their weakest group.</summary>
    [Authorize(Policy = Policies.Teacher)]
    [HttpGet("teacher/courses/{courseId:guid}/performance")]
    [ProducesResponseType<ApiResponse<ClassPerformanceDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<ClassPerformanceDto>>> Class(Guid courseId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await performance.ClassAsync(courseId, cancellationToken));
    }

    /// <summary>One approved student's results in the teacher's course.</summary>
    [Authorize(Policy = Policies.Teacher)]
    [HttpGet("teacher/courses/{courseId:guid}/performance/students/{studentId:guid}")]
    [ProducesResponseType<ApiResponse<StudentCoursePerformanceDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<StudentCoursePerformanceDto>>> Student(Guid courseId, Guid studentId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await performance.StudentAsync(courseId, studentId, cancellationToken));
    }
}
