# API Conventions

## Base path and versioning

All endpoints live under `/api/v1/…`. A breaking change ships under a new version prefix.
Interactive documentation: **Swagger UI at `/swagger`** (Development), OpenAPI document at `/openapi/v1.json`.

## Response envelope

Every JSON endpoint returns the same shape, for success and failure:

```json
{
  "success": true,
  "message": null,
  "data": [ { "isoCode": "JO", "name": "Jordan", "defaultTimeZoneId": "Asia/Amman" } ],
  "errors": null,
  "traceId": "9e936a89ed3888539219ec49f1fbe9a9"
}
```

```json
{
  "success": false,
  "message": "Country not found.",
  "data": null,
  "errors": [ { "code": "catalog.country_not_found", "message": "Country not found.", "field": null } ],
  "traceId": "4bf92f3577b34da6a3ce929d0e0e4736"
}
```

| Field | Meaning |
|---|---|
| `success` | `true` only for 2xx results. |
| `message` | Optional human-readable summary (English fallback). Clients must not display it directly. |
| `data` | The payload; `null` on failure. |
| `errors` | `null` on success; otherwise one or more `{ code, message, field }`. |
| `traceId` | W3C trace ID of the request. Also sent as the `X-Trace-Id` header and written on every server log line. Users can quote it as "Reference". |

**Exceptions (no envelope):** `/health` (plain `Healthy`/`Unhealthy`), `/openapi/*`, and future file
downloads/streams, which use standard HTTP semantics.

Implementation: controllers inherit `ApiControllerBase` and return `OkResponse(...)` or `FromResult(...)`.
No controller formats responses itself. Middleware produces the same envelope for 404/405 (unknown
routes), 429 (rate limit), validation failures and unhandled exceptions.

## Error codes and status codes

`errors[].code` is a stable, machine-readable key (`area.reason`). **Clients translate codes into
localized messages**; codes are never renamed once published. They're defined in
`backend/src/ETutor.Application/Common/ErrorCodes.cs`.

| Status | When | Example codes |
|---|---|---|
| 400 | Invalid input (one error per field, `field` in camelCase) | `common.validation_failed`, `catalog.invalid_country_code` |
| 401 | Not authenticated, bad credentials, expired session | `common.unauthorized`, `auth.invalid_credentials`, `auth.locked_out`, `auth.invalid_refresh_token` |
| 403 | Authenticated but not allowed | `common.forbidden` |
| 404 | Not found, **or exists but belongs to someone else** (prevents ID probing) | `common.not_found`, `catalog.country_not_found` |
| 405 | Wrong HTTP method | `common.method_not_allowed` |
| 409 | Conflict / concurrent modification | `auth.email_taken`, `enrollment.already_requested`, `common.concurrency_conflict` |
| 422 | Valid input that breaks a business rule | `course.no_published_lesson`, `video.not_found`, `video.not_embeddable`, `video.unavailable`, `progress.required_resources_pending`, `progress.not_a_video`, `assessment.no_questions`, `assessment.not_draft`, `assessment.time_up`, `assessment.no_attempts_left` |
| 503 | A dependency is temporarily unreachable; retry later | `video.provider_unavailable` |
| 429 | Rate limited (`Retry-After` header set) | `common.rate_limited` |
| 500 | Unexpected failure. Generic message only; no exception text, stack trace or SQL. | `common.unexpected` |

## Conventions

* JSON uses camelCase; enums are serialized as strings; dates are ISO-8601 (`2026-08-23`); instants are UTC with `Z`.
* Send `Accept-Language: en` or `ar`. Catalog names and fallback messages are localized; anything else falls back to English.
* Collections that can grow are paginated as `data: { items, page, pageSize, totalCount, totalPages }`.
  Query `page` (from 1) and `pageSize` (default 20, max 50); out-of-range values are clamped, not rejected.
  The catalog is small and bounded, so it isn't paginated.
* Entities are never serialized directly; every endpoint returns DTOs from `ETutor.Application`.

## Current endpoints (Phase 1)

