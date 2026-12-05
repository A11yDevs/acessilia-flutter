import '../store/acessilia_store.dart';

/// Ported from academic.service.js (Node.js/Fastify)
/// Handles courses, subjects, classes, enrollments, and academic period logic
class AcademicRepository {
  final AcessiliaStore _store;

  AcademicRepository(this._store);

  // ==================== COURSES ====================

  List<Map<String, dynamic>> listCourses() => _store.listCourses();

  Map<String, dynamic> createCourse({
    required String name,
    required String code,
    required int departmentId,
  }) {
    final newId = _store.listCourses().isEmpty
        ? 1
        : _store.listCourses()
            .map((c) => c['id'] as int)
            .reduce((a, b) => a > b ? a : b) + 1;

    final course = <String, dynamic>{
      'id': newId,
      'name': name,
      'code': code,
      'department_id': departmentId,
      'status': 'ACTIVE',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    _store.listCourses().add(course);
    return course;
  }

  Map<String, dynamic>? getCourse(String courseId) {
    for (final c in _store.listCourses()) {
      if (c['id'] == courseId) {
        return Map<String, dynamic>.from(c);
      }
    }
    return null;
  }

  // ==================== SUBJECTS ====================

  List<Map<String, dynamic>> listSubjects() => _store.listAllSubjects();

  Map<String, dynamic> createSubject({
    required String name,
    required String code,
    required int departmentId,
    required int workloadHours,
  }) {
    final newId = _store.listAllSubjects().isEmpty
        ? 1
        : _store.listAllSubjects()
            .map((s) => s['id'] as int)
            .reduce((a, b) => a > b ? a : b) + 1;

    final subject = <String, dynamic>{
      'id': newId,
      'course_id': 0, // Will be linked later
      'department_id': departmentId,
      'name': name,
      'description': '',
      'workload_hours': workloadHours,
      'status': 'ACTIVE',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    _store.listAllSubjects().add(subject);
    return subject;
  }

  Map<String, dynamic>? getSubject(String subjectId) {
    for (final s in _store.listAllSubjects()) {
      if (s['id'] == subjectId) {
        return Map<String, dynamic>.from(s);
      }
    }
    return null;
  }

  // ==================== MATRIZ CURRICULAR ====================

  List<Map<String, dynamic>> getCourseSubjects(int courseId) {
    return _store.listCourseSubjects();
  }

  void linkSubjectToCourse({
    required int courseId,
    required int subjectId,
    required int recommendedSemester,
    required bool isMandatory,
  }) {
    // Implementation depends on store structure; uses listCourseSubjects
    final csList = _store.listCourseSubjects();
    Map<String, dynamic>? existing;
    for (final cs in csList) {
      if (cs['course_id'] == courseId && cs['subject_id'] == subjectId) {
        existing = Map<String, dynamic>.from(cs);
        break;
      }
    }

    if (existing != null) {
      // Update existing (simplified)
      existing['recommended_semester'] = recommendedSemester;
      existing['is_mandatory'] = isMandatory;
    } else {
      // Create new (simplified)
      final newId = csList.isEmpty
          ? 1
          : csList.map((cs) => cs['id'] as int).reduce((a, b) => a > b ? a : b) + 1;

      csList.add({
        'id': newId,
        'course_id': courseId,
        'subject_id': subjectId,
        'recommended_semester': recommendedSemester,
        'is_mandatory': isMandatory,
      });
    }
  }

  // ==================== CLASSES ====================

  List<Map<String, dynamic>> listClasses({String? courseId, String? subjectId}) {
    var result = _store.classes;
    if (courseId != null) {
      result = result.where((c) => c['course_id'] == courseId).toList();
    }
    if (subjectId != null) {
      result = result.where((c) => c['subject_id'] == subjectId).toList();
    }
    return result.map((c) => Map<String, dynamic>.from(c)).toList();
  }

  Map<String, dynamic>? getClass(String classId) {
    for (final c in _store.classes) {
      if (c['id'] == classId) {
        return Map<String, dynamic>.from(c);
      }
    }
    return null;
  }

  Map<String, dynamic> createClass({
    required int courseId,
    required int subjectId,
    required String name,
    String? description,
  }) {
    final newId = _store.classes.isEmpty
        ? 1
        : _store.classes.map((c) => c['id'] as int).reduce((a, b) => a > b ? a : b) + 1;

    final classItem = <String, dynamic>{
      'id': newId,
      'course_id': courseId,
      'subject_id': subjectId,
      'name': name,
      'description': description,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };

    _store.classes.add(classItem);
    return classItem;
  }

  void assignTeacherToClass(int classId, int teacherUserId, String roleInClass) {
    final idx = _store.classes.indexWhere((c) => c['id'] == classId);
    if (idx >= 0) {
      _store.classes[idx]['teacher_user_id'] = teacherUserId;
    }
  }

  void removeClassTeacher(int classId, int teacherUserId) {
    final idx = _store.classes.indexWhere((c) => c['id'] == classId);
    if (idx >= 0) {
      _store.classes[idx]['teacher_user_id'] = null;
    }
  }

  // ==================== ENROLLMENTS ====================

  void enrollStudent(String userId, String classId) {
    _store.enrollments.add({
      'user_id': userId,
      'class_id': classId,
      'enrolled_at': DateTime.now().toIso8601String(),
      'status': 'ACTIVE',
    });
  }

  List<Map<String, dynamic>> listEnrollments(String userId) {
    return _store.enrollments
        .where((e) => e['user_id'] == userId)
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  // ==================== ACADEMIC PERIODS ====================

  List<Map<String, dynamic>> listAcademicPeriods() => _store.listAcademicPeriods();
}