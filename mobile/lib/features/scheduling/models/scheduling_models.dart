import 'package:equatable/equatable.dart';

import '../../../core/api/api_result.dart';

/// Days are numbered like .NET's `DayOfWeek`: 0 = Sunday … 6 = Saturday (Dart's `DateTime.weekday` is 1 = Monday … 7 = Sunday).
int dayOfDate(DateTime date) => date.weekday % 7;

/// The API sends and accepts days by name.
const _dayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

int parseDay(Object? value) => value is int ? value : _dayNames.indexOf(value! as String);

String dayApiName(int day) => _dayNames[day];

/// Minutes since midnight from the server's `HH:mm:ss`.
int parseMinutes(String value) {
  final parts = value.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// `HH:mm:00` for the server.
String formatMinutes(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}:00';

/// `yyyy-MM-dd` for the server.
String formatDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime _parseDate(Object? value) => DateTime.parse(value! as String);

/// Server times are UTC; values read back from the database carry no `Z`, so it is added.
DateTime _parseUtc(Object? value) {
  final text = value! as String;
  return DateTime.parse(text.endsWith('Z') || text.contains('+') ? text : '${text}Z').toUtc();
}

/// A weekly span in the teacher's wall-clock time.
class WeeklyWindow extends Equatable {
  const WeeklyWindow({required this.day, required this.start, required this.end});

  factory WeeklyWindow.fromJson(Map<String, dynamic> json) => WeeklyWindow(
    day: parseDay(json['day']),
    start: parseMinutes(json['start'] as String),
    end: parseMinutes(json['end'] as String),
  );

  final int day;

  /// Minutes since midnight.
  final int start;
  final int end;

  bool overlaps(WeeklyWindow other) => day == other.day && start < other.end && other.start < end;

  Map<String, Object?> toJson() => {'day': dayApiName(day), 'start': formatMinutes(start), 'end': formatMinutes(end)};

  @override
  List<Object?> get props => [day, start, end];
}

class TimeOff extends Equatable {
  const TimeOff({required this.id, required this.start, required this.end, this.reason, this.cancelledLessons = 0});

  factory TimeOff.fromJson(Map<String, dynamic> json) => TimeOff(
    id: json['id'] as String,
    start: _parseUtc(json['startUtc']),
    end: _parseUtc(json['endUtc']),
    reason: json['reason'] as String?,
    cancelledLessons: json['cancelledLessons'] as int? ?? 0,
  );

  final String id;
  final DateTime start;
  final DateTime end;
  final String? reason;

  /// Lessons cancelled because they fell inside this time off (only when the teacher asked for it).
  final int cancelledLessons;

  @override
  List<Object?> get props => [id, start, end, reason];
}

/// The first lesson of one requested weekly slot, in UTC (null when none falls inside the dates).
class SlotPreview extends Equatable {
  const SlotPreview({required this.day, required this.start, this.firstStart});

  factory SlotPreview.fromJson(Map<String, dynamic> json) => SlotPreview(
    day: parseDay(json['day']),
    start: parseMinutes(json['start'] as String),
    firstStart: json['firstStartUtc'] == null ? null : _parseUtc(json['firstStartUtc']),
  );

  final int day;
  final int start;
  final DateTime? firstStart;

  @override
  List<Object?> get props => [day, start, firstStart];
}

/// The teacher's own weekly pattern and upcoming time off.
class TeacherAvailability extends Equatable {
  const TeacherAvailability({required this.timeZoneId, required this.windows, required this.timeOff});

  factory TeacherAvailability.fromJson(Map<String, dynamic> json) => TeacherAvailability(
    timeZoneId: json['timeZoneId'] as String,
    windows: [for (final item in json['windows'] as List<dynamic>) WeeklyWindow.fromJson(item as Map<String, dynamic>)],
    timeOff: [for (final item in json['timeOff'] as List<dynamic>) TimeOff.fromJson(item as Map<String, dynamic>)],
  );

  final String timeZoneId;
  final List<WeeklyWindow> windows;
  final List<TimeOff> timeOff;

  @override
  List<Object?> get props => [timeZoneId, windows, timeOff];
}

/// A teacher's availability as a student sees it: open windows and weekly times already taken.
class PublicAvailability extends Equatable {
  const PublicAvailability({
    required this.teacherId,
    required this.teacherName,
    required this.timeZoneId,
    required this.isAcceptingStudents,
    required this.windows,
    required this.booked,
  });

  factory PublicAvailability.fromJson(Map<String, dynamic> json) => PublicAvailability(
    teacherId: json['teacherId'] as String,
    teacherName: json['teacherName'] as String,
    timeZoneId: json['timeZoneId'] as String,
    isAcceptingStudents: json['isAcceptingStudents'] as bool,
    windows: [for (final item in json['windows'] as List<dynamic>) WeeklyWindow.fromJson(item as Map<String, dynamic>)],
    booked: [for (final item in json['booked'] as List<dynamic>) WeeklyWindow.fromJson(item as Map<String, dynamic>)],
  );

  final String teacherId;
  final String teacherName;
  final String timeZoneId;
  final bool isAcceptingStudents;
  final List<WeeklyWindow> windows;
  final List<WeeklyWindow> booked;

  @override
  List<Object?> get props => [teacherId, teacherName, timeZoneId, isAcceptingStudents, windows, booked];
}

enum BookingStatus {
  pending,
  approved,
  rejected,
  withdrawn;

  static BookingStatus fromName(String name) => values.firstWhere((item) => item.apiName == name);

  /// The API's enum name (PascalCase).
  String get apiName => '${name[0].toUpperCase()}${name.substring(1)}';
}

enum LessonMode {
  online,
  inPerson;

  static LessonMode fromName(String name) => values.firstWhere((item) => item.apiName == name);

  /// The API's enum name (PascalCase).
  String get apiName => '${name[0].toUpperCase()}${name.substring(1)}';
}

enum SessionStatus {
  scheduled,
  rescheduled,
  cancelled;

  static SessionStatus fromName(String name) => values.firstWhere((item) => item.apiName == name);

  /// The API's enum name (PascalCase).
  String get apiName => '${name[0].toUpperCase()}${name.substring(1)}';
}

/// One weekly lesson in a request.
class BookingSlot extends Equatable {
  const BookingSlot({
    required this.id,
    required this.day,
    required this.start,
    required this.durationMinutes,
    this.approved = false,
    this.hasConflict = false,
  });

  factory BookingSlot.fromJson(Map<String, dynamic> json) => BookingSlot(
    id: json['id'] as String,
    day: parseDay(json['day']),
    start: parseMinutes(json['start'] as String),
    durationMinutes: json['durationMinutes'] as int,
    approved: json['approved'] as bool,
    hasConflict: json['hasConflict'] as bool,
  );

  final String id;
  final int day;
  final int start;
  final int durationMinutes;
  final bool approved;

  /// Pending requests (teacher view): clashes with a confirmed lesson or another pending request.
  final bool hasConflict;

  @override
  List<Object?> get props => [id, day, start, durationMinutes, approved, hasConflict];
}

class BookingRequest extends Equatable {
  const BookingRequest({
    required this.id,
    required this.teacherName,
    required this.studentName,
    required this.courseTitle,
    required this.status,
    required this.startDate,
    required this.endDate,
    required this.timeZoneId,
    required this.mode,
    required this.requestedAt,
    required this.sessionCount,
    required this.slots,
    this.studentNote,
    this.decisionNote,
    this.courseId = '',
    this.decidedAt,
  });

  factory BookingRequest.fromJson(Map<String, dynamic> json) => BookingRequest(
    id: json['id'] as String,
    courseId: json['courseId'] as String? ?? '',
    decidedAt: json['decidedAtUtc'] == null ? null : _parseUtc(json['decidedAtUtc']),
    teacherName: json['teacherName'] as String,
    studentName: json['studentName'] as String,
    courseTitle: json['courseTitle'] as String,
    status: BookingStatus.fromName(json['status'] as String),
    startDate: _parseDate(json['startDate']),
    endDate: _parseDate(json['endDate']),
    timeZoneId: json['timeZoneId'] as String,
    mode: LessonMode.fromName(json['mode'] as String),
    requestedAt: _parseUtc(json['requestedAtUtc']),
    sessionCount: json['sessionCount'] as int,
    slots: [for (final item in json['slots'] as List<dynamic>) BookingSlot.fromJson(item as Map<String, dynamic>)],
    studentNote: json['studentNote'] as String?,
    decisionNote: json['decisionNote'] as String?,
  );

  final String id;
  final String teacherName;
  final String studentName;
  final String courseTitle;
  final BookingStatus status;
  final DateTime startDate;
  final DateTime endDate;
  final String timeZoneId;
  final LessonMode mode;
  final DateTime requestedAt;
  final int sessionCount;
  final List<BookingSlot> slots;
  final String? studentNote;
  final String? decisionNote;
  final String courseId;

  /// When the teacher approved or rejected it (null while pending or after a withdrawal before a decision).
  final DateTime? decidedAt;

  bool get hasConflict => slots.any((slot) => slot.hasConflict);

  @override
  List<Object?> get props => [
    id,
    teacherName,
    studentName,
    courseTitle,
    status,
    startDate,
    endDate,
    timeZoneId,
    mode,
    requestedAt,
    sessionCount,
    slots,
    studentNote,
    decisionNote,
    courseId,
    decidedAt,
  ];
}

class LessonSession extends Equatable {
  const LessonSession({
    required this.id,
    required this.recurringBookingId,
    required this.teacherName,
    required this.studentName,
    required this.courseTitle,
    required this.start,
    required this.end,
    required this.originalStart,
    required this.status,
    required this.mode,
    required this.canCancel,
    required this.canReschedule,
    this.meetingUrl,
    this.location,
    this.changeReason,
  });

  factory LessonSession.fromJson(Map<String, dynamic> json) => LessonSession(
    id: json['id'] as String,
    recurringBookingId: json['recurringBookingId'] as String,
    teacherName: json['teacherName'] as String,
    studentName: json['studentName'] as String,
    courseTitle: json['courseTitle'] as String,
    start: _parseUtc(json['startUtc']),
    end: _parseUtc(json['endUtc']),
    originalStart: _parseUtc(json['originalStartUtc']),
    status: SessionStatus.fromName(json['status'] as String),
    mode: LessonMode.fromName(json['mode'] as String),
    canCancel: json['canCancel'] as bool,
    canReschedule: json['canReschedule'] as bool,
    meetingUrl: json['meetingUrl'] as String?,
    location: json['location'] as String?,
    changeReason: json['changeReason'] as String?,
  );

  final String id;
  final String recurringBookingId;
  final String teacherName;
  final String studentName;
  final String courseTitle;

  /// UTC; shown in the device's time zone.
  final DateTime start;
  final DateTime end;
  final DateTime originalStart;
  final SessionStatus status;
  final LessonMode mode;
  final bool canCancel;
  final bool canReschedule;
  final String? meetingUrl;
  final String? location;
  final String? changeReason;

  Duration get length => end.difference(start);

  @override
  List<Object?> get props => [
    id,
    start,
    end,
    originalStart,
    status,
    mode,
    canCancel,
    canReschedule,
    meetingUrl,
    location,
  ];
}

/// One weekly lesson a student asks for.
class SlotChoice extends Equatable {
  const SlotChoice({required this.day, required this.start, required this.durationMinutes});

  final int day;
  final int start;
  final int durationMinutes;

  Map<String, Object?> toJson() => {
    'day': dayApiName(day),
    'start': formatMinutes(start),
    'durationMinutes': durationMinutes,
  };

  @override
  List<Object?> get props => [day, start, durationMinutes];
}

class NewBooking extends Equatable {
  const NewBooking({
    required this.courseId,
    required this.startDate,
    required this.endDate,
    required this.mode,
    required this.slots,
    this.note,
  });

  final String courseId;
  final DateTime startDate;
  final DateTime endDate;
  final LessonMode mode;
  final List<SlotChoice> slots;
  final String? note;

  Map<String, Object?> toJson() => {
    'courseId': courseId,
    'startDate': formatDate(startDate),
    'endDate': formatDate(endDate),
    'mode': mode.apiName,
    'note': note,
    'slots': [for (final slot in slots) slot.toJson()],
  };

  @override
  List<Object?> get props => [courseId, startDate, endDate, mode, slots, note];
}

/// Pure booking rules mirrored from the server so the form only offers what will be accepted.
abstract final class BookingRules {
  static const durations = [60, 120];
  static const maxWeeks = 26;
  static const defaultWeeks = 8;

  /// Start times are offered every 30 minutes; the server accepts any quarter hour.
  static const startStep = 30;

  /// Starts on [day] where a lesson of [durationMinutes] fits entirely inside one window.
  static List<int> startOptions(List<WeeklyWindow> windows, int day, int durationMinutes) => [
    for (final window in windows.where((window) => window.day == day))
      for (var start = _roundUp(window.start); start + durationMinutes <= window.end; start += startStep) start,
  ]..sort();

  /// True when a lesson at that time would overlap a confirmed weekly lesson.
  static bool isBooked(List<WeeklyWindow> booked, int day, int start, int durationMinutes) =>
      booked.any((item) => item.overlaps(WeeklyWindow(day: day, start: start, end: start + durationMinutes)));

  /// Days that have at least one start time for this length.
  static Set<int> openDays(List<WeeklyWindow> windows, int durationMinutes) => {
    for (var day = 0; day < 7; day++)
      if (startOptions(windows, day, durationMinutes).isNotEmpty) day,
  };

  /// How many lessons the request would produce: each chosen weekday between the two dates, inclusive.
  static int lessonCount(DateTime startDate, DateTime endDate, Iterable<int> days) {
    var count = 0;
    final chosen = days.toSet();
    for (var date = startDate; !date.isAfter(endDate); date = DateTime(date.year, date.month, date.day + 1)) {
      if (chosen.contains(dayOfDate(date))) count++;
    }
    return count;
  }

  /// The last day of a period of [weeks] weeks.
  static DateTime endDate(DateTime startDate, int weeks) =>
      DateTime(startDate.year, startDate.month, startDate.day + weeks * 7 - 1);

  static int _roundUp(int minutes) => (minutes + startStep - 1) ~/ startStep * startStep;
}

/// Student side of private lessons.
abstract interface class StudentSchedulingRepository {
  Future<ApiResult<PublicAvailability>> availability(String teacherId);

  Future<ApiResult<BookingRequest>> requestLessons(NewBooking booking);

  /// When each weekly lesson of [booking] first happens (UTC); nothing is saved.
  Future<ApiResult<List<SlotPreview>>> preview(NewBooking booking);

  Future<ApiResult<List<BookingRequest>>> myRequests();

  Future<ApiResult<BookingRequest>> withdraw(String requestId);

  Future<ApiResult<List<LessonSession>>> sessions();

  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason});
}

/// Teacher side of private lessons.
abstract interface class TeacherSchedulingRepository {
  Future<ApiResult<TeacherAvailability>> availability();

  Future<ApiResult<TeacherAvailability>> saveAvailability(List<WeeklyWindow> windows);

  /// With [cancelCoveredLessons] the lessons that start inside it are cancelled at the same time.
  Future<ApiResult<TimeOff>> addTimeOff(
    DateTime start,
    DateTime end, {
    String? reason,
    bool cancelCoveredLessons = false,
  });

  Future<ApiResult<bool>> deleteTimeOff(String timeOffId);

  Future<ApiResult<List<BookingRequest>>> requests();

  Future<ApiResult<BookingRequest>> approve(
    String requestId,
    List<String> slotIds, {
    String? meetingUrl,
    String? location,
    String? note,
  });

  Future<ApiResult<BookingRequest>> reject(String requestId, {String? note});

  Future<ApiResult<List<LessonSession>>> sessions();

  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason});

  Future<ApiResult<LessonSession>> reschedule(String sessionId, DateTime start, {String? reason});
}
