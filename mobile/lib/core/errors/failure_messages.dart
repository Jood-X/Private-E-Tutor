import '../../l10n/generated/app_localizations.dart';
import '../api/api_failure.dart';

/// Turns an [ApiFailure] into a message the user can act on, in their language.
/// Known server error codes win; otherwise the failure kind decides. Raw server
/// messages are never shown to users.
extension FailureMessages on ApiFailure {
  String localizedMessage(AppLocalizations l10n) =>
      messageForCode(code, l10n) ??
      switch (kind) {
        ApiFailureKind.network => l10n.errorNetwork,
        ApiFailureKind.timeout => l10n.errorTimeout,
        ApiFailureKind.rateLimited => l10n.errorRateLimited,
        ApiFailureKind.notFound => l10n.errorNotFound,
        ApiFailureKind.server || ApiFailureKind.invalidResponse => l10n.errorServer,
        _ => l10n.errorUnexpected,
      };

  /// "Reference: `traceId`" when the server identified the request, otherwise `null`.
  String? localizedReference(AppLocalizations l10n) => traceId == null ? null : l10n.commonErrorReference(traceId!);

  /// Localized messages for errors attached to one input field, keyed by the field's API name.
  Map<String, String> localizedFieldErrors(AppLocalizations l10n) => {
    for (final error in errors)
      if (error.field case final field? when field.isNotEmpty)
        field: messageForCode(error.code, l10n) ?? l10n.errorUnexpected,
  };
}

/// Messages for stable server error codes (docs/api-conventions.md). Unknown codes return null.
String? messageForCode(String? code, AppLocalizations l10n) => switch (code) {
  'catalog.country_not_found' => l10n.errorCountryNotFound,
  'catalog.curriculum_not_found' => l10n.errorCurriculumNotFound,
  'auth.invalid_credentials' => l10n.errorInvalidCredentials,
  'auth.locked_out' => l10n.errorLockedOut,
  'auth.email_taken' => l10n.errorEmailTaken,
  'auth.weak_password' => l10n.errorWeakPassword,
  'auth.invalid_refresh_token' => l10n.errorSessionExpired,
  'auth.invalid_code' => l10n.errorInvalidCode,
  'auth.try_again_later' => l10n.errorTryAgainLater,
  'file.infected' => l10n.errorFileInfected,
  'profile.guardian_consent_required' => l10n.errorGuardianConsent,
  'file.scan_unavailable' => l10n.errorScanUnavailable,
  'profile.curriculum_locked' => l10n.errorCurriculumLocked,
  'profile.outside_single_teacher' => l10n.errorOutsideSingleTeacher,
  'auth.teacher_signup_closed' => l10n.errorTeacherSignupClosed,
  'profile.curriculum_not_available' ||
  'profile.grade_not_in_curriculum' ||
  'profile.stream_not_in_curriculum' ||
  'profile.subject_not_in_grade' => l10n.errorStudyPlanInvalid,
  'enrollment.already_requested' => l10n.errorAlreadyRequested,
  'enrollment.not_accepting_students' => l10n.errorNotAccepting,
  'enrollment.invalid_transition' => l10n.errorInvalidTransition,
  'course.no_published_lesson' => l10n.errorNoPublishedLesson,
  'course.has_students' => l10n.errorHasStudents,
  'course.only_draft_can_be_deleted' => l10n.errorOnlyDraftDelete,
  'course.invalid_link' => l10n.errorInvalidLink,
  'course.invalid_catalog_selection' => l10n.errorInvalidCatalogSelection,
  'common.concurrency_conflict' => l10n.errorConcurrency,
  'progress.required_resources_pending' => l10n.errorRequiredResourcesPending,
  'video.invalid_url' => l10n.errorVideoInvalidUrl,
  'video.not_found' => l10n.errorVideoNotFound,
  'video.not_embeddable' => l10n.errorVideoNotEmbeddable,
  'video.unavailable' => l10n.errorVideoUnavailable,
  'video.provider_unavailable' => l10n.errorVideoProviderUnavailable,
  'assessment.not_open' => l10n.errorQuizNotOpen,
  'assessment.no_attempts_left' => l10n.errorNoAttemptsLeft,
  'assessment.attempt_closed' => l10n.errorAttemptClosed,
  'assessment.time_up' => l10n.errorTimeUp,
  'assessment.invalid_answer' => l10n.errorInvalidAnswer,
  'assessment.not_draft' => l10n.errorQuizNotDraft,
  'assessment.no_questions' => l10n.errorQuizNoQuestions,
  'assessment.has_attempts' => l10n.errorQuizHasAttempts,
  'assessment.invalid_options' => l10n.errorInvalidOptions,
  'assessment.question_unavailable' => l10n.errorQuestionUnavailable,
  'assessment.topic_exists' => l10n.errorTopicExists,
  'booking.slot_unavailable' => l10n.errorBookingSlotUnavailable,
  'booking.outside_availability' => l10n.errorBookingOutsideAvailability,
  'booking.already_requested' => l10n.errorBookingAlreadyRequested,
  'booking.not_pending' => l10n.errorBookingNotPending,
  'booking.too_late_to_cancel' => l10n.errorBookingTooLate,
  'booking.session_closed' => l10n.errorBookingSessionClosed,
  'booking.not_accepting_students' => l10n.errorBookingNotAccepting,
  'booking.no_sessions' => l10n.errorBookingNoSessions,
  'booking.invalid_period' => l10n.errorBookingInvalidPeriod,
  'booking.invalid_slots' => l10n.errorBookingInvalidSlots,
  'booking.invalid_availability' => l10n.errorBookingInvalidAvailability,
  'booking.invalid_time' => l10n.errorBookingInvalidTime,
  'assignment.already_graded' => l10n.errorAlreadyGraded,
  'assignment.empty_submission' => l10n.errorEmptySubmission,
  'assignment.too_many_files' => l10n.errorTooManyFiles,
  'assignment.file_too_large' => l10n.errorFileTooLarge,
  'assignment.invalid_file' => l10n.errorInvalidFile,
  'assignment.file_not_found' => l10n.errorFileNotFound,
  'assignment.has_submissions' => l10n.errorHasSubmissions,
  'assignment.invalid_grade' => l10n.errorInvalidGrade,
  _ => null,
};
