# Security

Living document: each phase updates the "Implemented" and "Open risks" sections.

## Principles

* The API is the only authority. Mobile UI restrictions are convenience, never security.
* Ownership is enforced **inside queries** (the row is filtered by the current user's ownership or enrollment),
  so a foreign ID returns 404 rather than leaking existence.
* Established framework components only (ASP.NET Core Identity, JWT bearer, rate limiter). No custom crypto.
* Secrets come from environment variables or `dotnet user-secrets`, never from the repository.

## Implemented (Phase 1)

| Control | Where |
|---|---|
| Generic 500 responses (no exception text, stack trace or SQL) | `GlobalExceptionHandler`. Covered by an integration test. |
| Input validation with field-level 400s | `ValidationResponseFactory`, service-level checks |
| Rate limiting per client IP (fixed window), 429 + `Retry-After` | `ServiceCollectionExtensions.AddApiRateLimiting`. Covered by an integration test. |
| CORS deny-by-default; explicit allow-list per environment | `Cors:AllowedOrigins` |
| Security headers (`X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`) | Response-header middleware. Covered by a test. |
| HSTS + HTTPS redirection outside Development/Testing | `UseApiPipeline` |
| Parameterized SQL only (EF Core LINQ; no raw SQL) | All data access |
| Fail-fast when the connection string is missing | `Infrastructure.DependencyInjection` |
| Android: cleartext HTTP only in debug builds | `android/app/src/debug/AndroidManifest.xml` |
| No secrets or bodies in logs | `docs/logging.md` |
| Architecture tests prevent layers from bypassing the Application layer | `LayerDependencyTests` |

## Implemented (Phase 2)

| Control | Where | Tested by |
|---|---|---|
| Password hashing (PBKDF2 via ASP.NET Core Identity); policy 8+ chars with letter and digit | `IdentityService`, Identity options | `RegistrationTests` |
| Lockout after 5 failed sign-ins for 15 minutes | Identity lockout | `SessionTests.Login_LocksTheAccount…` |
| Same error and similar timing for unknown email vs wrong password | `IdentityService.CheckCredentialsAsync` (dummy hash) | `SessionTests.Login_UnknownEmailAndWrongPassword…` |
| JWT validation: issuer, audience, lifetime, HMAC-SHA256 only, 30 s clock skew | `AuthenticationSetup` | forged / expired / tampered token tests |
| Signing key ≥ 256 bits from user-secrets or environment; startup fails without it | `JwtOptions` validation | `TokenServiceTests` |
| Refresh tokens: random 256-bit, stored hashed, single-use, rotation, reuse revokes the family, atomic "use once" update | `SessionService`, `RefreshTokens` table | `SessionTests.Refresh_…`, `Logout_…` |
| Deny-by-default authorization; role policies for student/teacher endpoints | Fallback policy, `Policies` | `ProfileTests…IsForbidden`, `Me_WithoutToken…` |
| Users can only read/update their own profile (ID comes from the token, never the request) | `ProfileService` | `UpdateProfile_ChangesOnlyTheCallersOwnProfile` |
| Stricter rate limit on credential endpoints (10/min per IP by default) | `auth` rate-limit policy | `AuthRateLimitingTests` |
| Registration is atomic (account + profile + first token in one transaction) | `ExecuteInTransactionAsync` | `RegisterStudent_FailedRegistration_DoesNotCreateAccount` |
| Security events logged without emails, passwords or tokens | `UserLog` (EventIds 2000–2005) | review |
| Mobile: tokens in Android Keystore (flutter_secure_storage), never in logs (`AuthTokens.toString` redacted) | `SecureTokenStore` | `auth_interceptor_test` |
| Mobile: one shared refresh for concurrent 401s (single-use tokens); network failure keeps the session | `AuthInterceptor` | `auth_interceptor_test` |

## Implemented (Phase 3a)

| Control | Where | Tested by |
|---|---|---|
| Ownership in every teacher query (other teachers' courses, units, lessons, resources, enrollments → 404) | `TeacherCourseService`, `CourseContentService`, `LessonResourceService`, `TeacherEnrollmentService` | `OtherTeachers_CannotReadOrChangeTheCourse`, `Teachers_CannotDecideOnAnotherTeachersEnrollments` |
| One access rule for students (approved enrollment + published lesson/unit/course) | `LearningService.VisibleLessons` | `FullFlow_ContentIsHiddenUntilApproval…`, `RevokedStudents_LoseAccess…` |
| Role policies on teacher and student endpoints | `Policies` | `Students_CannotUseTeacherEndpoints` |
| Duplicate/concurrent enrollment requests blocked by a filtered unique index | `UX_Enrollments_Active` | `ConcurrentDuplicateRequests_CreateExactlyOneEnrollment` |
| Concurrent edits rejected (row versions on courses and enrollments → 409) | `GlobalExceptionHandler` | — (mapping covered by code review) |
| PDF uploads: size limit, signature check (not name/type), random storage keys, path-traversal guard, file name sanitized, orphan cleanup on DB failure | `LessonResourceService`, `LocalFileStorage` | `NonPdfFiles_AreRejected…`, `Documents_AreDownloadableOnly…` |
| Downloads only for the owner teacher or approved students; `no-store` caching | `LearningService.OpenDocumentAsync`, `ResourcesController` | `Documents_AreDownloadableOnly…` |
| Links restricted to absolute HTTPS URLs | `ContentRules.IsAllowedLink` | unit + integration tests |

## Implemented (Phase 4a)

| Control | Where | Tested by |
|---|---|---|
| Video links parsed strictly (YouTube hosts and 11-character IDs only; other hosts, look-alike domains and schemes refused) | `YouTubeVideoProvider.TryParse` | `YouTubeVideoProviderTests` |
| Videos checked with the provider before they're attached (missing, private or non-embeddable videos rejected) | `VideoResourceService` | `VideosTheProviderRefuses_AreNotAdded` |
| Ownership before any provider call (other teachers' lessons → 404, YouTube not contacted) | `VideoResourceService` | `AnotherTeachersLesson_IsNotFound…` |
| Playback details only for the owner teacher or approved students; `no-store` caching | `LearningService.GetPlaybackAsync`, `ResourcesController` | `Playback_IsOnlyForTheTeacherAndApprovedStudents` |
| YouTube API key server-side only, sent in a header (never in URLs or logs) | `YouTubeVideoProvider`, `YouTubeOptions` | `DataApi_SendsTheKeyInAHeader_NotTheUrl` |
| Provider timeouts and failures become 503 `video.provider_unavailable`, never 500 | `YouTubeVideoProvider.LookupAsync` | `NetworkFailures_MeanProviderUnavailable` |

## Implemented (Phase 5b, quizzes)

| Control | Where | Tested by |
|---|---|---|
| Answer key never in student responses until the review policy allows (options' `IsCorrect`, explanations, per-question results) | `AttemptService.ToDtoAsync` | `FullFlow_TheAnswerKeyStaysHidden…`, `ReviewPolicyNever_…` |
| Scoring only on the server; answers validated against the question's own options and the type's selection count | `AttemptService`, `AssessmentRules.Score` | `InvalidAnswers_AreRefused`, rule tests |
| Deadlines enforced on the server (+30 s grace), late attempts auto-submitted | `AssessmentRules.IsExpired`, `CloseIfExpiredAsync` | `AfterTheDeadline_…` |
| One open attempt per student (filtered unique index), attempt limits | `UX_Attempts_OneInProgress`, `StartAsync` | `StartingTwiceResumes_AndAttemptLimitsHold` |
| Attempts tied to the student's own enrollment (composite FK) and visible only to their owner | `AttemptConfiguration`, `MineAsync` | `OnlyTheOwnerTeacherAndApprovedStudentsGetIn` |
| Given questions are immutable (locked; edits copy) so results can't be rewritten | `QuestionBankService.UpdateQuestionAsync` | `EditingAQuestionAlreadyGiven_…` |
| Attempt responses are `no-store` | `StudentAssessmentsController` | `FullFlow_…` |

## Implemented (Phase 5b.2, assignments)

| Control | Where | Tested by |
|---|---|---|
| Uploaded files accepted by their bytes only (PDF, PNG, JPEG signatures), size-limited before and after reading, stored under random keys with the original name kept for display only | `StudentAssignmentService.AddFileAsync`, `AssignmentRules.DetectFileType` | `Files_AreCheckedByTheirBytes_…`, `FileType_ComesFromTheFirstBytes` |
| Submission files readable only by their student and the course's teacher; downloads are `private, no-store` | `OpenFileAsync` (both services) | `Files_…` (another student gets 404), `FullFlow_…` |
| Drafts are private to the student; teachers see handed-in work of their own assignments only | `TeacherAssignmentService.Reviewable` | `HandingIn_…`, `Access_…` |
| Grades are server-validated (0..max) and graded work is immutable for the student; concurrent edits and grading conflict on `RowVersion` (409) | `GradeAsync`, `AssignmentRules.CanEdit` | `TeacherRules_…`, `FullFlow_…` |
| Submissions tied to the student's own enrollment (composite FK) | `AssignmentSubmissionConfiguration` | migration, `Access_…` |

## Implemented (Phase 5b, performance by topic)

| Control | Where | Tested by |
|---|---|---|
| Students see only their own results, and only in courses they're approved in (404 otherwise) | `PerformanceService.MineAsync` | `Student_SeesTheirResultsByTopic_…`, `Teacher_SeesTheClass…` (stranger gets 404) |
| Teachers see results for their own courses and currently approved students only (another teacher: 404; unknown student: 404) | `PerformanceService.ClassAsync`, `StudentAsync` | `Teacher_SeesTheClassByTopic_AndEachStudent_OnlyInTheirOwnCourse` |
| Results are private (`private, no-store`); the answer key is never part of them | `PerformanceController` | `Student_SeesTheirResultsByTopic_…` |

## Implemented (Phase 6, scheduling)

| Control | Where | Tested by |
|---|---|---|
| Double booking is prevented by the database: every session holds one row per 15-minute cell for the teacher and the student, keyed (user, cell start); a clash fails the whole transaction (409) | `SlotReservation` key, `BookingService.ApproveAsync`, `SessionService.RescheduleAsync` | `SecondApprovalForTheSameTime_…`, `ParallelApprovals_ForTheSameTime_OnlyOneCommits`, `Sessions_CanBeCancelledAndRescheduled_…` |
| Only the course's teacher sees and decides its requests and sessions; students see only their own (404 otherwise); a request's course must belong to its teacher (composite foreign key) | `BookingService`, `SessionService`, `SchedulingConfigurations` | `Approval_MaterializesSessions_…`, `Request_IsCheckedAgainstAvailability_…` |
| Meeting links must be https; the app opens https links only | `ApproveBookingRequestValidator`, `openMeeting` | unit and widget tests |
| Schedules are private (`private, no-store`) | `SchedulingController` (every action calls `NoStore()`) | not covered by a test yet |

## Planned (by phase)

| Phase | Control |
|---|---|
| 7 | Malware scanning of uploads before production; blob storage with private containers. |

## Open risks and limitations

* **No email verification or password reset yet (D21):** anyone can register with an email they don't own, and
  a user who forgets their password cannot recover the account. Needs an email provider.
* **Lockout reveals that an account exists:** a locked-out response (`auth.locked_out`) is only returned for real
  accounts. Accepted trade-off for a clearer user message; revisit if enumeration becomes a concern.
* **Lockout can be used to annoy a known user** (5 wrong passwords lock them out for 15 minutes). The per-IP
  auth rate limit slows this down; per-account throttling or CAPTCHA can be added later.
* **Single-use refresh tokens and parallel clients:** two app instances sharing one stored token would sign each
  other out. The app serializes refreshes; other clients must do the same.
* **Rate limiting behind a proxy:** client IP partitioning needs forwarded-headers configuration when deployed
  behind a reverse proxy or load balancer. Otherwise all clients share one bucket.
* **YouTube content protection (Phase 4):** unlisted YouTube IDs can be extracted and shared. YouTube offers no
  signed URLs or DRM for ordinary channels. See `docs/decisions.md` D3.
* **Minors' data:** students are typically under 18. Parental-consent and data-protection requirements per
  country need legal review before launch (decision D10).
