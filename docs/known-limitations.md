# Known Limitations

Updated at the end of every phase. Items move to "Resolved" with the phase that fixed them.

## Open

| # | Area | Limitation | Plan |
|---|---|---|---|
| L1 | Catalog content | Seeded curricula, streams, grade names and 2026/2027 calendar dates are **reasonable defaults that need product-owner review**. In particular, Jordan's Tawjihi recently moved to a field-based structure; only the classic Scientific/Literary streams are seeded. | Review the list in `CatalogSeedData.cs`; corrections ship as a migration. |
| L3 | Onboarding | The "Continue" button shows "Account creation is coming soon". Sign-up arrives in Phase 2. | Phase 2 |
| L4 | Dark mode | Dark tokens are designed but not implemented. The app is light-only. | After MVP |
| L5 | Eastern Arabic digits | No number formatting exists yet. The Western-digits default (D15) and its setting will be implemented with the first numeric UI (Phase 3). | Phase 3 |
| L6 | Platforms | Verified on the Android 15 emulator and Flutter web. Not yet on a physical Android device; iOS needs macOS to build. | iOS later |
| L7 | Rate limiting | Per-IP partitioning is wrong behind a proxy unless forwarded headers are configured. | Deployment phase |
| L8 | Accounts | No email verification and no password reset (needs an email provider). | Decision D21 |
| L9 | Profile | The app shows the profile but has no edit screens yet; the API (`PUT /me`, `/me/student`, `/me/teacher`) is implemented and tested. Changing the language in Settings is not yet saved to the server profile. | Phase 3 |
| L10 | Teachers | Teacher verification has no admin screen; set `TeacherProfiles.VerificationStatus = 1` with SQL or use `seed-dev` accounts. | Admin tooling later |
| L12 | Files | Uploaded PDFs are not malware-scanned, and local-disk storage is development-only (single server). Deleting a unit that contains documents leaves their files on disk (rows are removed by cascade). | Before production: scanning + blob storage + cleanup job |
| L13 | Content | No server-side rich-text/Markdown rendering: lesson notes are stored as plain text and displayed as-is. | Phase 5 (lesson viewer) |
| L14 | Mobile content | Assignment files can be uploaded and opened in the app (D31), but lesson PDFs still cannot be uploaded or viewed from the app (API supports both); course details, unit descriptions and resource reordering are not editable from the app. | Phase 5 (lesson viewer / uploads) |
| L15 | Video | Without a YouTube API key, linked videos have no duration, and private videos can't be told apart from videos with embedding turned off. Video status is checked only when a video is linked: a video deleted or made private on YouTube later still appears until it is linked again (playback then fails in the player). | Configure `YouTube:ApiKey`; periodic re-check later |
| L16 | Video | Unlisted YouTube IDs can be copied and shared outside the app; YouTube offers no signed URLs or DRM for ordinary channels (decision D3). | Another provider with signed playback (post-MVP) |
| L17 | Video | Android "ATD" emulator images (e.g. the `Pixel_6_Pro_API_35` AVD) can't render WebView video: the player area stays blank. Use a Google APIs / Play Store image (e.g. `flutter_emulator`) or a real device to test playback. | Test-environment only |
| L20 | Video | Watch tracking reads the `<video>` element of YouTube's embed page (D28). If YouTube changes that page, tracking stops (playback still works) until the script is updated. | Watch YouTube changes; revisit with a newer player package |
| L19 | Progress | Video progress is reported by the client, so a modified app could fake it. It is fine for learning analytics, not for certification-grade proof (design section 9). | By design |
| L21 | Assessments | Phase 5b is complete: quizzes and mock exams, assignments, and performance by topic (backend and app). Uploaded submission files are not malware-scanned (planned for Phase 7). Topics can be created and chosen in the app's question form but not renamed or deleted there (the API can delete them). Performance by topic is computed on each request from all attempts in the course, which is fine at class scale but would need an aggregate table for very large courses. Assignments are not part of performance by topic (they have no topics). The app doesn't yet offer difficulty, due dates, availability windows, per-question points overrides or reordering questions (the API supports them). A quiz attached to a lesson doesn't yet count toward that lesson's completion. Questions are text only (no images or formulas). | Mobile / Phase 7 |
| L22 | Scheduling | No reminders or notifications yet: the teacher learns about a request, and the student about a decision, only by opening the Schedule tab (Phase 7). Sessions are created at approval for the whole period (at most 26 weeks); a series can't be extended, only requested again. Time off added after approval does not cancel sessions already created; the teacher cancels them. The teacher can't change weekly hours of an approved series or move it as a whole, only single sessions. The booking form shows times in the teacher's time zone (labelled) while the Schedule tab shows the device's; a student in another zone has to convert when booking. Time zones use the server's `TimeZoneInfo` data (Windows/ICU), not a bundled tz database. There is no attendance, lesson notes or payment (payments need approval). | Phase 7 |
| L11 | Mobile logs | On Android, flutter_secure_storage 10 logs `EncryptedSharedPreferences initialization failed … Falling back to custom ciphers` at startup (legacy-format check). Harmless: tokens are stored and read correctly. | Watch library updates |

## Resolved

| # | Resolved in | Note |
|---|---|---|
| L2 | Phase 1 | Fonts bundled: Figtree (static weights 400–700, upstream erikdkennedy/figtree) and IBM Plex Sans Arabic (google/fonts), with their OFL licences, in `mobile/assets/fonts/` (~1.2 MB). Verified on Flutter web: Arabic renders on the first frame without a network font download. |
| — | Phase 1 | Design token `onPrimaryMuted` (#CCE7E3 on teal) failed WCAG AA (4.20:1). Changed to #E6F2F0 (4.78:1); the mockups were updated too. |
| L18 | Phase 5a | The app now reports watching, marks resources and notes-only lessons done, and shows progress (My learning, course outline, teacher's student list). |