| Method | Path | Auth | Description |
|---|---|---|---|
| GET | `/api/v1/catalog/countries` | public | Active countries |
| GET | `/api/v1/catalog/countries/{isoCode}/curricula` | public | Curricula offered in a country |
| GET | `/api/v1/catalog/curricula/{id}/streams` | public | Streams of a curriculum (may be empty) |
| GET | `/api/v1/catalog/curricula/{id}/grade-levels` | public | Grade levels, ordered |
| GET | `/api/v1/catalog/curricula/{id}/academic-years` | public | Academic years, newest first |
| GET | `/api/v1/catalog/grade-levels/{id}/subjects` | public | Subjects taught at a grade level |
| GET | `/health` | public | Liveness + database connectivity |
| POST | `/api/v1/auth/register/student` | public, auth rate limit | Create a student account + study plan; returns tokens and profile (201) |
| POST | `/api/v1/auth/register/teacher` | public, auth rate limit | Create a teacher account (verification Pending); returns tokens and profile (201) |
| POST | `/api/v1/auth/login` | public, auth rate limit | Email + password; returns tokens and profile |
| POST | `/api/v1/auth/refresh` | public, auth rate limit | Exchange a refresh token (single-use) for a new pair |
| POST | `/api/v1/auth/logout` | public, auth rate limit | Revoke the session that owns the refresh token (204, also for unknown tokens) |
| GET | `/api/v1/me` | signed in | The caller's own profile (`MeDto`) |
| PUT | `/api/v1/me` | signed in | Update name, language, time zone, country |
| PUT | `/api/v1/me/student` | Student role | Replace the study plan (curriculum, grade, stream, subjects) |
| PUT | `/api/v1/me/teacher` | Teacher role | Update headline, bio, accepting-students flag |

