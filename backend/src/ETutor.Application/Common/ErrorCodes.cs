namespace ETutor.Application.Common;

/// <summary>
/// Stable error codes shared with clients. Never rename a published code; clients map them to
/// localized messages. Format: "area.reason".
/// </summary>
public static class ErrorCodes
{
    public static class Common
    {
        public const string ValidationFailed = "common.validation_failed";
        public const string NotFound = "common.not_found";
        public const string MethodNotAllowed = "common.method_not_allowed";
        public const string Unauthorized = "common.unauthorized";
        public const string Forbidden = "common.forbidden";
        public const string RateLimited = "common.rate_limited";
        public const string BadRequest = "common.bad_request";
        public const string Unexpected = "common.unexpected";
        public const string ConcurrencyConflict = "common.concurrency_conflict";
    }

    public static class Auth
    {
        public const string EmailTaken = "auth.email_taken";
        public const string WeakPassword = "auth.weak_password";
        public const string InvalidCredentials = "auth.invalid_credentials";
        public const string LockedOut = "auth.locked_out";
        public const string InvalidRefreshToken = "auth.invalid_refresh_token";
        public const string InvalidCode = "auth.invalid_code";
        public const string TryAgainLater = "auth.try_again_later";
        public const string TeacherSignupClosed = "auth.teacher_signup_closed";
    }

    public static class Profile
    {
        public const string NotFound = "profile.not_found";
        public const string GuardianConsentRequired = "profile.guardian_consent_required";
        public const string NotAStudent = "profile.not_a_student";
        public const string NotATeacher = "profile.not_a_teacher";
        public const string CurriculumNotAvailable = "profile.curriculum_not_available";
        public const string CurriculumLocked = "profile.curriculum_locked";
        public const string OutsideSingleTeacher = "profile.outside_single_teacher";
        public const string GradeNotInCurriculum = "profile.grade_not_in_curriculum";
        public const string StreamNotInCurriculum = "profile.stream_not_in_curriculum";
        public const string SubjectNotInGrade = "profile.subject_not_in_grade";
    }

    public static class Course
    {
        public const string NotFound = "course.not_found";
        public const string InvalidCatalogSelection = "course.invalid_catalog_selection";
        public const string NoPublishedLesson = "course.no_published_lesson";
        public const string HasStudents = "course.has_students";
        public const string StatusChangeNotAllowed = "course.status_change_not_allowed";
        public const string UnitNotFound = "course.unit_not_found";
        public const string LessonNotFound = "course.lesson_not_found";
        public const string ResourceNotFound = "course.resource_not_found";
        public const string OnlyDraftCanBeDeleted = "course.only_draft_can_be_deleted";
        public const string InvalidLink = "course.invalid_link";
        public const string InvalidDocument = "course.invalid_document";
        public const string DocumentTooLarge = "course.document_too_large";
    }

    public static class Video
    {
        public const string InvalidUrl = "video.invalid_url";
        public const string NotFound = "video.not_found";
        public const string NotEmbeddable = "video.not_embeddable";
        public const string Unavailable = "video.unavailable";
        public const string ProviderUnavailable = "video.provider_unavailable";
    }

    public static class Assessment
    {
        public const string NotFound = "assessment.not_found";
        public const string QuestionNotFound = "assessment.question_not_found";
        public const string TopicNotFound = "assessment.topic_not_found";
        public const string TopicExists = "assessment.topic_exists";
        public const string InvalidOptions = "assessment.invalid_options";
        public const string InvalidPlacement = "assessment.invalid_placement";
        public const string NotDraft = "assessment.not_draft";
        public const string NoQuestions = "assessment.no_questions";
        public const string HasAttempts = "assessment.has_attempts";
        public const string StatusChangeNotAllowed = "assessment.status_change_not_allowed";
        public const string QuestionUnavailable = "assessment.question_unavailable";
        public const string NotOpen = "assessment.not_open";
        public const string NoAttemptsLeft = "assessment.no_attempts_left";
        public const string AttemptNotFound = "assessment.attempt_not_found";
        public const string AttemptClosed = "assessment.attempt_closed";
        public const string TimeUp = "assessment.time_up";
        public const string InvalidAnswer = "assessment.invalid_answer";
    }

    public static class Assignment
    {
        public const string SubmissionNotFound = "assignment.submission_not_found";
        public const string FileNotFound = "assignment.file_not_found";
        public const string AlreadyGraded = "assignment.already_graded";
        public const string EmptySubmission = "assignment.empty_submission";
        public const string TooManyFiles = "assignment.too_many_files";
        public const string FileTooLarge = "assignment.file_too_large";
        public const string InvalidFile = "assignment.invalid_file";
        public const string HasSubmissions = "assignment.has_submissions";
        public const string NotSubmitted = "assignment.not_submitted";
        public const string InvalidGrade = "assignment.invalid_grade";
    }

    public static class Booking
    {
        public const string RequestNotFound = "booking.request_not_found";
        public const string SessionNotFound = "booking.session_not_found";
        public const string NotFound = "booking.not_found";
        public const string TeacherNotFound = "booking.teacher_not_found";
        public const string NotAcceptingStudents = "booking.not_accepting_students";
        public const string CourseNotAvailable = "booking.course_not_available";
        public const string OutsideAvailability = "booking.outside_availability";
        public const string InvalidSlots = "booking.invalid_slots";
        public const string InvalidPeriod = "booking.invalid_period";
        public const string InvalidAvailability = "booking.invalid_availability";
        public const string AlreadyRequested = "booking.already_requested";
        public const string NotPending = "booking.not_pending";
        public const string SlotUnavailable = "booking.slot_unavailable";
        public const string NoSessions = "booking.no_sessions";
        public const string TooLateToCancel = "booking.too_late_to_cancel";
        public const string SessionClosed = "booking.session_closed";
        public const string InvalidTime = "booking.invalid_time";
        public const string AlreadyEnded = "booking.already_ended";
    }

    public static class Progress
    {
        public const string RequiredResourcesPending = "progress.required_resources_pending";
        public const string VideoCompletesByWatching = "progress.video_completes_by_watching";
        public const string NotAVideo = "progress.not_a_video";
        public const string DurationUnknown = "progress.duration_unknown";
    }

    public static class Enrollment
    {
        public const string NotFound = "enrollment.not_found";
        public const string AlreadyRequested = "enrollment.already_requested";
        public const string NotAcceptingStudents = "enrollment.not_accepting_students";
        public const string InvalidTransition = "enrollment.invalid_transition";
        public const string NotEnrolled = "enrollment.not_enrolled";
    }

    public static class Teacher
    {
        public const string NotFound = "teacher.not_found";
        public const string EmailNotVerified = "teacher.email_not_verified";
    }

    public static class Files
    {
        public const string Infected = "file.infected";
        public const string ScanUnavailable = "file.scan_unavailable";
    }

    public static class Catalog
    {
        public const string InvalidCountryCode = "catalog.invalid_country_code";
        public const string CountryNotFound = "catalog.country_not_found";
        public const string CurriculumNotFound = "catalog.curriculum_not_found";
        public const string GradeLevelNotFound = "catalog.grade_level_not_found";
    }
}
