import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/scheduling/models/scheduling_models.dart';

/// Sunday 16:00–20:00 and Tuesday 16:00–18:00; Sunday 17:00–18:00 is already taken.
const sampleAvailability = PublicAvailability(
  teacherId: 't-1',
  teacherName: 'Khaled',
  timeZoneId: 'Asia/Amman',
  isAcceptingStudents: true,
  windows: [WeeklyWindow(day: 0, start: 16 * 60, end: 20 * 60), WeeklyWindow(day: 2, start: 16 * 60, end: 18 * 60)],
  booked: [WeeklyWindow(day: 0, start: 17 * 60, end: 18 * 60)],
);

final sampleSession = LessonSession(
  id: 's-1',
  recurringBookingId: 'rb-1',
  teacherName: 'Khaled',
  studentName: 'Lina',
  courseTitle: 'Physics 12',
  start: DateTime.utc(2030, 1, 6, 14),
  end: DateTime.utc(2030, 1, 6, 15),
  originalStart: DateTime.utc(2030, 1, 6, 14),
  status: SessionStatus.scheduled,
  mode: LessonMode.online,
  canCancel: true,
  canReschedule: true,
  meetingUrl: 'https://meet.example.com/abc',
);

BookingRequest sampleRequest({
  BookingStatus status = BookingStatus.pending,
  bool conflict = false,
  String id = 'br-1',
  DateTime? decidedAt,
  DateTime? endDate,
}) => BookingRequest(
  courseId: 'c-1',
  decidedAt: decidedAt,
  id: id,
  teacherName: 'Khaled',
  studentName: 'Lina',
  courseTitle: 'Physics 12',
  status: status,
  startDate: DateTime(2030, 1, 5),
  endDate: endDate ?? DateTime(2030, 2, 1),
  timeZoneId: 'Asia/Amman',
  mode: LessonMode.online,
  requestedAt: DateTime.utc(2029, 12, 20),
  sessionCount: status == BookingStatus.approved ? 4 : 0,
  studentNote: 'Exam prep',
  slots: [
    BookingSlot(id: 'slot-sun', day: 0, start: 17 * 60, durationMinutes: 60, hasConflict: conflict),
    const BookingSlot(id: 'slot-tue', day: 2, start: 16 * 60, durationMinutes: 120),
  ],
);

class FakeStudentSchedulingRepository implements StudentSchedulingRepository {
  ApiResult<PublicAvailability> availabilityResult = const ApiSuccess(sampleAvailability);
  ApiResult<BookingRequest>? requestResult;
  ApiResult<List<BookingRequest>> requestsResult = const ApiSuccess([]);
  ApiResult<List<LessonSession>> sessionsResult = const ApiSuccess([]);
  final List<NewBooking> requested = [];
  final List<(String, String?)> cancelled = [];
  final List<String> withdrawn = [];

  @override
  Future<ApiResult<PublicAvailability>> availability(String teacherId) async => availabilityResult;

  @override
  Future<ApiResult<BookingRequest>> requestLessons(NewBooking booking) async {
    requested.add(booking);
    return requestResult ?? ApiSuccess(sampleRequest());
  }

  /// The first lesson the server would report for each weekly day (0 = Sunday); none by default.
  Map<int, DateTime> firstStarts = {};

  @override
  Future<ApiResult<List<SlotPreview>>> preview(NewBooking booking) async => ApiSuccess([
    for (final slot in booking.slots) SlotPreview(day: slot.day, start: slot.start, firstStart: firstStarts[slot.day]),
  ]);

  @override
  Future<ApiResult<List<BookingRequest>>> myRequests() async => requestsResult;

  @override
  Future<ApiResult<BookingRequest>> withdraw(String requestId) async {
    withdrawn.add(requestId);
    return ApiSuccess(sampleRequest(status: BookingStatus.withdrawn));
  }

  @override
  Future<ApiResult<List<LessonSession>>> sessions() async => sessionsResult;

  @override
  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason}) async {
    cancelled.add((sessionId, reason));
    return ApiSuccess(sampleSession);
  }
}

class FakeTeacherSchedulingRepository implements TeacherSchedulingRepository {
  ApiResult<TeacherAvailability> availabilityResult = const ApiSuccess(
    TeacherAvailability(
      timeZoneId: 'Asia/Amman',
      windows: [WeeklyWindow(day: 0, start: 16 * 60, end: 20 * 60)],
      timeOff: [],
    ),
  );
  ApiResult<List<BookingRequest>> requestsResult = ApiSuccess([sampleRequest(conflict: true)]);
  ApiResult<List<LessonSession>> sessionsResult = ApiSuccess([sampleSession]);
  ApiResult<BookingRequest>? approveResult;
  final List<List<WeeklyWindow>> savedWindows = [];
  final List<(String, List<String>, String?, String?)> approvals = [];
  final List<(String, String?)> rejections = [];
  final List<(String, DateTime)> reschedules = [];

  @override
  Future<ApiResult<TeacherAvailability>> availability() async => availabilityResult;

  @override
  Future<ApiResult<TeacherAvailability>> saveAvailability(List<WeeklyWindow> windows) async {
    savedWindows.add(windows);
    return ApiSuccess(TeacherAvailability(timeZoneId: 'Asia/Amman', windows: windows, timeOff: const []));
  }

  @override
  Future<ApiResult<TimeOff>> addTimeOff(
    DateTime start,
    DateTime end, {
    String? reason,
    bool cancelCoveredLessons = false,
  }) async {
    timeOffCancelFlags.add(cancelCoveredLessons);
    return ApiSuccess(
      TimeOff(
        id: 'off-1',
        start: start,
        end: end,
        reason: reason,
        cancelledLessons: cancelCoveredLessons ? lessonsInsideTimeOff : 0,
      ),
    );
  }

  final List<bool> timeOffCancelFlags = [];

  /// Lessons the server reports as cancelled when asked to.
  int lessonsInsideTimeOff = 0;

  @override
  Future<ApiResult<bool>> deleteTimeOff(String timeOffId) async => const ApiSuccess(true);

  @override
  Future<ApiResult<List<BookingRequest>>> requests() async => requestsResult;

  @override
  Future<ApiResult<BookingRequest>> approve(
    String requestId,
    List<String> slotIds, {
    String? meetingUrl,
    String? location,
    String? note,
  }) async {
    approvals.add((requestId, slotIds, meetingUrl, location));
    return approveResult ?? ApiSuccess(sampleRequest(status: BookingStatus.approved));
  }

  @override
  Future<ApiResult<BookingRequest>> reject(String requestId, {String? note}) async {
    rejections.add((requestId, note));
    return ApiSuccess(sampleRequest(status: BookingStatus.rejected));
  }

  @override
  Future<ApiResult<List<LessonSession>>> sessions() async => sessionsResult;

  @override
  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason}) async => ApiSuccess(sampleSession);

  @override
  Future<ApiResult<LessonSession>> reschedule(String sessionId, DateTime start, {String? reason}) async {
    reschedules.add((sessionId, start));
    return ApiSuccess(sampleSession);
  }
}
