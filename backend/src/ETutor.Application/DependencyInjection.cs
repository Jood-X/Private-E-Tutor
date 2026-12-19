using ETutor.Application.Catalog;
using ETutor.Application.Courses;
using ETutor.Application.Discovery;
using ETutor.Application.Enrollments;
using ETutor.Application.Learning;
using ETutor.Application.Users;
using FluentValidation;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddApplication(this IServiceCollection services)
    {
        services.AddValidatorsFromAssembly(typeof(DependencyInjection).Assembly, includeInternalTypes: true);
        services.AddScoped<CatalogService>();

        services.AddScoped<StudyPlanRules>();
        services.AddScoped<ProfileQueries>();
        services.AddScoped<TokenIssuer>();
        services.AddScoped<RegistrationService>();
        services.AddScoped<SessionService>();
        services.AddScoped<AccountCodeService>();
        services.AddScoped<TeacherVerificationService>();
        services.AddScoped<StudentCurriculumService>();
        services.AddScoped<SingleTeacherMode>();
        services.AddScoped<AccountDataService>();
        services.AddScoped<GuardianConsentService>();
        services.AddScoped<Files.FileSafetyCheck>();
        services.AddScoped<Files.FileCleanupService>();
        services.AddScoped<ProfileService>();

        services.AddScoped<TeacherCourseService>();
        services.AddScoped<CourseContentService>();
        services.AddScoped<LessonQueries>();
        services.AddScoped<Videos.VideoResourceService>();
        services.AddScoped<Videos.VideoRecheckService>();
        services.AddScoped<Progress.ActivityRecorder>();
        services.AddScoped<Progress.LessonCompletion>();
        services.AddScoped<Progress.ProgressService>();
        services.AddScoped<Assessments.QuestionBankService>();
        services.AddScoped<Assessments.TeacherAssessmentService>();
        services.AddScoped<Assessments.AttemptService>();
        services.AddScoped<Assessments.TeacherAssignmentService>();
        services.AddScoped<Assessments.StudentAssignmentService>();
        services.AddScoped<Assessments.PerformanceService>();
        services.AddScoped<Scheduling.AvailabilityService>();
        services.AddScoped<Scheduling.BookingService>();
        services.AddScoped<Scheduling.SessionService>();
        services.AddScoped<LessonResourceService>();
        services.AddScoped<EnrollmentService>();
        services.AddScoped<TeacherEnrollmentService>();
        services.AddScoped<DiscoveryService>();
        services.AddScoped<LearningService>();
        return services;
    }
}
