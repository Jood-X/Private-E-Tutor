import '../../../core/api/api_client.dart';
import '../../../core/api/api_result.dart';
import '../models/scheduling_models.dart';

List<T> _list<T>(Object? data, T Function(Map<String, dynamic>) decode) => [
  for (final item in data! as List<dynamic>) decode(item as Map<String, dynamic>),
];

/// [StudentSchedulingRepository] backed by `/api/v1/learning/bookings`, `/learning/sessions` and
/// `/teachers/{id}/availability`.
class StudentSchedulingApiRepository implements StudentSchedulingRepository {
  StudentSchedulingApiRepository(this._client);

  final ApiClient _client;

  @override
  Future<ApiResult<PublicAvailability>> availability(String teacherId) => _client.get(
    '/api/v1/teachers/$teacherId/availability',
    (data) => PublicAvailability.fromJson(data! as Map<String, dynamic>),
  );

  @override
  Future<ApiResult<BookingRequest>> requestLessons(NewBooking booking) => _client.post(
    '/api/v1/learning/bookings',
    booking.toJson(),
    (data) => BookingRequest.fromJson(data! as Map<String, dynamic>),
  );

  @override
  Future<ApiResult<List<SlotPreview>>> preview(NewBooking booking) =>
      _client.post('/api/v1/learning/bookings/preview', booking.toJson(), (data) => _list(data, SlotPreview.fromJson));

  @override
  Future<ApiResult<List<BookingRequest>>> myRequests() =>
      _client.get('/api/v1/learning/bookings', (data) => _list(data, BookingRequest.fromJson));

  @override
  Future<ApiResult<BookingRequest>> withdraw(String requestId) => _client.post(
    '/api/v1/learning/bookings/$requestId/withdraw',
    null,
    (data) => BookingRequest.fromJson(data! as Map<String, dynamic>),
  );

  @override
  Future<ApiResult<List<LessonSession>>> sessions() =>
      _client.get('/api/v1/learning/sessions', (data) => _list(data, LessonSession.fromJson));

  @override
  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason}) => _client.post(
    '/api/v1/learning/sessions/$sessionId/cancel',
    {'reason': reason},
    (data) => LessonSession.fromJson(data! as Map<String, dynamic>),
  );
}

/// [TeacherSchedulingRepository] backed by `/api/v1/teacher/availability`, `/time-off`, `/bookings` and `/sessions`.
class TeacherSchedulingApiRepository implements TeacherSchedulingRepository {
  TeacherSchedulingApiRepository(this._client);

  static const _base = '/api/v1/teacher';

  final ApiClient _client;

  TeacherAvailability _availability(Object? data) => TeacherAvailability.fromJson(data! as Map<String, dynamic>);

  BookingRequest _request(Object? data) => BookingRequest.fromJson(data! as Map<String, dynamic>);

  LessonSession _session(Object? data) => LessonSession.fromJson(data! as Map<String, dynamic>);

  @override
  Future<ApiResult<TeacherAvailability>> availability() => _client.get('$_base/availability', _availability);

  @override
  Future<ApiResult<TeacherAvailability>> saveAvailability(List<WeeklyWindow> windows) =>
      _client.put('$_base/availability', {
        'windows': [for (final window in windows) window.toJson()],
      }, _availability);

  @override
  Future<ApiResult<TimeOff>> addTimeOff(
    DateTime start,
    DateTime end, {
    String? reason,
    bool cancelCoveredLessons = false,
  }) => _client.post('$_base/time-off', {
    'startUtc': start.toUtc().toIso8601String(),
    'endUtc': end.toUtc().toIso8601String(),
    'reason': reason,
    'cancelCoveredLessons': cancelCoveredLessons,
  }, (data) => TimeOff.fromJson(data! as Map<String, dynamic>));

  @override
  Future<ApiResult<bool>> deleteTimeOff(String timeOffId) =>
      _client.delete('$_base/time-off/$timeOffId', (data) => data! as bool);

  @override
  Future<ApiResult<List<BookingRequest>>> requests() =>
      _client.get('$_base/bookings', (data) => _list(data, BookingRequest.fromJson));

  @override
  Future<ApiResult<BookingRequest>> approve(
    String requestId,
    List<String> slotIds, {
    String? meetingUrl,
    String? location,
    String? note,
  }) => _client.post('$_base/bookings/$requestId/approve', {
    'slotIds': slotIds,
    'meetingUrl': meetingUrl,
    'location': location,
    'note': note,
  }, _request);

  @override
  Future<ApiResult<BookingRequest>> reject(String requestId, {String? note}) =>
      _client.post('$_base/bookings/$requestId/reject', {'note': note}, _request);

  @override
  Future<ApiResult<List<LessonSession>>> sessions() =>
      _client.get('$_base/sessions', (data) => _list(data, LessonSession.fromJson));

  @override
  Future<ApiResult<LessonSession>> cancel(String sessionId, {String? reason}) =>
      _client.post('$_base/sessions/$sessionId/cancel', {'reason': reason}, _session);

  @override
  Future<ApiResult<LessonSession>> reschedule(String sessionId, DateTime start, {String? reason}) => _client.post(
    '$_base/sessions/$sessionId/reschedule',
    {'startUtc': start.toUtc().toIso8601String(), 'reason': reason},
    _session,
  );
}
