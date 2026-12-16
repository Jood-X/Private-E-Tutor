import '../../../core/state/loadable_cubit.dart';
import '../models/performance_models.dart';

/// The signed-in student's results by topic in one course.
class MyPerformanceCubit extends LoadableCubit<CoursePerformance> {
  MyPerformanceCubit({required PerformanceRepository repository, required String courseId})
    : super(() => repository.mine(courseId));
}

/// The class view of one of the teacher's courses.
class ClassPerformanceCubit extends LoadableCubit<ClassPerformance> {
  ClassPerformanceCubit({required TeacherPerformanceRepository repository, required String courseId})
    : super(() => repository.forClass(courseId));
}

/// One student's results by topic, for their teacher.
class StudentPerformanceCubit extends LoadableCubit<StudentCoursePerformance> {
  StudentPerformanceCubit({
    required TeacherPerformanceRepository repository,
    required String courseId,
    required String studentId,
  }) : super(() => repository.forStudent(courseId, studentId));
}
