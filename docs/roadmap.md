# Roadmap

| Phase | Scope | Status |
|---|---|---|
| 0 | Discovery: architecture, database design, design direction, decisions | Done |
| 1 | Foundation: monorepo, Clean Architecture backend, catalog schema + seed, envelope/errors/logging, Flutter core + design system + EN/AR localization, tests, docs | **Done** (see `progress.md`) |
| 2 | Authentication & profiles: Identity, JWT + refresh rotation, teacher/student registration, profiles with country/curriculum/grade, secure token storage, dev seed command | **Done** (see `progress.md`) |
| 3 | Courses & enrollment: teacher discovery, per-course enrollment requests and approval, units/lessons/resources CRUD, ownership tests, file uploads | **Done** (see `progress.md`) |
| 4 | Video: provider abstraction, YouTube "link an unlisted video" flow, in-app player, playback authorization | **Done** (see `progress.md`) |
| 5a | Learning progress: resource/lesson/course progress, video coverage bitmap, engagement metrics | **Done** (see `progress.md`) |
| 5b | Assessments: question bank, quizzes and mock exams, assignments and grading, topic analytics | **Done** (quizzes and exams, assignments, performance by topic; see `progress.md`) |
| 6 | Scheduling: availability, booking requests with auto-enrollment, recurring bookings, sessions, DB-enforced conflict prevention, time zones | **Done** (see `progress.md`) |
| 7a | Close the gaps (D34): email verification, password reset and profile screens (D21); file scanning and storage abstraction; teacher verification command; forwarded headers; catalog review; lesson PDFs, Markdown notes and course editing in the app; assessment settings in the app; schedule badge and time-off handling; guardian consent, account deletion and data export | **Done**: **7a.1** (accounts, file scanning and cleanup, teacher command, forwarded headers), **7a.2 done** (lesson PDFs, Markdown notes, course editing, assessment settings, lesson quizzes count), **7a.3 done** (schedule badge, time off cancels lessons, request again, student's own time, daily video re-check), **7a.4 done** (data export, account deletion, guardian consent, Tawjihi fields); see `progress.md` |
| 7b | Release preparation (D39): security review, accessibility audit, performance checks, clean-machine setup test | **Done**: **7b.1 done** (security review), **7b.2 done** (accessibility: tap targets, contrast, large text, reduced motion; no screen readers, D40), **7b.3 done** (performance: query counts, load test, app size, cold start, scrolling; D41), **7b.4 done** (fresh-clone setup test; setup script and docs fixed); see `progress.md` |
| 8 | Launch as one math teacher in Oman (D43): **8a** single-teacher mode (Oman, bilingual curriculum grades 10–12, Mathematics; student-only sign-up; no teacher search), **8b** web app for students and a teacher dashboard | **Done**: **8a** (single-teacher mode, Omani bilingual curriculum, `teachers create`), **8b** (web app served by the API, teacher dashboard layout, web video and files, 7-day browser sessions; D44) |

Post-MVP candidates: iOS, dark mode, push notifications, messaging,
cloud video provider with signed playback, payments, AI features.
