import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/api_result.dart';
import '../../../core/state/loadable.dart';
import '../../../core/state/loadable_cubit.dart';
import '../../learning/models/learning_models.dart';
import '../models/scheduling_models.dart';

/// Runs an action and reloads the list on success; returns the failure for the screen to show.
mixin _ReloadAfter<T> on LoadableCubit<T> {
  Future<ApiFailure?> run(Future<ApiResult<Object?>> Function() action) async {
    final result = await action();
    if (isClosed) return null;
    switch (result) {
      case ApiSuccess():
        await load();
        return null;
      case ApiError(:final failure):
        return failure;
    }
  }
}

// ---- Student

class StudentSessionsCubit extends LoadableCubit<List<LessonSession>> with _ReloadAfter<List<LessonSession>> {
  StudentSessionsCubit(this._repository) : super(_repository.sessions);

  final StudentSchedulingRepository _repository;

  Future<ApiFailure?> cancel(String sessionId, {String? reason}) =>
      run(() => _repository.cancel(sessionId, reason: reason));
}

class MyBookingRequestsCubit extends LoadableCubit<List<BookingRequest>> with _ReloadAfter<List<BookingRequest>> {
  MyBookingRequestsCubit(this._repository) : super(_repository.myRequests);

  final StudentSchedulingRepository _repository;

  Future<ApiFailure?> withdraw(String requestId) => run(() => _repository.withdraw(requestId));
}

/// What the booking form needs before it can be filled in.
class BookingContext extends Equatable {
  const BookingContext({required this.course, required this.availability});

  final StudentCourse course;
  final PublicAvailability availability;

  @override
  List<Object?> get props => [course, availability];
}

class BookLessonsState extends Equatable {
  const BookLessonsState({
    required this.startDate,
    this.context = const Loadable.idle(),
    this.durationMinutes = 60,
    this.startByDay = const {},
    this.weeks = BookingRules.defaultWeeks,
    this.mode = LessonMode.online,
    this.submitting = false,
  });

  final Loadable<BookingContext> context;
  final int durationMinutes;

  /// Chosen days (0 = Sunday) and, once picked, the start time for each (null until chosen).
  final Map<int, int?> startByDay;
  final DateTime startDate;
  final int weeks;
  final LessonMode mode;
  final bool submitting;

  DateTime get endDate => BookingRules.endDate(startDate, weeks);

  List<SlotChoice> get slots => [
    for (final MapEntry(key: day, value: start) in startByDay.entries)
      if (start != null) SlotChoice(day: day, start: start, durationMinutes: durationMinutes),
  ]..sort((a, b) => a.day.compareTo(b.day));

  int get lessonCount => BookingRules.lessonCount(startDate, endDate, slots.map((slot) => slot.day));

  /// Every chosen day has a time, and at least one lesson falls in the period.
  bool get canSubmit =>
      !submitting && startByDay.isNotEmpty && startByDay.values.every((start) => start != null) && lessonCount > 0;

  BookLessonsState copyWith({
    Loadable<BookingContext>? context,
    int? durationMinutes,
    Map<int, int?>? startByDay,
    DateTime? startDate,
    int? weeks,
    LessonMode? mode,
    bool? submitting,
  }) => BookLessonsState(
    context: context ?? this.context,
    durationMinutes: durationMinutes ?? this.durationMinutes,
    startByDay: startByDay ?? this.startByDay,
    startDate: startDate ?? this.startDate,
    weeks: weeks ?? this.weeks,
    mode: mode ?? this.mode,
    submitting: submitting ?? this.submitting,
  );

  @override
  List<Object?> get props => [context, durationMinutes, startByDay, startDate, weeks, mode, submitting];
}

