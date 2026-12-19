using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Assessments;
using ETutor.Domain.Enrollments;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Assessments;

/// <summary>
/// Performance by topic (design section 8, decision D32): every question of every submitted quiz or mock exam attempt in a
/// course, grouped by its topic (falling back to its unit, then its lesson). Computed on read from the attempt snapshot,
/// so there is nothing to keep in sync. Students see only their own results; teachers see their own courses' approved
/// students.
/// </summary>
public sealed class PerformanceService(IAppDbContext db, ICurrentUser currentUser)
{
    /// <summary>The signed-in student's results in a course they're approved in (404 otherwise, like the course itself).</summary>
    public async Task<Result<CoursePerformanceDto>> MineAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        if (!await IsApprovedAsync(courseId, studentId, cancellationToken))
        {
            return CourseNotFound();
        }

        var questions = await AnsweredAsync(courseId, studentId, cancellationToken);
        return ToDto(questions, await NamesAsync(courseId, cancellationToken));
    }

    /// <summary>The class view: each group across all approved students, and each student with their weakest group.</summary>
    public async Task<Result<ClassPerformanceDto>> ClassAsync(Guid courseId, CancellationToken cancellationToken)
    {
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        var students = await db.Enrollments.AsNoTracking()
            .Where(enrollment => enrollment.CourseId == courseId && enrollment.Status == EnrollmentStatus.Approved)
            .Select(enrollment => new
            {
                enrollment.StudentId,
                Name = db.UserProfiles.Where(user => user.Id == enrollment.StudentId).Select(user => user.DisplayName).First(),
            })
            .ToListAsync(cancellationToken);
        var questions = await AnsweredAsync(courseId, studentId: null, cancellationToken);
        var names = await NamesAsync(courseId, cancellationToken);
        var byStudent = questions.ToLookup(question => question.StudentId);

        var groups = PerformanceRules.ByGroup(questions).Select(item =>
        {
            var inGroup = questions.Where(question => PerformanceRules.GroupOf(question.TopicId, question.UnitId, question.LessonId) == item.Group).ToList();
            var perStudent = inGroup.GroupBy(question => question.StudentId).Select(PerformanceRules.Tally).ToList();
            return new ClassGroupDto(
                item.Group.Kind,
                item.Group.Id,
                NameOf(item.Group, names),
                item.Tally.QuestionCount,
                item.Tally.Percent,
                item.Tally.Level,
                perStudent.Count,
                perStudent.Count(tally => tally.Level == PerformanceLevel.NeedsWork));
        }).ToList();

        var summaries = students
            .Select(student =>
            {
                var own = byStudent[student.StudentId].ToList();
                var tally = PerformanceRules.Tally(own);
                var weakest = PerformanceRules.ByGroup(own).FirstOrDefault(item => item.Tally.Level != PerformanceLevel.NotEnoughData);
                return new StudentPerformanceSummaryDto(
                    student.StudentId,
                    student.Name,
                    tally.QuestionCount,
                    tally.QuestionCount == 0 ? null : tally.Percent,
                    tally.Level,
                    weakest.Tally is null ? null : GroupDto(weakest.Group, weakest.Tally, names));
            })
            // Students to look at first: judged ones by score (lowest first), then too little data, then no results.
            .OrderBy(student => student.QuestionCount == 0 ? 2 : student.Level == PerformanceLevel.NotEnoughData ? 1 : 0)
            .ThenBy(student => student.Percent)
            .ThenBy(student => student.Name, StringComparer.CurrentCultureIgnoreCase)
            .ToList();

        var overall = PerformanceRules.Tally(questions);
        return new ClassPerformanceDto(
            students.Count,
            summaries.Count(student => student.QuestionCount > 0),
            overall.QuestionCount,
            overall.QuestionCount == 0 ? null : overall.Percent,
            overall.Level,
            groups,
            summaries);
    }

    /// <summary>One approved student's results in the teacher's course.</summary>
    public async Task<Result<StudentCoursePerformanceDto>> StudentAsync(Guid courseId, Guid studentId, CancellationToken cancellationToken)
    {
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return CourseNotFound();
        }

        if (!await IsApprovedAsync(courseId, studentId, cancellationToken))
        {
            return Error.NotFound(ErrorCodes.Enrollment.NotFound, "Student not found in this course.");
        }

        var name = await db.UserProfiles.Where(user => user.Id == studentId).Select(user => user.DisplayName).FirstAsync(cancellationToken);
        var questions = await AnsweredAsync(courseId, studentId, cancellationToken);
        return new StudentCoursePerformanceDto(studentId, name, ToDto(questions, await NamesAsync(courseId, cancellationToken)));
    }

    /// <summary>
    /// Each question of each submitted attempt in the course by approved students, with what it earned. Unanswered questions
    /// have no answer row and count as wrong with zero points. Attempts still in progress (even past their deadline, until
    /// they are next read and auto-submitted) don't count yet.
    /// </summary>
    private async Task<List<AnsweredQuestion>> AnsweredAsync(Guid courseId, Guid? studentId, CancellationToken cancellationToken)
    {
        var rows = await (
                from item in db.AttemptQuestions.AsNoTracking()
                join attempt in db.Attempts on item.AttemptId equals attempt.Id
                // Left join: an unanswered question has no answer row (the key is attempt + question, so at most one).
                join answer in db.AttemptAnswers
                    on new { item.AttemptId, item.QuestionId } equals new { answer.AttemptId, answer.QuestionId } into answers
                from answer in answers.DefaultIfEmpty()
                where attempt.Status != AttemptStatus.InProgress
                    && (studentId == null || attempt.StudentId == studentId)
                    && db.Assessments.Any(assessment => assessment.Id == attempt.AssessmentId && assessment.CourseId == courseId)
                    && db.Enrollments.Any(enrollment => enrollment.Id == attempt.EnrollmentId && enrollment.Status == EnrollmentStatus.Approved)
                select new
                {
                    attempt.StudentId,
                    item.Question!.TopicId,
                    item.Question.UnitId,
                    item.Question.LessonId,
                    item.Points,
                    PointsAwarded = answer == null ? (decimal?)null : answer.PointsAwarded,
                    IsCorrect = answer == null ? (bool?)null : answer.IsCorrect,
                })
            .ToListAsync(cancellationToken);

        return rows.ConvertAll(row => new AnsweredQuestion(
            row.StudentId,
            row.TopicId,
            row.UnitId,
            row.LessonId,
            row.Points,
            row.PointsAwarded ?? 0m,
            row.IsCorrect ?? false));
    }

    /// <summary>Names of the course's topics, units and lessons, by id.</summary>
    private async Task<Dictionary<Guid, string>> NamesAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var topics = await db.Topics.AsNoTracking().Where(topic => topic.CourseId == courseId)
            .Select(topic => new { topic.Id, Name = topic.Name }).ToListAsync(cancellationToken);
        var units = await db.Units.AsNoTracking().Where(unit => unit.CourseId == courseId)
            .Select(unit => new { unit.Id, Name = unit.Title }).ToListAsync(cancellationToken);
        var lessons = await db.Lessons.AsNoTracking().Where(lesson => lesson.CourseId == courseId)
            .Select(lesson => new { lesson.Id, Name = lesson.Title }).ToListAsync(cancellationToken);
        return topics.Concat(units).Concat(lessons).ToDictionary(item => item.Id, item => item.Name);
    }

    private static CoursePerformanceDto ToDto(List<AnsweredQuestion> questions, Dictionary<Guid, string> names)
    {
        var overall = PerformanceRules.Tally(questions);
        return new CoursePerformanceDto(
            overall.QuestionCount,
            overall.QuestionCount == 0 ? null : overall.Percent,
            overall.Level,
            [.. PerformanceRules.ByGroup(questions).Select(item => GroupDto(item.Group, item.Tally, names))]);
    }

    private static PerformanceGroupDto GroupDto(PerformanceGroup group, PerformanceTally tally, Dictionary<Guid, string> names) => new(
        group.Kind, group.Id, NameOf(group, names), tally.QuestionCount, tally.CorrectCount, tally.PointsAwarded, tally.PointsPossible, tally.Percent, tally.Level);

    private static string? NameOf(PerformanceGroup group, Dictionary<Guid, string> names) =>
        group.Id is { } id && names.TryGetValue(id, out var name) ? name : null;

    private Task<bool> IsApprovedAsync(Guid courseId, Guid studentId, CancellationToken cancellationToken) =>
        db.Enrollments.AnyAsync(
            enrollment => enrollment.CourseId == courseId && enrollment.StudentId == studentId && enrollment.Status == EnrollmentStatus.Approved,
            cancellationToken);

    private Task<bool> OwnsCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        return db.Courses.AnyAsync(course => course.Id == courseId && course.TeacherId == teacherId, cancellationToken);
    }

    private static Error CourseNotFound() => Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");
}
