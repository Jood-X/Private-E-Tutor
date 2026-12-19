# Progress

## Phase 8b: Web app and teacher dashboard (2026-12-19, D43, D44)

### Implemented and tested
* The Flutter app runs in the browser from the same code. Only two things differ by platform: the video player
  (YouTube's iframe on the web, with watch tracking from the player's IFrame API messages) and opening/saving files
  (a new tab or a download on the web). The phone code is unchanged, moved behind conditional imports.
* Wide screens (from 840 px): the signed-in tabs move to a side navigation rail (the teacher's dashboard); the app is
  centred at most 1100 px wide; forms and the welcome page stay a 640 px column. Phones are unchanged.
* The API serves the built web app (`WebApp:RootPath`) from its own origin, with a strict CSP for the app's pages
  (own scripts plus WebAssembly, YouTube frames and thumbnails only), revalidated caching and an origin-only referrer
  (YouTube requires one); API responses keep their strict defaults.
* Browser sessions get 7-day refresh tokens (`X-Client-Platform: web`; the phone keeps 30 days).
* The web build bundles everything (`--csp --no-web-resources-cdn`), has no service worker (custom
  `web/flutter_bootstrap.js`), and registers Figtree as "Roboto" so the engine never fetches fonts from Google.
  The web app uses its own origin as the API address; release builds allow plain http only on loopback.
* Web page title, description and colours set (they were Flutter's placeholders).

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 146 integration** (+2 web hosting headers and sign-in still required, +1 browser session lifetime), mobile analyze clean, **344 tests** (+3 wide layout, +1 loopback rule) |
| `flutter build web --release --csp --no-web-resources-cdn --pwa-strategy=none` | built; the rendering engine is bundled (`useLocalCanvasKit`) |
| Browser (Chromium-based) against the API serving the build, single-teacher mode on | welcome page showed only the student buttons in a centred column; sign-up (grade, account) created a student and opened My learning with the side rail; the session lasted after a reload, its refresh token is 7 days in the database; as Lina: the lesson's video thumbnail loaded and the video played in YouTube's player; after ~20 s the app had reported progress twice and the server stored position 25 s and 11.6% coverage; as the teacher: the dashboard with the side rail, the Requests badge and the course list. No CSP violations in the final build. |

### Found and fixed during the browser check
* The engine fetched the Roboto font from Google (blocked by the CSP): registered our Figtree as "Roboto".
* Flutter's service worker failed to register: removed it (custom bootstrap).
* YouTube thumbnails were blocked: on the web, images are fetched, so `i.ytimg.com` is allowed in `connect-src`.

### Not verified
* Firefox and Safari (L24); phones' browsers.
* Downloading a PDF or the data export in the browser (code path reviewed, not clicked).
* Arabic in the browser (the layouts are the phone's, covered by the accessibility sweep).

## Phase 8a: One math teacher in Oman (2026-12-19, D43)

### Implemented and tested
* Catalog: new curriculum **Omani Bilingual Schools** (`om-bilingual`, ID 11), offered in Oman only, grades 10–12
  (IDs 1110–1112), the 2026/2027 school year (migration `OmaniBilingual`, inserts only). The EF tool is now 10.0.16 too.
* Server: a `SingleTeacher` settings section (off by default). When on, student sign-up must be Oman + the bilingual
  curriculum + Mathematics only (422 `profile.outside_single_teacher`), a student can't add other subjects later,
  and teacher sign-up is refused (422 `auth.teacher_signup_closed`). The public `GET /api/v1/app-config` tells the
  app the mode, the fixed plan (localized names, country time zone) and the teacher's ID.
* Operator command `teachers create <email> <name> [countryCode]`: a verified teacher accepting students, with a
  random password; they get a password-reset email and set their own password with "Forgot password".
* App, with no separate build: it reads the mode at start (saved on the phone for the next start and offline;
  refreshed when the language changes). In single-teacher mode the welcome page shows *Create a student account* and
  *I already have an account* (no role choice); sign-up is 2 steps (grade, with Mathematics shown as fixed; then the
  account); the Discover tab becomes **Courses** with the teacher's page; My learning points to it; the profile has no
  country choice. Before the teacher's account exists the Courses tab says the courses are coming; a teacher with no
  published course now shows an empty message instead of a bare heading. The multi-teacher screens are unchanged
  and come back when the setting is off.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 143 integration** (+2 single-teacher mode in its own test host and database, +1 default-mode app config), mobile analyze clean, **340 tests** (+5 single-teacher flows, +16 accessibility checks of the single-teacher screens in both languages) |
| Android emulator against the local API in single-teacher mode | teacher created with `teachers create` (reset email sent, reminder to set the email printed); `app-config` returned the plan with Arabic names when asked in Arabic; fresh install: welcome showed only the two student buttons; sign-up "Step 1 of 2" listed the real grades 10–12, choosing Grade 11 showed "Subject: Mathematics"; "Step 2 of 2" showed the locked-curriculum notice; the account was created (stored as curriculum 11, grade 1111, Mathematics only, Asia/Muscat); My learning showed "See courses"; the Courses tab opened Ms. Aisha's page (empty message after the fix) |

### Not verified
* The teacher's side in single-teacher mode on the device (unchanged screens; covered by existing tests).
* Arabic on the device for the new screens (covered by the accessibility sweep in Arabic).
* Courses created by the teacher can still be placed in any curriculum; she should pick the bilingual one
  (restricting the course form is left for later).

## Curriculum fixed after sign-up (2026-12-19, D42)

### Implemented and tested
* The API refuses a curriculum change from students (422 `profile.curriculum_locked`); grade, stream and subjects
  still change within the curriculum. Before, the app hid the curriculum but the API accepted a new one.
* Operator command `students set-curriculum <email> <curriculumId> <gradeLevelId> [streamId]` for a student who
  changes school system (checks the curriculum is offered in their country and the grade/stream belong to it; clears
  subjects; logged as event 2012).
* App: sign-up step 1 now says the curriculum can't be changed later (it used to say "You can change this later"),
  the create-account step repeats it with the chosen curriculum, the study editor explains it, and the new error code
  has its own message. A small `AppNotice` component (amber, with an icon) carries these notes.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 140 integration** (+2 curriculum lock and operator change), mobile analyze clean, **319 tests** (both notices asserted) |

### Not verified
* On the emulator (it had closed); covered by widget tests only.
* The app has no support contact yet for "our team can change it" (listed under "Needs the owner").

## Phase 7b.4: Clean-machine setup test (2026-12-19)

### How it was tested
Windows 11 Home has no Windows Sandbox or Hyper-V, so the closest honest test was a fresh clone of `dev` (`a3a6b3e`)
from GitHub into an empty folder: nothing ignored by git came along (generated localizations, `local.properties`,
saved emails, logs, build output). It used a new database (`ETutor_CleanTest`) and followed `docs/setup.md` as
written, in Windows PowerShell 5.1. Package caches (NuGet, pub, Gradle), installed SDKs and this machine's user-secrets
were shared with the main checkout.

### Results
| Step | Result |
|---|---|
| `scripts/setup.ps1` | passed in 38 s: tools found, packages restored, all 11 migrations applied (51 tables; 7 countries, 10 curricula, 12 subjects), localizations generated, `local.properties` written by Flutter |
| `scripts/check-all.ps1` in the clone | all passed in 5 min 22 s: backend 191 unit + 138 integration (load test skipped by design), mobile analyze clean, 319 tests |
| `scripts/run-api.ps1` | API up from the clone: `/health` Healthy, Swagger 200, catalog served |
| Sign-up | 201; the verification email was written to the clone's own `App_Data/emails` (folder created on demand) |
| `seed-dev` | 2 teachers and 3 students created while the API was running |
| App from the clone | debug build installed on the emulator; signed in as the demo student and reached My learning; Discover empty (see finding 3) |

### Findings, all fixed
1. **Bug:** `setup.ps1` could not create the JWT signing key in Windows PowerShell 5.1 (the version the docs name):
   `RandomNumberGenerator::Fill` exists only in PowerShell 7. Every existing machine already had a key, so it never
   showed. Now `RandomNumberGenerator.Create().GetBytes`; tested in 5.1 against a throwaway secrets ID (48-byte key
   created, found again on a second run, then removed).
2. The plain-command version of setup in `docs/setup.md` left out the signing key; added.
3. The docs said `seed-dev` creates verified teachers but not that Discover lists only teachers with a published
   course, so a new developer sees an empty Discover; documented.
4. `setup.ps1` did not check for SQL Server LocalDB (a missing LocalDB failed later with a database error); it now
   stops with a clear message unless another SQL Server is configured. Troubleshooting entries added.
5. Prerequisites did not say which emulator image to use (ATD images can't play videos, L17); added.

### Not verified
* A machine with nothing installed: SDK installs, the first package downloads (several hundred MB) and a missing
  LocalDB were not exercised. The fixed `setup.ps1` ran in full only on this machine (its key branch was tested
  separately).
* macOS or Linux (the scripts are PowerShell; iOS needs a Mac, L6).

## Phase 7b.3: Performance (2026-12-19)

### Implemented and tested
* `QueryCountTests` (runs in the quality gate): 27 of the busiest endpoints, as student and teacher, measured with
  1 and with 4 courses, lessons, students, quiz questions and booked lessons. Every one sends the same number of SQL
  commands at both sizes (1 to 9), so nothing queries once per row. The test host counts SQL commands for this.
* `LoadTests` (opt-in, `ETUTOR_LOAD=1`, docs/setup.md): 41 teachers and 48 courses; the measured teacher has 8 courses
  of 20 lessons, 240 students (1,920 enrollments), a 30-question quiz every student took and 4 weekly lesson series.
  15 endpoints timed one at a time (40 requests) and 16 at once (320 requests); the test fails over 500 ms at the
  95th percentile. SQL Server suggested no missing indexes after the run.
* Performance by topic: each question's answer is now a left join instead of a correlated sub-query (same rows: the
  answer key is attempt + question). The student's page and the teacher's per-student page went from about 12 ms to
  6–7 ms and handle twice the requests per second.
* App: the class performance list was one `Column` inside a `ListView`, so all 240 student rows were laid out at
  once; it now builds rows as they scroll into view (`ListView.builder`).
* Scrolling benchmark (`integration_test/scrolling_benchmark_test.dart`, run with `flutter drive --profile`): the real
  screens with 80 courses in My learning and 240 students in Class performance, against in-memory data.
* Release documentation: the Play Store build is an app bundle; per-phone APK sizes are in docs/setup.md.

### Results
API, in process, after the change (ms):

| Endpoint | 1 at a time p50 (ms) | p95 | 16 at once p50 (ms) | p95 | Requests/s (16 at once) |
|---|---|---|---|---|---|
| `/api/v1/teachers?curriculumId=1` | 3 | 5 | 14 | 37 | 1011 |
| `/api/v1/learning/enrollments` | 5 | 8 | 13 | 21 | 1167 |
| `/api/v1/learning/courses/{course}` | 3 | 6 | 13 | 21 | 1122 |
| `/api/v1/learning/lessons/{lesson}` | 2 | 3 | 7 | 10 | 2270 |
| `/api/v1/learning/courses/{course}/assessments` | 2 | 4 | 8 | 11 | 2003 |
| `/api/v1/learning/courses/{course}/performance` | 6 | 8 | 22 | 32 | 714 |
| `/api/v1/learning/sessions` | 2 | 3 | 8 | 13 | 2005 |
| `/api/v1/me/export` | 6 | 9 | 19 | 26 | 783 |
| `/api/v1/teacher/courses` | 3 | 5 | 10 | 17 | 1482 |
| `/api/v1/teacher/courses/{course}` | 2 | 3 | 9 | 11 | 1831 |
| `/api/v1/teacher/enrollments` | 8 | 10 | 28 | 34 | 564 |
| `/api/v1/teacher/assessments/{quiz}/results` | 3 | 5 | 21 | 31 | 741 |
| `/api/v1/teacher/courses/{course}/performance` | 32 | 59 | 231 | 297 | 68 |
| `/api/v1/teacher/courses/{course}/performance/students/{student}` | 7 | 9 | 23 | 33 | 666 |
| `/api/v1/teacher/sessions` | 2 | 4 | 10 | 17 | 1679 |

App on the `flutter_emulator` AVD (x86_64, drawing on the CPU, so slower than a phone):

| Check | Result |
|---|---|
| Download size | 20.9 MB (arm64), 18.9 MB (32-bit ARM), 22.0 MB (x86_64) per phone; 58.5 MB as one APK for every processor. Fonts are 1.2 MB of it. |
| Cold start (release, to the first window) | 1.9 s on the first launch after install, then 1.3–1.6 s (median about 1.5 s) |
| Scrolling My learning (80 courses) | average frame build 9.4 ms, raster 8.8 ms; 19 of 178 frames over the 16 ms build budget |
| Scrolling Class performance (240 students) | before: average build 18.1 ms, 100 of 175 frames over budget; after the lazy list: 13.7 ms, 41 of 98 |

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 138 integration** (+1 query counts; the load test is skipped unless `ETUTOR_LOAD=1`), mobile analyze clean, **319 tests** |
| Load test | passed (every 95th percentile under 500 ms; the slowest is the class performance page at about 300 ms with 16 requests at once) |
| Scrolling benchmark | both lists scrolled and were traced in profile mode |

### Not verified
* A physical phone (L6): the emulator's frame times are pessimistic; Class performance still misses some frames there.
* Network and Kestrel overhead: the load test runs in process. Production latency adds the network and the host.
* The Play Store's own size report (needs the owner's Play Console; the per-processor APKs approximate it).

## Phase 7b.2: Accessibility (2026-12-19)

### Decision
Screen readers (TalkBack / VoiceOver) are not supported, by the owner's decision (D40). The custom screen-reader code
is removed: 71 `Semantics` / `ExcludeSemantics` / `MergeSemantics` wrappers (unwrapped, keeping their child), icon
labels, the two spoken announcements (quiz time almost up, file attached), and the 9 strings only screen readers used.
Nothing visible changed from that removal. Everything below helps every user and stays.

### Implemented and tested
* Accessibility sweep test (`test/accessibility/accessibility_sweep_test.dart`): 34 screens (signed out, student,
  teacher) in English and Arabic, on a 360 x 800 dp phone: Flutter's 48 dp tap-target and text-contrast guidelines,
  and a full layout at 200% text (any overflow fails). Each case checks it really reached its screen. The test app can
  now start signed in and exposes its router.
* Fixed at 200% text: the welcome screen didn't scroll (buttons cut off by 696 px); the lesson resource card, both
  performance cards, the teacher's lesson-request card and the course editor's "Units" row ran out of width. Chips
  and buttons now sit under the text or wrap.
* Error red `#DC2626` → `#B91C1C`: the old red was 4.48:1 on the page background (under 4.5:1); the new one is at
  least 5.3:1 on every surface and 6.47:1 under white text.
* Teaching hours: the "remove hours" control was Material's chip delete icon (18 x 18 dp); it is now a 48 dp button
  whose tooltip names the hours ("Remove 9:00 AM–12:00 PM").
* Reduced motion: the option tiles and the onboarding sections follow the system "remove animations" setting
  (`AppDurations.of`).
* Already in place and checked: autofill for email, password, new password and one-time codes (password managers
  and paste work); errors shown on their fields; colour always paired with an icon or text.

### Checks run
| Check | Result |
|---|---|
| Accessibility sweep, first run | 24 of 136 failed: 5 layouts at 200% text, the error-red contrast, the 18 dp remove button, 2 unlabelled rows (the last moot after D40). A test flaw was also found and fixed: signing in adopts the profile language, so "teacher · en" had run in Arabic. |
| `scripts/check-all.ps1` | all passed: backend **191 unit + 137 integration**, mobile analyze clean, **319 tests** (+136 sweep; tests that found fields or text by spoken label now use the visible label) |
| Android emulator, system font at 200% | the welcome screen scrolls and its three buttons are reachable (they were cut off before) |

### Not verified
* Screen readers: not supported (D40).
* Dialogs, menus and error states inside screens are not part of the sweep (it opens each screen in its first state).
* Landscape and tablet sizes (the sweep uses a small phone in portrait).

## Phase 7b.1: Security review (2026-12-19)

### Implemented and tested
* Vulnerable packages fixed: `dotnet list package --vulnerable` reported a high-severity advisory in
  `Microsoft.Bcl.Cryptography` 10.0.2 (via SqlClient and IdentityModel) and two in the Identity packages 10.0.15.
  All Microsoft packages moved to 10.0.16, IdentityModel to 8.25.0, and `Microsoft.Bcl.Cryptography` is pinned to
  10.0.16 with central transitive pinning. The scan is now clean. (The build would have failed on the next restore
  anyway: NuGet audit warnings are errors.)
* Endpoint inventory test: every endpoint must be public on purpose (listed), or need a role policy (`/teacher/` the
  teacher policy, `/learning/` the student policy), or be listed as open to any signed-in user (`/me`, `/resources/`).
* Every response now defaults to `Cache-Control: no-store` and `Content-Security-Policy: default-src 'none';
  frame-ancestors 'none'`; endpoints that set their own keep them. The guardian page's CSP adds
  `frame-ancestors 'none'`. This also closes the Phase 6 gap "schedule `no-store` not covered by a test".
* Request bodies are capped at 1 MB (Kestrel); the two upload endpoints keep their own larger limits. A
  `Kestrel:Limits` entry in appsettings was tried first and had no effect, so the limit is set in `Program.cs`.
* Swagger UI works again in development: it sat after authorization, so the deny-by-default fallback answered 401.
* Android: backups and device transfer are off (tokens are keystore-bound); release signing reads the owner's
  `android/key.properties` (falls back to the debug key with a Gradle warning); `*.jks` and `*.keystore` are ignored.
* App: a release build refuses to start without an https `API_BASE_URL`.
* `docs/setup.md` has a new "Release build" section (upload key, `key.properties`, https address, .NET patch level).

### Reviewed, no change needed
Ownership filters in the 7a endpoints, HTML encoding in the emails and the guardian page, rate limits on every
credential, code and consent endpoint, JWT validation, the dev seed (Development only), app logging, the YouTube
WebView's navigation rules, and the git history (no secrets; only test fixtures). Flutter packages: no published
advisories; several are a major version behind (`file_picker`, `go_router`, `flutter_secure_storage`, `intl`),
left for after the MVP (D39).

### Checks run
| Check | Result |
|---|---|
| `dotnet list package --vulnerable --include-transitive` | before: 3 advisories (1 high via transitive packages, plus Identity); after: none in any project |
| `scripts/check-all.ps1` | all passed: backend **191 unit + 137 integration** (+1 endpoint inventory, +1 default `no-store`; header test extended), mobile analyze clean, **183 tests** (+2 release API address) |
| Running API (Kestrel) | 2 MB login body: 413 with the error envelope; 3 MB lesson PDF as the test teacher: 201 (then deleted); catalog response carries `no-store` and the CSP; `/swagger` 200 |
| `flutter build apk --release` (https API address) | built (58.5 MB); `aapt` shows `allowBackup=false`, `fullBackupContent=false`, the data extraction rules, not debuggable; the APK installed and opened on the `flutter_emulator` AVD at the welcome screen |

### Not verified
* Signing with a real upload key (needs the owner's key; the fallback path was used).
* The production .NET runtime patch level: this machine has the 10.0.15 runtime; the app's packages are patched,
  but hosting must run 10.0.16 or later (owner's deployment step).

## Phase 7a.4: Personal data and catalog (2026-12-19)

### Implemented and tested
* Data export (`GET /me/export`): profile, enrollments with lessons completed, quiz attempts, submissions, lesson
  requests, lessons and courses taught; the app saves it as `etutor-my-data.json` where the user chooses (D38).
* Account deletion (`POST /me/delete`, password required): sign-in data, names and free text erased, uploaded
  submission files deleted, open requests and future lessons ended, published courses archived, sessions revoked;
  grades and attempts stay, anonymised; the email can be used again.
* Guardian consent for under-18 students: sign-up asks; the guardian gets an email (student's language) with a link to
  a plain page in the API (`/consent/{token}`, strict CSP, POST to agree); until then joining courses and booking
  lessons return 422 `profile.guardian_consent_required`; the student can resend or change the address. Migration
  `GuardianConsent` (new table, `IsMinor` on student profiles; existing students count as adults).
* Tawjihi Grade 12 fields for 2026/2027 (Health; Science, Technology and Engineering; Languages, Humanities and
  Social Sciences; Business) seeded by migration `TawjihiFields`, with Scientific/Literary kept as "previous system".
* App: "Your data and account" screen (guardian status and resend, download, delete), Profile banner while consent is
  pending, under-18 switch and guardian email at sign-up; the profile is re-read when the app returns to the
  foreground, so a guardian's agreement (or a teacher's verification) shows without a restart.
* `share_plus` was tried for the export and removed: its current version needs a newer Kotlin than the Android
  project; `file_picker`'s "save as" is used instead.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 135 integration** (+2 account data, +3 guardian consent, catalog test updated), mobile analyze clean, **181 tests** (+5 account data, +1 under-18 sign-up) |
| Android emulator against the local API | new student "Sami" signed up as under 18: Grade 12 showed the four new fields and the two "previous system" streams; Profile showed the guardian banner; the guardian email's link opened the consent page in a browser, "I agree" showed "Thank you", and the app then showed "Agreed"; Download saved `etutor-my-data.json` to Downloads (valid JSON with the profile); Delete account asked for the password, signed out, and the account could no longer sign in |

### Not verified on a device
* The Arabic consent page and email (written and reviewed, not exercised by a test).
* Teacher account deletion (covered by the service code path; not run end to end).

## Phase 7a.3: Scheduling and videos (2026-12-19)

### Implemented and tested
* Schedule tab badge (D37): teachers see requests waiting for an answer; students see decisions made since they last
  opened the Schedule tab (kept on the device per user). It refreshes on app start, return to the foreground and tab
  switches; screen readers hear "N updates waiting".
* Time off can cancel the lessons it covers (ticked by default) in one transaction; the app says how many were
  cancelled (`cancelCoveredLessons` / `cancelledLessons`).
* "Request again" on declined or withdrawn requests and ended series opens the booking form with the same days, times,
  length and place (where still open).
* The booking form shows "Your time: …" when the student's clock differs from the teacher's, from the server's first
  lesson of each slot (new `POST /learning/bookings/preview`).
* Linked videos are re-checked with YouTube once a day (`VideoRecheckService`), sharing a daily scheduler with the
  file cleanup.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | backend **191 unit + 130 integration** passed (+1 time off and preview, +1 video re-check); the app step stopped at the format check (one test file edited after formatting); after formatting, app format check clean, analyze clean, **176 tests** passed (+6 scheduling updates) |
| Android emulator against the local API | as Lina: a request declined through the API raised a "1" badge on Schedule after returning to the app ("1 update waiting" for screen readers); opening Schedule cleared it; the declined card showed the teacher's note and "Request again", which opened the form with Wednesday 4–5 PM; with the emulator set to London the summary added "Your time: Wednesday · 1:00 PM–2:00 PM" (Amman is 3 hours ahead) |

### Not verified on a device
* The teacher badge and the time-off option (widget and integration tests cover them).
* A real YouTube deletion (the re-check is tested with a fake provider).

## Phase 7a.2: Content and assessments (2026-12-18)

### Implemented and tested
* Lesson PDFs in the app: teachers pick a PDF (file picker), give it a title and say whether it is required; it
  uploads with a progress bar and is malware-scanned (D35); teachers and students open PDFs in the device's viewer.
* Lesson notes are Markdown (headings, bold, italic, lists, quotes, code, links) rendered by the app's own widget on
  the `markdown` parser; raw HTML is shown as text; links open outside the app only if https. Each paragraph and list
  item takes the direction of its own text, and so does the notes editor. Teachers get a formatting hint and a preview.
* Course editor: edit course title, description and teaching language; edit unit title and description; move units,
  lessons and resources up or down (new `PUT /teacher/resources/{id}/position`).
* Assessments: rename and delete topics on a new Topics screen (new `PUT /teacher/topics/{id}`); quiz settings for the
  lesson link, opening and due dates, and which attempt counts; per-question points and order in the quiz editor;
  difficulty in the question form. The app used to send empty dates and lesson links when saving settings, wiping
  them; it now keeps them.
* A quiz or exam attached to a lesson counts toward finishing it (D36): `LessonCompletion` checks required resources
  and attached quizzes (passed, when there is a pass mark), after resource progress and after quiz submission; lesson
  progress lists the quizzes, and the student's lesson page shows them with "Done" / "To do".

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 128 integration** (+1 resource order, +1 lesson quiz completion, +1 topic rename), mobile analyze clean, **170 tests** (+7 content editing, +4 quiz settings, difficulty) |
| Android emulator against the local API | teacher (Arabic): course details card, Markdown notes typed and previewed (bold, LTR paragraph and bullets inside the Arabic layout), notes saved; "Add PDF" opened the Android picker, the title was prefilled, the PDF uploaded and opened in the device's PDF viewer; student (English): notes rendered with bold and bullets, the PDF opened in the viewer, marking it done completed the lesson |

### Not verified on a device
* Moving units, lessons, resources and questions, topics, quiz settings dates and the lesson quiz list (widget and
  integration tests cover them).

## Phase 7a.1: Accounts, file safety and operations (2026-12-18)

### Implemented and tested
* Backend: email verification and password reset with emailed 6-digit codes (`AccountCode` table, migration
  `20261218121206_AccountCodes`, `AccountCodeService`, D35): codes are hashed, single-use, valid 15 minutes,
  5 attempts, one per minute; "forgot password" never reveals accounts; a reset signs out every session. Emails in
  English or Arabic (the user's language), plain text and HTML, through `IEmailSender`: a local `.eml` folder in
  development, SMTP in production (startup refuses otherwise). `MeDto.emailVerified`.
* Backend: uploads are malware-scanned before storage (`IFileScanner`: ClamAV over clamd INSTREAM in production, an
  EICAR-only test scanner in development; fail closed). A daily job removes unused uploaded files and stray bytes
  after one day. `teachers list|verify|reject` server command (verification needs a confirmed email; logged).
  Forwarded headers trusted from listed proxies only.
* App: "Forgot password?" on sign-in (email carried over → code and new password → back to sign-in); a Profile banner
  until the email is confirmed, with a code screen and a resend countdown; Edit profile (name, language, country with
  its time zone), Study details (grade, stream, subjects within the curriculum) and Teaching profile (headline, bio,
  accepting students); the Settings language is saved to the profile. 38 new EN/AR strings.
* Fixes found on the way: the router re-ran redirects on every profile change, which reopened a screen the user had
  just closed (now only on sign-in status or role changes); seven older Arabic messages used Arabic-Indic digits
  (D15), now Western, with a test that keeps it so; emails inside Arabic sentences are isolated so punctuation stays
  in place.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **191 unit + 125 integration** (+9 scanner, +11 accounts, files, teachers, proxy), mobile analyze clean, **158 tests**; after the device fixes the app suite is **159** (+1 digits test) |
| `teachers list all` against the dev database | lists the four teachers and flags the two with unconfirmed email |
| Android emulator (Arabic, teacher) against the local API | Profile banner shown; "Send a new code" wrote an Arabic `.eml` (plain + HTML); entering its code confirmed the email and removed the banner; Teaching profile bio saved (server shows it); signed out, "Forgot password?" carried the email over, the emailed code and a new password reset it, and the new password signed in |

### Not verified on a device
* Edit profile, study details and the Settings language sync (covered by widget tests).
* ClamAV itself (the protocol is tested against a stand-in server; a real clamd needs Docker, see setup.md) and SMTP
  delivery through a real provider (needs the owner's account).

## Phase 6: Scheduling (2026-12-16)

### Implemented and tested
* Backend: `Scheduling` domain (availability rules, time off, booking requests and slots, recurring bookings, lesson
  sessions, slot reservations) with migration `20261216191239_Scheduling`; pure `SchedulingRules` (15-minute grid,
  occurrences in the teacher's zone with DST handling, availability fit, overlap); `AvailabilityService`,
  `BookingService`, `SessionService` and `SchedulingController` (D33, proposed). Approval creates the sessions, the
  reservations and the approved enrollment in one transaction; the reservation key makes double booking impossible,
  including under parallel approvals.
* App, student: "Private lessons" card on the course page opens the booking form (length, days, start times, dates,
  where, message, a summary with "N lessons a week" and "Nothing is reserved until the teacher approves"); a Schedule
  tab with Upcoming (by day, Join for online lessons, Cancel) and Lesson requests (status, Withdraw).
* App, teacher: Schedule tab with Lesson requests (clashes flagged; approve sheet with slot choice and meeting link;
  reject) and Upcoming (Move, Cancel, Join); weekly hours and time off editor. 98 new EN/AR strings; messages for every
  `booking.*` code.
* Fix: dates in Arabic used Arabic-Indic digits; they now use Western digits like times (D15), also in assignments.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **182 unit + 114 integration** (+18 rules, +6 scheduling), mobile analyze clean, **151 tests** (+11 scheduling) |
| Android emulator (flutter_emulator, Asia/Amman) against the local API | teacher (Arabic): weekly hours edited and saved; student (English): booking form showed unavailable days dashed and labelled, Sunday 5 PM and Tuesday 6 PM for 8 weeks, "16 lessons in total", request listed as "Waiting for teacher"; a second student's clashing request was flagged in the teacher's list; approving the first created 16 sessions and approved the enrollment; approving the clash was refused with the localized "just booked" message; a session was moved to 5:30 PM (server kept the original time, status Rescheduled) |

### Not verified on a device
* Student cancelling and withdrawing, ending a series, time off in the app, and the 2-hour length (covered by
  integration and widget tests).
* A device in a different time zone from the teacher's, and a real DST change (covered by unit tests).

## Phase 5b: Performance by topic (2026-12-16)

### Implemented and tested
* Backend (no schema change): `PerformanceRules` (Domain, pure: grouping topic → unit → lesson → untagged, points-based
  percent, levels, weakest first) and `PerformanceService`, computed on read from submitted attempts; unanswered
  questions count as wrong (D32, proposed). Endpoints: `GET /learning/courses/{id}/performance` (student, own results),
  `GET /teacher/courses/{id}/performance` (class: each topic with students who need work, each student with their
  weakest topic) and `.../performance/students/{studentId}`; all `private, no-store`, other users' courses 404.
* App, student: a "Performance by topic" card on the course page opens the overall score and each topic weakest first,
  with a bar, the percent, the level written out ("Needs work" / "Getting there" / "Strong" / "Too early to tell") and
  "N of M right". Each row is read as one sentence by screen readers.
* App, teacher: a "Class performance" card in the course editor opens topics across the class ("2 students · 1 needs
  work") and students with their weakest topic; tapping a student opens their results.
* App, question form: a topic picker with "New topic"; editing a question now keeps its topic, unit, lesson and
  difficulty (it used to send them empty). Message for `assessment.topic_exists`. 32 new EN/AR strings.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **164 unit + 108 integration**, mobile analyze clean, **140 tests** (+7 performance tests) |
| Android emulator (flutter_emulator) against the local API, seeded course with two topics and two students | student: card on the course page, 63 % overall, Energy 25 % "Needs work" first, Forces 100 % "Strong", "Unit: Motion" "Too early to tell" (numbers match the answers given); teacher: class view (Energy 63 %, Forces 67 %, each "1 needs work"), students with weakest topic, a student's page; question form: existing topics listed, "Momentum" created and selected, saved question carries the topic on the server; class view in Arabic mirrors correctly |

### Not verified on a device
* The student screen in Arabic (the teacher screen was checked), the empty and error states (covered by widget tests).
* Very large classes (results are computed per request; see L21).

## Phase 5b.2: Assignments, mobile (2026-12-07)

### Implemented and tested
* Student: an "Assignments" section on the course page (due date, points, status: not started / draft / handed in
  (late) / grade / closed). The assignment screen shows the instructions, an answer field that autosaves as a draft
  ("Draft saved" is announced), attached files (add through the system picker with upload progress, open, remove), and
  "Hand in" (disabled until there is text or a file). After handing in, a note explains that changes make it a draft
  again; graded work shows the grade and the teacher's feedback and becomes read-only.
* Teacher: an "Assignments" section in the course editor (due date, points, handed-in count, "N to grade") with "New
  assignment" (title, instructions, maximum points, optional due date and time). The assignment screen shows status
  actions (publish, unpublish while nobody has started, archive, delete drafts) and handed-in work, ungraded first, with
  late flags. The review screen shows the answer and files (open) and grades with feedback ("Update grade" to re-grade).
* `ApiClient.upload` (multipart with progress) and `ApiClient.download` (bytes, with the error envelope on failure);
  `FileGateway` for picking and opening files (D31, proposed). Routes `/s/assignments/:id`, `/t/assignments/:id`; EN/AR
  strings with plural forms; messages for the `assignment.*` error codes.
* The "file attached" confirmation is announced to screen readers rather than shown as a snackbar, which covered the
  Hand in button.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend 155 unit + 106 integration, mobile analyze clean, **133 tests** (+10 assignment tests) |
| Android emulator (flutter_emulator) against the local API | student: section and card, autosave of the answer, PDF attached through the system picker and accepted by the server, file opened in the device PDF viewer, handed in; teacher: "1 to grade" in the course editor, handed-in list, review screen, grade 8.5 with feedback saved; student: card shows "8.5 / 10", screen shows grade and feedback and is read-only |

### Not verified on a device
* Images (PNG/JPEG) uploads, removing a file, the 10 MB and 5-file limits (covered by widget/cubit and backend tests).
* Creating an assignment from the app's settings form (the device run used an API-created assignment), unpublish,
  archive and delete.
* Late work on the device, and the Arabic layout of these screens.

## Phase 5b.2: Assignments, backend (2026-12-07)

### Implemented and tested
* Migration `AssignmentSubmissions`: `AssignmentSubmissions` (one per student and assignment, composite enrollment FK,
  status/grade check constraints, `RowVersion`) and `SubmissionFiles`; new file purpose `SubmissionFile`.
* `AssignmentRules` (Domain, pure): file type from bytes, accepting work, late flag with grace, editing, content, grade
  range, status changes (D30, proposed).
* Teacher: create/update/publish/archive/delete assignments (max points, availability, due date, unit/lesson placement),
  list handed-in work (ungraded first, late flag, file count), open a submission and its files, grade with feedback.
* Student: course assignments with my status and grade, save text, attach/remove PDF/PNG/JPEG files, hand in (late work
  marked; activity recorded), download own files; graded work is final; archived assignments are read-only.
* The quiz endpoints now ignore assignments; `NoStore()` moved to the shared API controller base.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend **155 unit** (+11) and **106 integration** (+5), mobile analyze clean, 123 tests |
| Migration applied to the dev database | yes (creates two tables; nothing else changed) |

### Not done yet
* App screens for assignments (next), and performance by topic.

## Phase 5b.1: Quizzes and mock exams, mobile (2026-12-01)

### Implemented and tested
* Student: a "Quizzes and mock exams" section on the course page (approved students): questions, time limit, attempts
  left, best score, and Start / Resume / Try again (or why it can't start). The quiz screen shows one question per page
  with progress, saves each choice in the background (optimistic, restored if the save fails), has Previous/Next, and
  asks before submitting (saying how many are unanswered). A countdown (read out at 5 and 1 minutes) reloads the attempt
  when time is up. The result shows the score, percent and pass mark, then each question with the correct answers, the
  student's choices and the explanation, or a note when the teacher hides the review.
* Teacher: a quizzes section in the course editor with "New quiz" (settings form: quiz or mock exam, title, instructions,
  time limit, attempts, pass mark, review, shuffling). The quiz editor shows the settings summary, status, and the
  ordered questions with their answer key; while a draft: new question (single choice, several answers, true/false,
  2-6 answers, points, explanation), add from the course's question bank (search, multi-select), edit (a question
  students have answered is saved as a copy) and remove; publish/unpublish/archive/delete as the backend allows; a
  results screen per student.
* Routes `/s/quizzes/:id` and `/t/quizzes/:id`; English and Arabic strings (plural forms) and messages for the
  `assessment.*` error codes.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed: backend 144 unit + 101 integration, mobile analyze clean, **123 tests** (+15 quiz tests) |
| Android emulator (flutter_emulator) against the local API | teacher: quizzes section, editor, new true/false question saved and added, publish; student: quiz card, timed attempt, single and multiple choice saved, submit confirmation, score 1/4 (all-or-nothing on a partly answered question), review with explanations, course card updated to "1 attempt left" / "Best score 1 / 4" / "Try again" |

### Not verified on a device
* The teacher results screen, the bank picker and editing a locked question (covered by widget/cubit tests only).
* Auto-submit when the countdown reaches zero (covered by the cubit test and backend tests).
* The correct-answer toggle in the question form was moved down 12 dp to line up with its field after the device run;
  that tweak has not been re-checked on the emulator.
* Arabic layout of the quiz screens.

## Phase 5b.1: Question bank, quizzes and mock exams, backend (2026-12-01)

### Implemented and tested
* Migration `QuestionBankAndQuizzes`: Topics, Questions, QuestionOptions, Assessments, AssessmentQuestions, Attempts,
  AttemptQuestions, AttemptAnswers, AttemptAnswerOptions, with check constraints, `UX_Attempts_OneInProgress`, the
  `(EnrollmentId, StudentId)` composite FK, and unit/lesson links that are cleared when a draft unit or lesson is deleted.
* `AssessmentRules` (Domain, pure): deadline = min(time limit, due), 30 s grace, availability window, attempt limits,
  all-or-nothing scoring, option rules per type, deterministic shuffle, review policy, counted score (highest/latest),
  status changes.
* Teacher: topics, question bank (filter/search/paging; locked questions are copied on edit; used ones retired on delete),
  quizzes and exams (settings, ordered questions with points for drafts, publish/archive, delete drafts, results per student).
* Student: course quizzes with attempts used and counted score; start/resume (questions frozen, order and options shuffled
  per attempt, questions locked), save answers, submit (server scoring, activity recorded), lazy auto-submit, my attempts.
* `ActivityRecorder` shared by progress and assessments (last activity + the student's day).

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed (mobile 108) |
| Backend unit tests | **144 passed** (+26 assessment rules) |
| Backend integration tests | **101 passed** (+9: full flow with hidden key and server score, review "never", resume and limits, deadline and auto-submit, invalid answers, copy-on-edit, teacher rules, access, deleting a draft lesson with questions) |
| Migration applied to the dev database | yes |

## Phase 5a: Learning progress, mobile (2026-11-30)

### Implemented and tested
* Player: samples the embed's playhead every second; `WatchTracker` turns samples into watched segments (seeks and pauses
  close a segment); reports every 15 s and on leaving (failed batches retried); resumes from the last position; shows
  "N% watched" / "Watched" (decision D28).
* Lesson: opening records the visit ("In progress"); documents and links have "Mark as done" (then "Done" with a check);
  notes-only lessons have "Mark lesson as done"; video tiles show watch progress; progress refreshes after the player.
  Confirmations are announced and give light haptic feedback.
* Progress shown with `AppProgressBar` (bar + "3 of 5 lessons", one spoken label): My learning, the course page (plus a
  status icon per lesson) and the teacher's student list (with "Last active" or "Not started yet"). Lesson counts use
  plural forms in English and Arabic.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed (backend 118 unit + 92 integration) |
| Mobile tests | **108 passed** (+15: watch tracker, sample parsing, plural forms, reports and failed reports, lesson open/mark done/notes-only/video progress, My learning bar, teacher list) |
| Emulator (Google Play image) vs. local API | lesson opened → "In progress"; ~45 s of the video → 4 reports, "16% watched" in the player, "20% watched" on the lesson after leaving; database: duration 213 s filled from the player, 20.93 % coverage, position 45 s, 45 s of activity today |

### Found and fixed
* "0 of 1 lessons": lesson counts now use ICU plurals (Arabic one/two/few/many forms too).
* Awaiting the haptic could hold back the confirmation message; it no longer waits.

## Phase 5a: Learning progress, backend (2026-11-30)

### Implemented and tested
* Migration `LearningProgress`: `LessonProgress`, `ResourceProgress` (watched bitmap, coverage, position) and
  `EnrollmentDailyActivity`, with check constraints; progress cascades from its lesson/resource and restricts on the enrollment.
* `ProgressPolicy` (Domain, pure): 5-second buckets, only fully watched buckets count, a short final bucket counts when the
  end is reached, unique coverage, video done at 90 %, lesson done when all required resources are (notes-only lessons when
  marked done).
* `ProgressService` + endpoints: open lesson, mark lesson done, mark document/link done, batched video reports. Each write
  updates the enrollment's last activity (set-based, no row-version clash) and the student's local day in one transaction;
  a lost race inserting the first progress row is retried once. Reports are validated (segment count, 600 s cap, positions).
* Course progress everywhere it's shown: lesson status in the student's outline, completed/total lessons on "My learning"
  and on the teacher's student list (with last activity).

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed |
| Backend unit tests | **118 passed** (+16 progress rules) |
| Backend integration tests | **92 passed** (+8: open never completes, 90 % completes the lesson and every view agrees, daily activity, re-watching doesn't inflate, required vs optional resources, notes-only lessons, only approved students, invalid reports, player-supplied duration) |
| Migration applied to the dev database | yes |


## Phase 4b: Video, mobile (2026-11-24)

### Implemented and tested
* Teacher: "Add video" in the lesson editor. The dialog sends the link itself and stays open while YouTube is checked, so a
  refusal (not found/private, embedding off, YouTube unreachable) appears under the link field and is announced to screen
  readers. Video rows show the duration (or "YouTube" without an API key) and an unavailable state.
* Student: video tiles in the lesson (16:9 thumbnail with reserved space, scrim, 64 dp play button, duration badge at the
  trailing edge, one spoken label). Tapping opens `/s/videos/:id`, which fetches playback details from the authorized
  endpoint and plays the official YouTube embed (privacy-enhanced, captions and interface in the app language, YouTube's
  controls, fullscreen in landscape). Loading and localized error states with retry.
* Player built on `webview_flutter` with an app-identifying `Referer` (decision D26); links out of the player open in the
  YouTube app or browser. Video error codes localized (EN/AR).

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` | all passed (backend 102 unit + 84 integration) |
| Mobile tests | **93 passed** (+9: duration format, video JSON, tile label and tap, unavailable tile, player load and error, embed URL, add-video refusal stays in the dialog, accepted video appears) |
| Emulator (Android 15, Google Play image) vs. local API | teacher's unknown link refused inline by real YouTube; real video added; student sees the tile and plays it (video element at 1280x720, playhead advancing, audio active); fullscreen rotates to landscape and back |

### Found and fixed
* Every video failed with YouTube error "152 - 4" ("This video is unavailable") inside the app, even YouTube's own embed demo.
  Cause: YouTube now requires embeds to identify the app via the referrer, and `youtube_player_iframe` 5.x can't set it
  without also breaking the player host. Replaced with a small WebView embed that sends the referrer (D26).
* The first emulator (ATD image) showed a blank player: those images can't render WebView video (L17).

## Phase 4a: Video, backend (2026-11-24)

### Implemented and tested
* Migration `VideoAssets`: `VideoAssets` table (unique per teacher + provider + video ID, status check), `LessonResources.VideoAssetId`
  and a widened check constraint (exactly one source per resource type: document, link or video).
* `IVideoProvider` abstraction (Application) with `YouTubeVideoProvider` (Infrastructure): strict link parsing (watch, youtu.be,
  shorts, embed, live, nocookie, bare IDs), Data API lookup with the key in a header, keyless oEmbed fallback, 10 s timeout,
  failures mapped to 503.
* `POST /teacher/lessons/{id}/resources/video`: ownership first, then the provider check; the video's own title by default;
  one `VideoAsset` per teacher and video, refreshed on every link; parallel duplicates answered with 409.
* `GET /resources/{id}/playback` for the owner teacher or approved students (`no-store`); lesson resources now carry
  video duration, thumbnail and status. New `ErrorType.Unavailable` → 503.

### Checks run
| Check | Result |
|---|---|
| `scripts/check-all.ps1` (format, build with warnings as errors, all tests, mobile analyze/tests) | all passed |
| Backend unit tests | **102 passed** (+36: link parsing incl. look-alike hosts, ISO durations, Data API mapping, key in header, oEmbed fallback, network failures) |
| Backend integration tests | **84 passed** (+12: add video, reuse and custom titles, invalid links, refused videos (404/embedding/outage), other teachers, playback authorization, unavailable videos, non-video resources) |
| Migration applied to the dev database | yes |
| Real YouTube oEmbed responses (public video → 200 with title; unknown ID → 400) | match the provider's mapping |

## Phase 3b: Courses & enrollment, mobile (2026-11-18)

### Implemented and tested
* Role shells (bottom navigation, per-tab stacks): students `/s/learning`, `/s/discover`, `/s/profile`; teachers
  `/t/courses`, `/t/requests`, `/t/profile`. `redirectFor` keeps each role in its own area; Home became the Profile tab.
* Teacher: course list, create course (curriculum → grade → subject cascade), course editor (units, lessons, status
  menus, publish/archive, delete drafts), lesson editor (fields, notes, https links), enrollment requests
  (Pending/Students tabs, approve, decline with note, remove, infinite scroll).
* Student: Discover (debounced search, subject filter for the student's grade, infinite scroll, stale results dropped),
  teacher profile with "Request to join", My learning, course (outline when approved, status banner otherwise,
  withdraw), lesson (notes, links opened externally, PDF "coming soon").
* `LoadableCubit<T>`, `Paged<T>`, `ApiClient.delete`, shared status chips, dialogs and `LoadableView`.

### Checks run
| Check | Result |
|---|---|
| `flutter analyze` | no issues |
| Mobile tests | **84 passed** (+ redirect by role, discover paging/debounce/stale results, request queue, profile → request, course/lesson screens, link opening) |
| `scripts/check-all.ps1` | all passed (backend 66 unit + 72 integration) |
| Android 15 emulator vs. local API | teacher creates, fills and publishes a course; student discovers, requests; teacher approves; student opens the lesson and its link |

### Found and fixed
* Text dialogs disposed their controller while the closing animation still built the field (crash in debug). The
  dialog now owns its controller; caught by a widget test.
* Lesson links could not open on Android 11+ (package visibility): added an https `VIEW` query to the manifest.
* Dialog buttons stretched full width (theme minimum size); dialogs now use a compact action style.

## Phase 3a: Courses & enrollment, backend (2026-11-18)

### Implemented and tested
* Migration `CoursesAndEnrollments`: Courses, Units, Lessons, LessonResources, StoredFiles, Enrollments with composite
  FKs (grade/year in the course's curriculum, subject taught at the grade, lesson's course = its unit's course),
  CHECK constraints (status ranges, resource type ↔ source), filtered unique index for active enrollments, row versions.
* Teacher content: courses (create, edit, status rules), units and lessons (create, edit, status, reorder, delete drafts),
  resources (HTTPS links, PDF upload with signature check), outline with counts.
* Enrollment: request (409 on duplicates, even concurrent), withdraw, teacher queue (paginated), approve/reject/revoke
  with notes; transitions are pure, unit-tested rules.
* Discovery: verified, accepting teachers filtered by curriculum/grade/subject/search (paginated, no N+1); teacher
  profile with published courses and the caller's enrollment status.
* Student access: course summary vs. outline, lesson detail and document download only with an approved enrollment.
* Shared pagination contract, 409 for concurrent edits, local file storage with path-traversal guard.

### Checks run
| Check | Result |
|---|---|
| `dotnet format`, `dotnet build` (warnings as errors) | clean |
| Backend unit tests | **66 passed** (+ enrollment transitions, course status rules, link rules) |
| Backend integration tests | **72 passed** (+ cross-teacher 404s, student → teacher 403s, approval gating, revoke/withdraw, concurrent duplicate requests, discovery filters/verification, pagination, PDF validation and download authorization) |

### Found and fixed
* "My enrollments" returned 500: ordering after projecting into a record isn't translatable by EF Core. Caught by an
  integration test; the query now orders before projecting.
* The decision endpoint's response could fail for courses with more than 50 enrollments (it re-read a page); replaced
  with a single-row projection.

## Phase 2: Authentication & profiles (2026-11-18)

### Implemented and tested

**Backend**
* Domain: `UserProfile`, `TeacherProfile` (verification status), `StudentProfile` (curriculum, grade, optional
  stream, subjects), `RefreshToken`. Migration `UsersAndAuthentication`: ASP.NET Core Identity tables on the same
  `DbContext`, roles seeded, composite FKs tying grade/stream to the student's curriculum, unique token-hash index.
* Registration (student and teacher), sign-in with lockout, refresh-token rotation with reuse detection,
  sign-out, and own-profile read/update endpoints (`/me`, `/me/student`, `/me/teacher`) with role policies.
* Catalog consistency rules (curriculum offered in country, grade/stream/subjects belong to it) with field errors.
* Deny-by-default authorization, stricter rate limit on credential endpoints, JWT bearer in Swagger UI.
* Transactions: account + profile + first refresh token are written atomically (retried as a unit).
* `seed-dev` command for demo accounts; `setup.ps1` creates a local JWT signing key in user-secrets.

**Mobile**
* Secure token storage (Keystore), `AuthInterceptor` (one shared refresh for concurrent 401s, retry, sign-out on
  rejection, session kept when offline), app-wide `SessionCubit`, session-driven routing with splash/restore.
* Screens: welcome, sign-in, 3-step student sign-up (curriculum → grade/stream/subjects → account), teacher
  sign-up, signed-in home with profile and teacher verification banner, sign-out. EN/AR (75 strings each).
* Design system: `AppTextField` (visible label, helper, inline error, password toggle, autofill hints),
  `AppFlowScaffold`, `AppPrimaryButton` (busy state).

### Checks run

| Check | Result |
|---|---|
| `dotnet format --verify-no-changes`, `dotnet build` (warnings as errors) | clean |
| Backend unit tests | **41 passed** (+ token service, validators) |
| Backend integration tests (real API + LocalDB) | **51 passed** (+ registration rules, lockout, enumeration-safe errors, refresh rotation/reuse, forged/expired/tampered tokens, role 403s, own-profile isolation, auth rate limit) |
| `flutter analyze`, `dart format` check | clean |
| Mobile tests | **70 passed** (+ interceptor concurrency/refresh outcomes, session restore, routing rules, full sign-up/sign-in/sign-out widget flows, validation, logo layout regression) |
| Android emulator (API 35) against the local API | Welcome → sign-in → home; force-stop + relaunch restores the session from the Keystore; sign-out calls `/auth/logout` (204) |

### Found and fixed during the phase

* Refresh flow draft discarded successful refreshes (caught in review before running); rewritten.
* A network failure during token refresh would have signed users out; the interceptor now distinguishes
  "rejected" from "unreachable".
* Welcome logo stretched to full width on the device; fixed with a regression test.
* Test client did not parse enums as strings (API contract); fixed in the test envelope reader.

### Not done / not verified

* Email verification, password reset and in-app profile editing (D21, L8, L9).
* Not run on a physical device or iOS.

## Phase 1: Foundation (2026-11-14)

### Implemented and tested

**Backend** (`backend/`, .NET 10 LTS, central package versions in `Directory.Packages.props`)
* Four projects with an enforced dependency rule: Domain → Application → Infrastructure → Api.
* Catalog domain: countries, curricula (many-to-many availability), streams, grade levels, global subjects,
  grade–subject links, academic years. Names are stored as localized JSON (en/ar).
* EF Core code-first with the first migration `InitialCatalog`: explicit keys and lengths, unique
  indexes, alternate keys for future composite FKs, check constraints, RESTRICT delete by default,
  reference data seeded through migrations.
* Read-only catalog API (6 endpoints) with `Accept-Language` localization.
* Response envelope, error codes → status mapping, validation envelope, envelopes for
  404/405/429/500, global exception handler (no internal details leaked).
* Serilog structured logging with trace IDs, stable event names, request logging with route templates.
* Rate limiting, deny-by-default CORS, security headers, health check (`/health` incl. DB), Swagger UI.

**Mobile** (`mobile/`, Flutter 3.29)
* MVC structure: views → controllers (Cubit) → models (repository interfaces) ← data (API repositories).
* `ApiClient`: never throws for expected failures, parses the envelope, typed failures (network, timeout,
  validation, not found, rate limited, server, invalid response…), trace ID propagation.
* Localization: English (default) + Arabic via ARB files; language picker in Settings; app-wide RTL switch;
  `Accept-Language` sent on every request; catalog names reload when the language changes.
* Design system: color/spacing/radius/type tokens from the approved direction, theme built from tokens,
  components (`AppChoicePill`, `AppOptionTile`, skeleton/empty/error states, step progress).
* First screen: onboarding "What are you studying?" (country → curriculum) against the real API, with
  loading, empty, error-with-reference and retry states.
* Logging facade, global error hooks, controller error observer.

### Checks run (all passing)

| Check | Result |
|---|---|
| `dotnet format --verify-no-changes` | clean |
| `dotnet build` (warnings as errors, recommended analyzers) | 0 warnings, 0 errors |
| Backend unit tests | **27 passed** (domain, seed integrity, result mapping, architecture rules) |
| Backend integration tests (real API + SQL Server LocalDB, DB rebuilt from migrations) | **23 passed** (catalog incl. Arabic, 400/404/405/429/500 envelopes, no leakage, headers, health, rate limit) |
| `dart format` check, `flutter analyze` (strict casts, extra lints) | clean / no issues |
| Mobile tests | **40 passed** (API client, controllers, widget flows incl. RTL switch, WCAG contrast of tokens, translation completeness) |
| Manual: API + Flutter web in the browser at 375 px | Countries/curricula load from the API; selection works; switching to Arabic mirrors the layout and reloads names in Arabic |
| `scripts/check-all.ps1`, `scripts/db-update.ps1` | pass |

### Not yet verified

* Not run on a physical Android device or on iOS.

### Android emulator check (2026-11-17)

* `flutter build apk --debug` succeeds; the app runs on the Android 15 (API 35) emulator against the local API.
  The app log and the server log show the same trace ID for `GET /api/v1/catalog/countries`.
* Country → curriculum selection works; Continue is enabled after a choice.
* Found and fixed: button labels (and the app bar, inputs and snackbars) rendered in Roboto instead of
  Figtree, because component themes received text styles without the font family. Fixed in `AppTheme`;
  regression tests added in `test/design_system/app_theme_test.dart`.
* Found and fixed: with the API stopped, the emulator's network bridge makes connections hang until the
  10 s connect timeout, which the app reported as "the server is taking too long". Connect timeouts now map
  to the "can't reach the server" message (EN/AR); only a slow response after connecting counts as a timeout.
  Verified on the emulator: correct message with the API down, and "Try again" recovers once it's up.
  Regression test added in `test/core/api/api_client_test.dart` (mobile tests: **45 passed**).

### Found and fixed during the phase

* The design token for muted text on teal failed WCAG AA (4.20:1). The contrast test caught it; the token and mockups were fixed.
* Dio 5.11 added `transformTimeout`; the analyzer's exhaustiveness check caught the gap in error mapping.
