# Known Limitations

Updated at the end of every phase. Items move to "Resolved" with the phase that fixed them.

## Open

| # | Area | Limitation | Plan |
|---|---|---|---|
| L1 | Catalog content | Tawjihi Grade 12 now has the four 2026/2027 fields (D38, Petra news agency, January 2026), with Scientific/Literary kept as "previous system". Still to check against official sources: which subjects belong to each Tawjihi field, and the other curricula, grade names and 2026/2027 calendar dates. | Owner check; corrections ship as a migration |
| L4 | Dark mode | Dark tokens are designed but not implemented. The app is light-only. | After MVP (tokens are ready). |
| L6 | Platforms | Verified on the Android 15 emulator and Flutter web. Not yet on a physical Android device; iOS needs macOS to build. | Physical Android test in 7b if a phone is available (owner, optional). iOS needs a Mac: after MVP. |
| L12 | Files | Local-disk storage is development-only (single server); the cloud storage adapter will be written for the hosting the owner picks (D35). Uploads are now malware-scanned before storage and unused files are removed daily (Phase 7a.1). | Deployment: storage adapter for the chosen hosting |
| L15 | Video | Without a YouTube API key, linked videos have no duration until the player reports it, and private videos can't be told apart from videos with embedding turned off. Linked videos are re-checked once a day (Phase 7a.3), so one deleted or made private on YouTube shows as unavailable within a day. | Configure `YouTube:ApiKey` (optional) |
| L16 | Video | Unlisted YouTube IDs can be copied and shared outside the app; YouTube offers no signed URLs or DRM for ordinary channels (decision D3). | Accepted for MVP (D3). Signed-playback provider after MVP. |
| L17 | Video | Android "ATD" emulator images (e.g. the `Pixel_6_Pro_API_35` AVD) can't render WebView video: the player area stays blank. Use a Google APIs / Play Store image (e.g. `flutter_emulator`) or a real device to test playback. | Test environment only; no action. |
| L20 | Video | Watch tracking reads the `<video>` element of YouTube's embed page on the phone (D28) and the IFrame API's messages on the web (D44). If YouTube changes that page, tracking stops (playback still works) until the script is updated. | Kept: covered by a playback smoke test in 7b; update the script if YouTube changes. |
| L19 | Progress | Video progress is reported by the client, so a modified app could fake it. It is fine for learning analytics, not for certification-grade proof (design section 9). | Accepted by design. |
| L21 | Assessments | Topics, difficulty, dates, attempt scoring, per-question points, question order and the lesson link are all in the app now, and a lesson's quiz counts toward finishing it (Phase 7a.2, D36). Still open: performance by topic is computed on each request (measured in Phase 7b.3: the class page takes about 32 ms for 240 students, about 300 ms at the 95th percentile with 16 requests at once; an aggregate table would be needed for very large courses); assignments are not part of performance by topic (they have no topics); questions are text only (no images or formulas). | Images and formulas after MVP; aggregates only if classes grow large |
| L22 | Scheduling | The Schedule tab badge, cancelling lessons with time off, "Request again" and the student's own time in the booking form are done (Phase 7a.3, D37). Still open: no push notifications (the badge updates when the app is opened, not while it is closed); a series can't be extended or moved as a whole, only requested again or changed lesson by lesson; "Your time" is taken from the first lesson, so a clock change later in the series can shift it by an hour; time zones use the server's `TimeZoneInfo` data; no attendance, lesson notes or payment (payments need approval). | Push notifications after MVP |
| L23 | Accessibility | Screen readers (TalkBack / VoiceOver) are not supported, by the owner's decision (D40): controls have no custom spoken labels and nothing is announced. Tap targets, contrast, large text and reduced motion are supported and tested. | Owner's decision; revisit before publishing (Play pre-launch report, local accessibility rules). |
| L24 | Web | The web app was checked in a Chromium-based browser only (sign-up, sign-in kept across reloads, video playback and watch tracking, teacher dashboard). Firefox and Safari aren't verified. The browser keeps the session in encrypted local storage, weaker than the phone's keystore, hence 7-day sessions. | Check Firefox and Safari before launch (owner or 7b-style pass). |
| L11 | Mobile logs | On Android, flutter_secure_storage 10 logs `EncryptedSharedPreferences initialization failed … Falling back to custom ciphers` at startup (legacy-format check). Harmless: tokens are stored and read correctly. | Harmless; watch library updates. |

### Needs the owner (nothing else blocks)
* Production accounts at deployment: email provider (SMTP, D35), hosting and file storage (L12), a ClamAV scanner (container), optional YouTube API key (L15).
* Release: an Android upload key in `mobile/android/key.properties` and the API's https address (setup.md, "Release
  build"); hosting on the .NET 10.0.16 runtime or later (Phase 7b.1).
* Legal review of minors' data per country before launch (security.md). The technical side (guardian consent, account
  deletion, data export) is done (Phase 7a.4, D38).
* A way for students to reach the team (for example a support email shown in the app): the app tells a student who
  changes school system that "our team" can change their curriculum (D42), but there is no contact channel yet.
* Optional: a physical Android phone for testing (L6); a Mac for iOS (after MVP).

## Resolved

| # | Resolved in | Note |
|---|---|---|
| L2 | Phase 1 | Fonts bundled: Figtree (static weights 400–700, upstream erikdkennedy/figtree) and IBM Plex Sans Arabic (google/fonts), with their OFL licences, in `mobile/assets/fonts/` (~1.2 MB). Verified on Flutter web: Arabic renders on the first frame without a network font download. |
| — | Phase 1 | Design token `onPrimaryMuted` (#CCE7E3 on teal) failed WCAG AA (4.20:1). Changed to #E6F2F0 (4.78:1); the mockups were updated too. |
| L3 | Phase 2 | Sign-up works; the "coming soon" message is gone. |
| L5 | Phase 6 | Western digits everywhere (D15), now also in dates. No Eastern-digit setting for MVP. |
| L7 | Phase 7a.1 | Forwarded headers from listed proxies (`ForwardedHeaders:*`), tested; off by default. |
| L8 | Phase 7a.1 | Email verification and password reset with emailed codes (D35). Production needs the owner's SMTP provider. |
| L9 | Phase 7a.1 | Profile, study details and teaching profile can be edited in the app; the Settings language is saved to the profile. |
| L10 | Phase 7a.1 | `teachers list|verify|reject` command on the server, logged. An admin screen comes with the teacher web dashboard (after MVP). |
| L13 | Phase 7a.2 | Lesson notes render as Markdown in the app (D36); HTML is never run. |
| L14 | Phase 7a.2 | Lesson PDFs are uploaded and opened in the app; course details and unit descriptions are editable; units, lessons and resources can be reordered (D36). |
| L18 | Phase 5a | The app now reports watching, marks resources and notes-only lessons done, and shows progress (My learning, course outline, teacher's student list). |