/// The booking form (design: length → preferred days → open times per day). Nothing is reserved until approval.
class BookLessonsCubit extends Cubit<BookLessonsState> {
  BookLessonsCubit({
    required LearningRepository learning,
    required StudentSchedulingRepository scheduling,
    required String courseId,
    DateTime? today,
  }) : _learning = learning,
       _scheduling = scheduling,
       _courseId = courseId,
       super(BookLessonsState(startDate: _dateOnly(today ?? DateTime.now()).add(const Duration(days: 1))));

  final LearningRepository _learning;
  final StudentSchedulingRepository _scheduling;
  final String _courseId;

  static DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

  Future<void> load() async {
    emit(state.copyWith(context: Loadable.loading(state.context.value)));
    final course = await _learning.getCourse(_courseId);
    if (isClosed) return;
    switch (course) {
      case ApiError(:final failure):
        emit(state.copyWith(context: Loadable.failed(failure)));
      case ApiSuccess(value: final course):
        final availability = await _scheduling.availability(course.teacherId);
        if (isClosed) return;
        emit(state.copyWith(context: Loadable.from(_combine(course, availability))));
    }
  }

  ApiResult<BookingContext> _combine(StudentCourse course, ApiResult<PublicAvailability> availability) =>
      switch (availability) {
        ApiSuccess(:final value) => ApiSuccess(BookingContext(course: course, availability: value)),
        ApiError(:final failure) => ApiError(failure),
      };

  /// Changing the length keeps a day's time only if it still fits and is free.
  void setDuration(int minutes) {
    final availability = state.context.value?.availability;
    emit(
      state.copyWith(
        durationMinutes: minutes,
        startByDay: {
          for (final MapEntry(key: day, value: start) in state.startByDay.entries)
            if (availability == null || BookingRules.openDays(availability.windows, minutes).contains(day))
              day: start != null && _isOpen(availability, day, start, minutes) ? start : null,
        },
      ),
    );
  }

  void toggleDay(int day) {
    final days = Map<int, int?>.of(state.startByDay);
    if (days.containsKey(day)) {
      days.remove(day);
    } else {
      days[day] = null;
    }
    emit(state.copyWith(startByDay: days));
  }

  void pickStart(int day, int start) => emit(state.copyWith(startByDay: {...state.startByDay, day: start}));

  void setStartDate(DateTime date) => emit(state.copyWith(startDate: _dateOnly(date)));

  void setWeeks(int weeks) => emit(state.copyWith(weeks: weeks.clamp(1, BookingRules.maxWeeks)));

  void setMode(LessonMode mode) => emit(state.copyWith(mode: mode));

  /// Sends the request; returns it on success, or the failure.
  Future<ApiResult<BookingRequest>?> submit({String? note}) async {
    if (!state.canSubmit) return null;
    emit(state.copyWith(submitting: true));
    final result = await _scheduling.requestLessons(
      NewBooking(
        courseId: _courseId,
        startDate: state.startDate,
        endDate: state.endDate,
        mode: state.mode,
        slots: state.slots,
        note: note == null || note.trim().isEmpty ? null : note.trim(),
      ),
    );
    if (!isClosed) emit(state.copyWith(submitting: false));
    return result;
  }

  bool _isOpen(PublicAvailability? availability, int day, int start, int minutes) =>
      availability == null ||
      (BookingRules.startOptions(availability.windows, day, minutes).contains(start) &&
          !BookingRules.isBooked(availability.booked, day, start, minutes));
}

// ---- Teacher

class TeacherSessionsCubit extends LoadableCubit<List<LessonSession>> with _ReloadAfter<List<LessonSession>> {
  TeacherSessionsCubit(this._repository) : super(_repository.sessions);

  final TeacherSchedulingRepository _repository;

  Future<ApiFailure?> cancel(String sessionId, {String? reason}) =>
      run(() => _repository.cancel(sessionId, reason: reason));

  Future<ApiFailure?> reschedule(String sessionId, DateTime start, {String? reason}) =>
      run(() => _repository.reschedule(sessionId, start, reason: reason));
}

class BookingInboxCubit extends LoadableCubit<List<BookingRequest>> with _ReloadAfter<List<BookingRequest>> {
  BookingInboxCubit(this._repository) : super(_repository.requests);

