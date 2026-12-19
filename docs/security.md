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
| Schedules are private (`private, no-store`) | `SchedulingController` (every action calls `NoStore()`); since 7b.1 every response defaults to `no-store` | `PrivateResponses_AreNotCached_…` (7b.1) |

## Implemented (Phase 7a.1, accounts and files)

| Control | Where | Tested by |
|---|---|---|
| Email verification and password reset with one-time codes: 6 digits, 15 minutes, single-use, 5 attempts, 1 per minute, hashed; same answer for unknown emails | `AccountCodeService` | `AccountCodeTests` (5 tests) |
| A password reset revokes every refresh token of the account and clears lockout | `AccountCodeService.ResetPasswordAsync` | `ResetPassword_ChangesThePassword_SignsOutEverywhere_…` |
| Codes and email bodies are never logged; only user IDs and outcomes (events 2006–2010) | `UserLog` | review |
| Uploads are malware-scanned before storage; infected files refused; scanner errors refuse the upload (fail closed) | `FileSafetyCheck`, `ClamAvFileScanner` | `FileScannerTests` (9, incl. the clamd protocol against a stand-in server), `InfectedDocuments_AreRefused_…`, `InfectedSubmissionFiles_AreRefused` |
| Production refuses to start with the development email sender or test scanner | `Program.cs` | review |
| Unused uploaded files are removed daily (one-day grace) | `FileCleanupService`, `FileCleanupWorker` | `Cleanup_RemovesUnusedOldFiles_…` |
| Teacher verification only by operators on the server, after email confirmation, logged (event 2011) | `TeacherVerificationService`, `teachers` command | `Operators_VerifyTeachers_OnlyAfterTheyConfirmTheirEmail` |
| Forwarded client IPs trusted only from listed proxies | `AddForwardedHeadersSupport` | `ForwardedHeadersTests` |

## Implemented (Phase 7a.4, personal data)

| Control | Where | Tested by |
|---|---|---|
| Data export of everything stored about the user (`no-store`) | `AccountDataService.ExportAsync` | `Export_ContainsTheProfileAndLearningRecords` |
| Account deletion needs the password again; sign-in data, names and free text are erased, sessions revoked, records anonymised | `AccountDataService.DeleteAsync`, `IdentityService.EraseAsync` | `Delete_NeedsThePassword_ThenErasesTheAccount_…` |
| Guardian consent for under-18 students: unguessable link (stored hashed, 14 days), plain HTML page with a strict CSP, POST to agree; joining courses and booking blocked until then | `GuardianConsentService`, `ConsentController` | `GuardianConsentTests` (3) |

## Implemented (Phase 7b.1, security review)

| Control | Where | Tested by |
|---|---|---|
| No known vulnerable packages: Microsoft packages on 10.0.16 and the transitive `Microsoft.Bcl.Cryptography` pinned to its patched release (GHSA-jhxf-6qff-p2jg, GHSA-47j5-f64q-w7xc, GHSA-fq9x-gv3c-8fxr); NuGet audit fails the build on new advisories | `Directory.Packages.props` (transitive pinning on) | `dotnet list package --vulnerable` (clean); the build itself |
| Every endpoint's access rule is an explicit choice: public endpoints must be on a list, `/teacher/` needs the teacher policy, `/learning/` the student policy, and anything open to every signed-in user must be listed | conventions | `EndpointAuthorizationTests` |
| Every response defaults to `Cache-Control: no-store` and `Content-Security-Policy: default-src 'none'; frame-ancestors 'none'` (an action's own values win; the guardian page has its own CSP, now with `frame-ancestors 'none'`) | `AddResponseHeadersAsync` | `Responses_CarrySecurityAndTraceHeaders`, `PrivateResponses_AreNotCached_…` |
| Request bodies are limited to 1 MB; only the upload endpoints allow more (lesson PDFs 21 MB, submission files 11 MB, including form overhead) | `Program.cs` (Kestrel), `[RequestSizeLimit]` | manual: a 2 MB login body gets 413 with the error envelope, a 3 MB lesson PDF still uploads (Kestrel only; the test host doesn't enforce it) |
| Android: no cloud backup or device transfer of app data (tokens are keystore-bound) | `AndroidManifest.xml`, `data_extraction_rules.xml` | release build |
| Android release signing from the owner's `key.properties` (never committed; `*.jks`, `*.keystore` ignored) | `app/build.gradle.kts` | release build |
| Release builds refuse a non-https API address | `AppConfig.checked` | `app_config_test` |

Reviewed without changes: ownership filters in the 7a endpoints (resource order, topic rename, booking preview),
HTML encoding in the emails and the guardian page, rate limits on every credential, code and consent endpoint,
JWT validation, the dev seed refusing non-Development environments, app logging (warnings and above only in
release, no bodies), the YouTube WebView (navigation limited to the embed page; links open outside), and the git
history (no secrets, only test fixtures). Flutter packages have no published advisories (`flutter pub outdated`);
major-version updates are left for after the MVP.

## Implemented (Phase 8b, web app)

| Control | Where | Tested by |
|---|---|---|
| The web app is served from the API's own origin (no CORS) with its own strict CSP: scripts only from our origin plus WebAssembly, frames only from YouTube, images and fetches only from our origin and YouTube's thumbnail host, no framing by other sites | `WebAppHosting` | `WebAppHostingTests` |
| API responses keep `default-src 'none'` and `no-referrer`; the app's pages send only their origin as referrer (YouTube requires one) | `WebAppHosting`, `AddResponseHeadersAsync` | `WebAppHostingTests` |
| Browser sessions get 7-day refresh tokens (30 on the phone), because browser storage is weaker than the phone's keystore; the header that asks for it can only shorten a session | `HttpClientPlatform`, `TokenService` | `BrowserSessionTests` |
| Everything the page loads is bundled (rendering engine, fonts); no service worker | web build flags, `web/flutter_bootstrap.js` | browser check (no CSP violations) |

## Planned (by phase)

| Phase | Control |
|---|---|
| Deployment | Cloud storage adapter with private containers for the chosen hosting (D35); ClamAV and SMTP configured. |

## Open risks and limitations

* **Unconfirmed emails can still use the app (D35):** a student can register with an address they don't own until
  they are asked to confirm it; teachers can't be verified without confirming. Production also needs the owner's
  email provider (`Email:Mode=Smtp`).
* **Access tokens live up to 15 minutes:** a password reset or account deletion revokes refresh tokens at once, but an
  access token already issued stays valid until it expires (15 minutes, D17). Checking the account on every request
  would cost a database read per call; revisit if shorter revocation is needed.
* **Lockout reveals that an account exists:** a locked-out response (`auth.locked_out`) is only returned for real
  accounts. Accepted trade-off for a clearer user message; revisit if enumeration becomes a concern.
* **Lockout can be used to annoy a known user** (5 wrong passwords lock them out for 15 minutes). The per-IP
  auth rate limit slows this down; per-account throttling or CAPTCHA can be added later.
* **Single-use refresh tokens and parallel clients:** two app instances sharing one stored token would sign each
  other out. The app serializes refreshes; other clients must do the same.
* **Rate limiting behind a proxy:** set `ForwardedHeaders:KnownProxies` when deploying behind a reverse proxy or
  load balancer (Phase 7a.1); otherwise all clients share one bucket.
* **YouTube content protection (Phase 4):** unlisted YouTube IDs can be extracted and shared. YouTube offers no
  signed URLs or DRM for ordinary channels. See `docs/decisions.md` D3.
* **Minors' data:** guardian consent, export and deletion are in place (D38), but consent wording, retention
  periods and per-country requirements still need legal review before launch (decision D10).