| GET | `/api/v1/teacher/courses` | Teacher | My courses with unit/lesson/request/student counts |
| POST | `/api/v1/teacher/courses` | Teacher | Create a draft course (201) |
| GET/PUT | `/api/v1/teacher/courses/{id}` | Teacher (owner) | Full outline / edit title, description, language |
| PUT | `/api/v1/teacher/courses/{id}/status` | Teacher (owner) | Draft / Published / Archived (rules: D22) |
| POST | `/api/v1/teacher/courses/{id}/units` | Teacher (owner) | Add a unit |
| PUT, DELETE | `/api/v1/teacher/units/{id}` (+ `/status`, `/position`) | Teacher (owner) | Edit, change status, reorder, delete drafts |
| POST | `/api/v1/teacher/units/{id}/lessons` | Teacher (owner) | Add a lesson |
| GET, PUT, DELETE | `/api/v1/teacher/lessons/{id}` (+ `/status`, `/position`) | Teacher (owner) | Lesson detail, edit, status, reorder, delete drafts |
| POST | `/api/v1/teacher/lessons/{id}/resources/link` | Teacher (owner) | Add an HTTPS link |
| POST | `/api/v1/teacher/lessons/{id}/resources/video` | Teacher (owner) | Link a YouTube video (`url`: share link or ID, optional `title`, `isRequired`); checked with the provider first |
| POST | `/api/v1/teacher/lessons/{id}/resources/document` | Teacher (owner) | Upload a PDF (multipart: `file`, `title`, `isRequired`; max 20 MB) |
| DELETE | `/api/v1/teacher/resources/{id}` | Teacher (owner) | Remove a resource (and its file) |
| GET | `/api/v1/teacher/enrollments?status=&courseId=&page=&pageSize=` | Teacher | Request queue and students (paginated) |
| POST | `/api/v1/teacher/enrollments/{id}/approve` · `/reject` · `/revoke` | Teacher (owner) | Decide, with an optional note |
| GET | `/api/v1/teachers?curriculumId=&gradeLevelId=&subjectId=&search=&page=&pageSize=` | Student | Discover verified teachers (paginated) |
| GET | `/api/v1/teachers/{id}` | Student | Teacher profile, published courses and my enrollment status |
| POST | `/api/v1/courses/{id}/enrollments` | Student | Request access (201; 409 if already requested) |
| GET | `/api/v1/learning/enrollments` | Student | My enrollments |
| POST | `/api/v1/learning/enrollments/{id}/withdraw` | Student (owner) | Withdraw a request or enrollment |
| GET | `/api/v1/learning/courses/{id}` | Student | Course summary; outline only when approved |
| GET | `/api/v1/learning/lessons/{id}` | Student (approved) | Lesson notes and resources |
| GET | `/api/v1/resources/{id}/file` | Owner teacher or approved student | **File response** (not the envelope) |
| POST | `/api/v1/learning/lessons/{id}/open` | Student (approved) | Start a lesson (never completes it); returns the lesson's progress |
| POST | `/api/v1/learning/lessons/{id}/complete` | Student (approved) | Mark a notes-only lesson done (422 `progress.required_resources_pending` otherwise) |
| POST | `/api/v1/learning/resources/{id}/complete` | Student (approved) | Mark a document or link done |
| POST | `/api/v1/learning/resources/{id}/progress` | Student (approved) | Video report: `segments` watched, `positionSeconds`, `durationSeconds`; completes at 90 % unique coverage |
| GET, POST | `/api/v1/teacher/courses/{id}/topics` · DELETE `/teacher/topics/{id}` | Teacher (owner) | Topics for questions |
| GET, POST | `/api/v1/teacher/courses/{id}/questions?topicId=&lessonId=&status=&search=&page=` | Teacher (owner) | Question bank (paginated) |
| GET, PUT, DELETE | `/api/v1/teacher/questions/{id}` | Teacher (owner) | Edit (locked → edited copy), delete (used → retired) |
| GET, POST | `/api/v1/teacher/courses/{id}/assessments` | Teacher (owner) | Quizzes and mock exams |
| GET, PUT, DELETE | `/api/v1/teacher/assessments/{id}` (+ `/questions`, `/status`, `/results`) | Teacher (owner) | Settings, ordered question list (drafts), status, results |
| GET | `/api/v1/learning/courses/{id}/assessments` | Student (approved) | Quizzes with attempts used, counted score, can-start |
| POST | `/api/v1/learning/assessments/{id}/attempts` | Student (approved) | Start or resume (`no-store`); 422 `assessment.not_open` / `assessment.no_attempts_left` |
| GET | `/api/v1/learning/assessments/{id}/attempts` | Student (approved) | My attempts |
| GET | `/api/v1/learning/attempts/{id}` | Student (owner) | Attempt (auto-submits when time is up); answer key only per review policy |
| PUT | `/api/v1/learning/attempts/{id}/answers/{questionId}` | Student (owner) | Save selected options; 422 `assessment.time_up` |
| POST | `/api/v1/learning/attempts/{id}/submit` | Student (owner) | Score on the server; idempotent |
| GET, POST | `/api/v1/teacher/courses/{id}/assignments` | Teacher (owner) | Assignments with handed-in and graded counts |
| GET, PUT, DELETE | `/api/v1/teacher/assignments/{id}` (+ `/status`, `/submissions`) | Teacher (owner) | Settings, status, handed-in work |
| GET | `/api/v1/teacher/submissions/{id}` (+ `/files/{fileId}`) | Teacher (owner) | One submission and its files (`no-store`) |
| PUT | `/api/v1/teacher/submissions/{id}/grade` | Teacher (owner) | Grade 0..max points with feedback; 400 `assignment.invalid_grade` |
| GET | `/api/v1/learning/courses/{id}/assignments` | Student (approved) | Assignments with my status, late flag and grade |
| GET | `/api/v1/learning/assignments/{id}` | Student (approved) | Assignment and my submission (`no-store`) |
| PUT | `/api/v1/learning/assignments/{id}/submission` | Student (approved) | Save text (draft); 422 `assessment.not_open` / `assignment.already_graded` |
| POST, DELETE | `/api/v1/learning/assignments/{id}/submission/files` (`/{fileId}` to delete; GET to download) | Student (owner) | Multipart `file`: PDF/PNG/JPEG, 10 MB, 5 files; 400 `assignment.invalid_file` / `assignment.file_too_large`, 422 `assignment.too_many_files` |
| POST | `/api/v1/learning/assignments/{id}/submission/submit` | Student (owner) | Hand in; 422 `assignment.empty_submission`; marks late work |
| GET | `/api/v1/learning/courses/{id}/performance` | Student (approved) | My results by topic, weakest first (`no-store`, D32) |
| GET | `/api/v1/teacher/courses/{id}/performance` | Teacher (owner) | Each topic across approved students, and each student with their weakest topic (`no-store`) |
| GET | `/api/v1/teacher/courses/{id}/performance/students/{studentId}` | Teacher (owner) | One approved student's results by topic; 404 `enrollment.not_found` otherwise |
| POST | `/api/v1/auth/password/forgot` | Anyone | Emails a reset code if the account exists; always 202 (D35) |
| POST | `/api/v1/auth/password/reset` | Anyone | `email`, `code`, `newPassword`; 204, every session signed out; 400 `auth.invalid_code` / `auth.weak_password` |
| GET | `/api/v1/me/export` | Signed in | Everything stored about the caller (`no-store`, D38) |
| POST | `/api/v1/me/delete` | Signed in | `password`; erases the account (D38); 204; 400 `auth.invalid_credentials` |
| POST | `/api/v1/me/guardian-consent` | Student | `guardianEmail`; emails a new consent link; 202; 422 `auth.try_again_later` |
| GET, POST | `/consent/{token}` | Anyone with the link | HTML page where a guardian agrees (not part of `/api/v1`) |
| POST | `/api/v1/me/email/verify` | Signed in | `code`; returns the profile with `emailVerified: true`; 400 `auth.invalid_code` |
| POST | `/api/v1/me/email/verification-code` | Signed in | Emails a new code; 202; 422 `auth.try_again_later` within a minute |
| POST | `/api/v1/learning/bookings/preview` | Student | Same body as a request; returns each slot's first lesson in UTC (`firstStartUtc`); nothing is saved |
| PUT | `/api/v1/teacher/resources/{id}/position` | Teacher (owner) | Move a lesson resource (`position`, 0-based, clamped) |
| PUT | `/api/v1/teacher/topics/{id}` | Teacher (owner) | Rename a topic; 409 `assessment.topic_exists` |
| GET, PUT | `/api/v1/teacher/availability` | Teacher | Weekly hours (`day`, `start`, `end`) and time off; PUT replaces the hours; 400 `booking.invalid_availability` |
| POST, DELETE | `/api/v1/teacher/time-off` (`/{id}` to delete) | Teacher | Time off (`startUtc`, `endUtc`, optional reason, `cancelCoveredLessons`); returns `cancelledLessons` |
| GET | `/api/v1/teachers/{teacherId}/availability` | Student | Verified teacher's hours, time zone, accepting flag and weekly booked times |
| POST, GET | `/api/v1/learning/bookings` | Student | Ask for weekly lessons (D33); 422 `booking.outside_availability` / `booking.not_accepting_students`, 409 `booking.already_requested` |
| POST | `/api/v1/learning/bookings/{id}/withdraw` | Student (owner) | Withdraw a pending request; 422 `booking.not_pending` |
| GET | `/api/v1/teacher/bookings?status=` | Teacher | Incoming requests, each slot flagged `hasConflict` |
| POST | `/api/v1/teacher/bookings/{id}/approve` (`/reject`) | Teacher (owner) | Approve chosen `slotIds` with optional https `meetingUrl`, `location`, `note`; creates sessions and approves the enrollment; 409 `booking.slot_unavailable` |
| GET | `/api/v1/learning/sessions`, `/api/v1/teacher/sessions` (`?from=&to=`) | Student / Teacher | Sessions in a range (default next 28 days, max 62), times in UTC |
| POST | `/api/v1/learning/sessions/{id}/cancel`, `/api/v1/teacher/sessions/{id}/cancel` | Participant | Cancel; students need 24 h notice (422 `booking.too_late_to_cancel`) |
| POST | `/api/v1/teacher/sessions/{id}/reschedule` | Teacher (owner) | Move to `startUtc` on the 15-minute grid; 409 `booking.slot_unavailable` |
| POST | `/api/v1/learning/recurring-bookings/{id}/end`, `/api/v1/teacher/recurring-bookings/{id}/end` | Participant | End a series; future sessions are cancelled |
| GET | `/api/v1/resources/{id}/playback` | Owner teacher or approved student | Provider and video ID for the in-app player (`no-store`) |

Lesson progress (`/learning/lessons/{id}/open`, `/complete`, resource progress) now also returns `quizzes`: each quiz or exam attached to the lesson with `done` (D36).

### Authentication

Send `Authorization: Bearer <accessToken>`. Access tokens expire after 15 minutes. Exchange the refresh token
at `/auth/refresh` (each refresh token works **once**; a replayed one signs the session out everywhere it was
used). Authorization is deny-by-default: without a valid token every non-public endpoint, and any unknown
route, answers **401** with `common.unauthorized`. A valid token without the right role gets **403**.