  final TeacherSchedulingRepository _repository;

  Future<ApiFailure?> approve(String requestId, List<String> slotIds, {String? meetingUrl, String? location}) =>
      run(() => _repository.approve(requestId, slotIds, meetingUrl: meetingUrl, location: location));

  Future<ApiFailure?> reject(String requestId, {String? note}) => run(() => _repository.reject(requestId, note: note));
}

class AvailabilityEditorState extends Equatable {
  const AvailabilityEditorState({
    this.saved = const Loadable.idle(),
    this.windows = const [],
    this.dirty = false,
    this.saving = false,
  });

  final Loadable<TeacherAvailability> saved;

  /// The weekly pattern being edited.
  final List<WeeklyWindow> windows;
  final bool dirty;
  final bool saving;

  AvailabilityEditorState copyWith({
    Loadable<TeacherAvailability>? saved,
    List<WeeklyWindow>? windows,
    bool? dirty,
    bool? saving,
  }) => AvailabilityEditorState(
    saved: saved ?? this.saved,
    windows: windows ?? this.windows,
    dirty: dirty ?? this.dirty,
    saving: saving ?? this.saving,
  );

  @override
  List<Object?> get props => [saved, windows, dirty, saving];
}

/// The teacher's weekly pattern (saved as a whole) and time off (saved one by one).
class AvailabilityEditorCubit extends Cubit<AvailabilityEditorState> {
  AvailabilityEditorCubit(this._repository) : super(const AvailabilityEditorState());

  final TeacherSchedulingRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(saved: Loadable.loading(state.saved.value)));
    final result = await _repository.availability();
    if (isClosed) return;
    emit(_fromSaved(result));
  }

  AvailabilityEditorState _fromSaved(ApiResult<TeacherAvailability> result) => switch (result) {
    ApiSuccess(:final value) => AvailabilityEditorState(saved: Loadable.loaded(value), windows: _sorted(value.windows)),
    ApiError(:final failure) => state.copyWith(saved: Loadable.failed(failure), saving: false),
  };

  /// Adds a window; returns false (and changes nothing) when it would overlap another on that day.
  bool addWindow(WeeklyWindow window) {
    if (window.end <= window.start || state.windows.any(window.overlaps)) return false;
    emit(state.copyWith(windows: _sorted([...state.windows, window]), dirty: true));
    return true;
  }

  void removeWindow(WeeklyWindow window) =>
      emit(state.copyWith(windows: [...state.windows]..remove(window), dirty: true));

  Future<ApiFailure?> save() async {
    emit(state.copyWith(saving: true));
    final result = await _repository.saveAvailability(state.windows);
    if (isClosed) return null;
    emit(_fromSaved(result));
    return switch (result) {
      ApiSuccess() => null,
      ApiError(:final failure) => failure,
    };
  }

  Future<ApiFailure?> addTimeOff(DateTime start, DateTime end, {String? reason}) =>
      _refreshAfter(() => _repository.addTimeOff(start, end, reason: reason));

  Future<ApiFailure?> deleteTimeOff(String timeOffId) => _refreshAfter(() => _repository.deleteTimeOff(timeOffId));

  /// Time off is saved at once; unsaved weekly edits are kept.
  Future<ApiFailure?> _refreshAfter(Future<ApiResult<Object?>> Function() action) async {
    final result = await action();
    if (isClosed) return null;
    if (result case ApiError(:final failure)) return failure;
    final refreshed = await _repository.availability();
    if (isClosed) return null;
    if (refreshed case ApiSuccess(:final value)) emit(state.copyWith(saved: Loadable.loaded(value)));
    return null;
  }

  static List<WeeklyWindow> _sorted(List<WeeklyWindow> windows) =>
      [...windows]..sort((a, b) => a.day != b.day ? a.day.compareTo(b.day) : a.start.compareTo(b.start));
}
