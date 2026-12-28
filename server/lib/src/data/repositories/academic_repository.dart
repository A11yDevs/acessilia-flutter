import 'package:sqlite3/sqlite3.dart';

/// Course row with joined department info.
class Course {
  Course({
    required this.id,
    required this.departmentId,
    required this.code,
    required this.name,
    required this.modality,
    required this.durationSemesters,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.departmentName,
  });

  final int id;
  final int departmentId;
  final String code;
  final String name;
  final String modality;
  final int durationSemesters;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? departmentName;

  Map<String, Object?> toJson() => {
        'id': id,
        'departmentId': departmentId,
        'code': code,
        'name': name,
        'modality': modality,
        'durationSemesters': durationSemesters,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (departmentName != null) 'departmentName': departmentName,
      };
}

/// Subject row with joined department info.
class Subject {
  Subject({
    required this.id,
    required this.departmentId,
    required this.code,
    required this.name,
    this.description,
    required this.workloadHours,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.departmentName,
  });

  final int id;
  final int departmentId;
  final String code;
  final String name;
  final String? description;
  final int workloadHours;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? departmentName;

  Map<String, Object?> toJson() => {
        'id': id,
        'departmentId': departmentId,
        'code': code,
        'name': name,
        'description': description,
        'workloadHours': workloadHours,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (departmentName != null) 'departmentName': departmentName,
      };
}

/// Curriculum matrix entry (Course <-> Subject M:N).
class CourseSubject {
  CourseSubject({
    required this.id,
    required this.courseId,
    required this.subjectId,
    required this.recommendedSemester,
    required this.isMandatory,
    required this.createdAt,
    this.courseName,
    this.subjectName,
    this.subjectCode,
  });

  final int id;
  final int courseId;
  final int subjectId;
  final int recommendedSemester;
  final bool isMandatory;
  final DateTime createdAt;
  final String? courseName;
  final String? subjectName;
  final String? subjectCode;

  Map<String, Object?> toJson() => {
        'id': id,
        'courseId': courseId,
        'subjectId': subjectId,
        'recommendedSemester': recommendedSemester,
        'isMandatory': isMandatory,
        'createdAt': createdAt.toIso8601String(),
        if (courseName != null) 'courseName': courseName,
        if (subjectName != null) 'subjectName': subjectName,
        if (subjectCode != null) 'subjectCode': subjectCode,
      };
}

/// Academic period row.
class AcademicPeriod {
  AcademicPeriod({
    required this.id,
    required this.institutionId,
    required this.code,
    required this.startDate,
    required this.endDate,
    required this.isActive,
    required this.createdAt,
    this.institutionName,
  });

  final int id;
  final int institutionId;
  final String code;
  final DateTime startDate;
  final DateTime endDate;
  final bool isActive;
  final DateTime createdAt;
  final String? institutionName;

  Map<String, Object?> toJson() => {
        'id': id,
        'institutionId': institutionId,
        'code': code,
        'startDate': startDate.toIso8601String(),
        'endDate': endDate.toIso8601String(),
        'isActive': isActive,
        'createdAt': createdAt.toIso8601String(),
        if (institutionName != null) 'institutionName': institutionName,
      };
}

/// Class row with joined course, subject, period info.
class Class {
  Class({
    required this.id,
    required this.courseId,
    required this.subjectId,
    required this.academicPeriodId,
    required this.code,
    this.location,
    this.scheduleDescription,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.courseName,
    this.subjectName,
    this.periodCode,
    this.teacherNames,
    this.studentCount,
    this.monitorNames,
  });

  final int id;
  final int courseId;
  final int subjectId;
  final int academicPeriodId;
  final String code;
  final String? location;
  final String? scheduleDescription;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? courseName;
  final String? subjectName;
  final String? periodCode;
  final List<String>? teacherNames;
  final int? studentCount;
  final List<String>? monitorNames;

  Map<String, Object?> toJson() => {
        'id': id,
        'courseId': courseId,
        'subjectId': subjectId,
        'academicPeriodId': academicPeriodId,
        'code': code,
        'location': location,
        'scheduleDescription': scheduleDescription,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (courseName != null) 'courseName': courseName,
        if (subjectName != null) 'subjectName': subjectName,
        if (periodCode != null) 'periodCode': periodCode,
        if (teacherNames != null) 'teacherNames': teacherNames,
        if (studentCount != null) 'studentCount': studentCount,
        if (monitorNames != null) 'monitorNames': monitorNames,
      };
}

/// Enrollment row with joined user and class info.
class Enrollment {
  Enrollment({
    required this.id,
    required this.studentUserId,
    required this.classId,
    required this.status,
    required this.enrolledAt,
    this.studentName,
    this.studentEmail,
    this.classCode,
    this.subjectName,
  });

  final int id;
  final int studentUserId;
  final int classId;
  final String status;
  final DateTime enrolledAt;
  final String? studentName;
  final String? studentEmail;
  final String? classCode;
  final String? subjectName;

  Map<String, Object?> toJson() => {
        'id': id,
        'studentUserId': studentUserId,
        'classId': classId,
        'status': status,
        'enrolledAt': enrolledAt.toIso8601String(),
        if (studentName != null) 'studentName': studentName,
        if (studentEmail != null) 'studentEmail': studentEmail,
        if (classCode != null) 'classCode': classCode,
        if (subjectName != null) 'subjectName': subjectName,
      };
}

/// Teacher profile extension.
class TeacherProfile {
  TeacherProfile({
    required this.userId,
    required this.departmentId,
    this.academicTitle,
    this.officeLocation,
    this.departmentName,
    this.userName,
    this.userEmail,
  });

  final int userId;
  final int departmentId;
  final String? academicTitle;
  final String? officeLocation;
  final String? departmentName;
  final String? userName;
  final String? userEmail;

  Map<String, Object?> toJson() => {
        'userId': userId,
        'departmentId': departmentId,
        'academicTitle': academicTitle,
        'officeLocation': officeLocation,
        if (departmentName != null) 'departmentName': departmentName,
        if (userName != null) 'userName': userName,
        if (userEmail != null) 'userEmail': userEmail,
      };
}

/// Student profile extension.
class StudentProfile {
  StudentProfile({
    required this.userId,
    required this.courseId,
    required this.entryPeriodId,
    required this.currentSemester,
    this.courseName,
    this.userName,
    this.userEmail,
  });

  final int userId;
  final int courseId;
  final int entryPeriodId;
  final int currentSemester;
  final String? courseName;
  final String? userName;
  final String? userEmail;

  Map<String, Object?> toJson() => {
        'userId': userId,
        'courseId': courseId,
        'entryPeriodId': entryPeriodId,
        'currentSemester': currentSemester,
        if (courseName != null) 'courseName': courseName,
        if (userName != null) 'userName': userName,
        if (userEmail != null) 'userEmail': userEmail,
      };
}

/// Class detail with full relationships.
class ClassDetail {
  ClassDetail({
    required this.classInfo,
    required this.teachers,
    required this.students,
    required this.monitors,
    required this.materials,
  });

  final Class classInfo;
  final List<TeacherProfile> teachers;
  final List<StudentProfile> students;
  final List<TeacherProfile> monitors;
  final List<Map<String, Object?>> materials;

  Map<String, Object?> toJson() => {
        'class': classInfo.toJson(),
        'teachers': teachers.map((t) => t.toJson()).toList(),
        'students': students.map((s) => s.toJson()).toList(),
        'monitors': monitors.map((m) => m.toJson()).toList(),
        'materials': materials,
      };
}

/// Typed access to academic data: courses, subjects, curriculum, periods, classes,
/// enrollments, teacher/student/monitor links, and profiles.
class AcademicRepository {
  AcademicRepository(this._db);

  final Database _db;

  // ──────────────────────────────────────────────────────────────
  // Institutions, Campuses, Departments (read-only from admin)
  // ──────────────────────────────────────────────────────────────

  List<Map<String, Object?>> listInstitutions() {
    return _db.select('SELECT * FROM institutions ORDER BY name')
        .map((r) => Map<String, Object?>.from(r)).toList();
  }

  List<Map<String, Object?>> listCampuses({int? institutionId}) {
    final where = institutionId != null ? 'WHERE institution_id = ?' : '';
    final params = institutionId != null ? [institutionId] : [];
    return _db.select('SELECT c.*, i.name AS institution_name FROM campuses c JOIN institutions i ON i.id = c.institution_id $where ORDER BY c.name', params)
        .map((r) => Map<String, Object?>.from(r)).toList();
  }

  List<Map<String, Object?>> listDepartments({int? campusId}) {
    final where = campusId != null ? 'WHERE campus_id = ?' : '';
    final params = campusId != null ? [campusId] : [];
    return _db.select('SELECT d.*, c.name AS campus_name FROM departments d JOIN campuses c ON c.id = d.campus_id $where ORDER BY d.name', params)
        .map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Courses
  // ──────────────────────────────────────────────────────────────

  Course? findCourseById(int id) {
    final rows = _db.select(
      'SELECT c.*, d.name AS department_name FROM courses c JOIN departments d ON d.id = c.department_id WHERE c.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _courseFromRow(rows.first);
  }

  List<Course> listCourses({int? departmentId, String? status, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (departmentId != null) {
      where.add('c.department_id = ?');
      params.add(departmentId);
    }
    if (status != null) {
      where.add('c.status = ?');
      params.add(status);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT c.*, d.name AS department_name FROM courses c JOIN departments d ON d.id = c.department_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY c.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_courseFromRow).toList();
  }

  int countCourses({int? departmentId, String? status}) {
    final where = <String>[];
    final params = <Object?>[];
    if (departmentId != null) {
      where.add('department_id = ?');
      params.add(departmentId);
    }
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM courses ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int createCourse({
    required int departmentId,
    required String code,
    required String name,
    required String modality,
    required int durationSemesters,
    String status = 'ACTIVE',
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO courses (department_id, code, name, modality, duration_semesters, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [departmentId, code, name, modality, durationSemesters, status, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateCourse(int id, {
    String? code,
    String? name,
    String? modality,
    int? durationSemesters,
    String? status,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('code', code);
    add('name', name);
    add('modality', modality);
    add('duration_semesters', durationSemesters);
    add('status', status);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE courses SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteCourse(int id) {
    _db.execute('DELETE FROM courses WHERE id = ?', [id]);
  }

  Course _courseFromRow(Row row) {
    return Course(
      id: row['id'] as int,
      departmentId: row['department_id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      modality: row['modality'] as String,
      durationSemesters: row['duration_semesters'] as int,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      departmentName: row['department_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Subjects
  // ──────────────────────────────────────────────────────────────

  Subject? findSubjectById(int id) {
    final rows = _db.select(
      'SELECT s.*, d.name AS department_name FROM subjects s JOIN departments d ON d.id = s.department_id WHERE s.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _subjectFromRow(rows.first);
  }

  List<Subject> listSubjects({int? departmentId, String? status, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (departmentId != null) {
      where.add('s.department_id = ?');
      params.add(departmentId);
    }
    if (status != null) {
      where.add('s.status = ?');
      params.add(status);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT s.*, d.name AS department_name FROM subjects s JOIN departments d ON d.id = s.department_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY s.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_subjectFromRow).toList();
  }

  int countSubjects({int? departmentId, String? status}) {
    final where = <String>[];
    final params = <Object?>[];
    if (departmentId != null) {
      where.add('department_id = ?');
      params.add(departmentId);
    }
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM subjects ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int createSubject({
    required int departmentId,
    required String code,
    required String name,
    String? description,
    required int workloadHours,
    String status = 'ACTIVE',
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO subjects (department_id, code, name, description, workload_hours, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [departmentId, code, name, description, workloadHours, status, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateSubject(int id, {
    String? code,
    String? name,
    String? description,
    int? workloadHours,
    String? status,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('code', code);
    add('name', name);
    add('description', description);
    add('workload_hours', workloadHours);
    add('status', status);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE subjects SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteSubject(int id) {
    _db.execute('DELETE FROM subjects WHERE id = ?', [id]);
  }

  Subject _subjectFromRow(Row row) {
    return Subject(
      id: row['id'] as int,
      departmentId: row['department_id'] as int,
      code: row['code'] as String,
      name: row['name'] as String,
      description: row['description'] as String?,
      workloadHours: row['workload_hours'] as int,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      departmentName: row['department_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Curriculum Matrix (CourseSubject)
  // ──────────────────────────────────────────────────────────────

  List<CourseSubject> listCourseSubjects({int? courseId, int? subjectId, int limit = 500, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (courseId != null) {
      where.add('cs.course_id = ?');
      params.add(courseId);
    }
    if (subjectId != null) {
      where.add('cs.subject_id = ?');
      params.add(subjectId);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT cs.*, c.name AS course_name, s.name AS subject_name, s.code AS subject_code FROM course_subjects cs JOIN courses c ON c.id = cs.course_id JOIN subjects s ON s.id = cs.subject_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY cs.recommended_semester, c.name, s.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_courseSubjectFromRow).toList();
  }

  int countCourseSubjects({int? courseId, int? subjectId}) {
    final where = <String>[];
    final params = <Object?>[];
    if (courseId != null) {
      where.add('course_id = ?');
      params.add(courseId);
    }
    if (subjectId != null) {
      where.add('subject_id = ?');
      params.add(subjectId);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM course_subjects ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int addCourseSubject({
    required int courseId,
    required int subjectId,
    required int recommendedSemester,
    bool isMandatory = true,
  }) {
    _db.execute(
      'INSERT INTO course_subjects (course_id, subject_id, recommended_semester, is_mandatory, created_at) VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [courseId, subjectId, recommendedSemester, isMandatory ? 1 : 0],
    );
    return _db.lastInsertRowId;
  }

  void removeCourseSubject(int courseId, int subjectId) {
    _db.execute('DELETE FROM course_subjects WHERE course_id = ? AND subject_id = ?', [courseId, subjectId]);
  }

  CourseSubject _courseSubjectFromRow(Row row) {
    return CourseSubject(
      id: row['id'] as int,
      courseId: row['course_id'] as int,
      subjectId: row['subject_id'] as int,
      recommendedSemester: row['recommended_semester'] as int,
      isMandatory: (row['is_mandatory'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      courseName: row['course_name'] as String?,
      subjectName: row['subject_name'] as String?,
      subjectCode: row['subject_code'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Academic Periods
  // ──────────────────────────────────────────────────────────────

  AcademicPeriod? findPeriodById(int id) {
    final rows = _db.select(
      'SELECT ap.*, i.name AS institution_name FROM academic_periods ap JOIN institutions i ON i.id = ap.institution_id WHERE ap.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _periodFromRow(rows.first);
  }

  List<AcademicPeriod> listPeriods({int? institutionId, bool? isActive, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (institutionId != null) {
      where.add('ap.institution_id = ?');
      params.add(institutionId);
    }
    if (isActive != null) {
      where.add('ap.is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT ap.*, i.name AS institution_name FROM academic_periods ap JOIN institutions i ON i.id = ap.institution_id ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY ap.start_date DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_periodFromRow).toList();
  }

  int countPeriods({int? institutionId, bool? isActive}) {
    final where = <String>[];
    final params = <Object?>[];
    if (institutionId != null) {
      where.add('institution_id = ?');
      params.add(institutionId);
    }
    if (isActive != null) {
      where.add('is_active = ?');
      params.add(isActive ? 1 : 0);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM academic_periods ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int createPeriod({
    required int institutionId,
    required String code,
    required DateTime startDate,
    required DateTime endDate,
    bool isActive = false,
  }) {
    _db.execute(
      'INSERT INTO academic_periods (institution_id, code, start_date, end_date, is_active, created_at) VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP)',
      [institutionId, code, startDate.toIso8601String(), endDate.toIso8601String(), isActive ? 1 : 0],
    );
    return _db.lastInsertRowId;
  }

  void updatePeriod(int id, {
    int? institutionId,
    String? code,
    DateTime? startDate,
    DateTime? endDate,
    bool? isActive,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('institution_id', institutionId);
    add('code', code);
    add('start_date', startDate?.toIso8601String());
    add('end_date', endDate?.toIso8601String());
    add('is_active', isActive == null ? null : (isActive ? 1 : 0));
    if (sets.isEmpty) return;
    // academic_periods has no updated_at column in the migrated schema.
    params.add(id);
    _db.execute('UPDATE academic_periods SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deletePeriod(int id) {
    _db.execute('DELETE FROM academic_periods WHERE id = ?', [id]);
  }

  AcademicPeriod _periodFromRow(Row row) {
    return AcademicPeriod(
      id: row['id'] as int,
      institutionId: row['institution_id'] as int,
      code: row['code'] as String,
      startDate: DateTime.parse(row['start_date'] as String),
      endDate: DateTime.parse(row['end_date'] as String),
      isActive: (row['is_active'] as int) == 1,
      createdAt: DateTime.parse(row['created_at'] as String),
      institutionName: row['institution_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Classes
  // ──────────────────────────────────────────────────────────────

  Class? findClassById(int id) {
    final rows = _db.select(
      'SELECT cl.*, c.name AS course_name, s.name AS subject_name, ap.code AS period_code '
      'FROM classes cl '
      'JOIN courses c ON c.id = cl.course_id '
      'JOIN subjects s ON s.id = cl.subject_id '
      'JOIN academic_periods ap ON ap.id = cl.academic_period_id '
      'WHERE cl.id = ?',
      [id],
    );
    if (rows.isEmpty) return null;
    final cl = _classFromRow(rows.first);
    return cl.copyWith(
      teacherNames: _teacherNamesForClass(id),
      studentCount: _studentCountForClass(id),
      monitorNames: _monitorNamesForClass(id),
    );
  }

  List<Class> listClasses({int? courseId, int? subjectId, int? academicPeriodId, String? status, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (courseId != null) {
      where.add('cl.course_id = ?');
      params.add(courseId);
    }
    if (subjectId != null) {
      where.add('cl.subject_id = ?');
      params.add(subjectId);
    }
    if (academicPeriodId != null) {
      where.add('cl.academic_period_id = ?');
      params.add(academicPeriodId);
    }
    if (status != null) {
      where.add('cl.status = ?');
      params.add(status);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT cl.*, c.name AS course_name, s.name AS subject_name, ap.code AS period_code '
      'FROM classes cl '
      'JOIN courses c ON c.id = cl.course_id '
      'JOIN subjects s ON s.id = cl.subject_id '
      'JOIN academic_periods ap ON ap.id = cl.academic_period_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY cl.code LIMIT ? OFFSET ?',
      params,
    );
    return rows.map((r) => _classFromRow(r).copyWith(
      teacherNames: _teacherNamesForClass(r['id'] as int),
      studentCount: _studentCountForClass(r['id'] as int),
      monitorNames: _monitorNamesForClass(r['id'] as int),
    )).toList();
  }

  int countClasses({int? courseId, int? subjectId, int? academicPeriodId, String? status}) {
    final where = <String>[];
    final params = <Object?>[];
    if (courseId != null) {
      where.add('course_id = ?');
      params.add(courseId);
    }
    if (subjectId != null) {
      where.add('subject_id = ?');
      params.add(subjectId);
    }
    if (academicPeriodId != null) {
      where.add('academic_period_id = ?');
      params.add(academicPeriodId);
    }
    if (status != null) {
      where.add('status = ?');
      params.add(status);
    }
    return _db.select(
      'SELECT COUNT(*) AS total FROM classes ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      params,
    ).first['total'] as int;
  }

  int createClass({
    required int courseId,
    required int subjectId,
    required int academicPeriodId,
    required String code,
    String? location,
    String? scheduleDescription,
    String status = 'ACTIVE',
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO classes (course_id, subject_id, academic_period_id, code, location, schedule_description, status, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [courseId, subjectId, academicPeriodId, code, location, scheduleDescription, status, now, now],
    );
    return _db.lastInsertRowId;
  }

  void updateClass(int id, {
    String? code,
    String? location,
    String? scheduleDescription,
    String? status,
  }) {
    final sets = <String>[];
    final params = <Object?>[];
    void add(String column, Object? value) {
      if (value == null) return;
      sets.add('$column = ?');
      params.add(value);
    }
    add('code', code);
    add('location', location);
    add('schedule_description', scheduleDescription);
    add('status', status);
    if (sets.isEmpty) return;
    sets.add('updated_at = CURRENT_TIMESTAMP');
    params.add(id);
    _db.execute('UPDATE classes SET ${sets.join(', ')} WHERE id = ?', params);
  }

  void deleteClass(int id) {
    _db.execute('DELETE FROM classes WHERE id = ?', [id]);
  }

  Class _classFromRow(Row row) {
    return Class(
      id: row['id'] as int,
      courseId: row['course_id'] as int,
      subjectId: row['subject_id'] as int,
      academicPeriodId: row['academic_period_id'] as int,
      code: row['code'] as String,
      location: row['location'] as String?,
      scheduleDescription: row['schedule_description'] as String?,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      courseName: row['course_name'] as String?,
      subjectName: row['subject_name'] as String?,
      periodCode: row['period_code'] as String?,
    );
  }

  List<String> _teacherNamesForClass(int classId) {
    return _db.select(
      'SELECT u.name FROM class_teachers ct JOIN users u ON u.id = ct.teacher_user_id WHERE ct.class_id = ? ORDER BY ct.role_in_class DESC, u.name',
      [classId],
    ).map((r) => r['name'] as String).toList();
  }

  int _studentCountForClass(int classId) {
    return _db.select('SELECT COUNT(*) AS total FROM class_students WHERE class_id = ? AND status = \'MATRICULADO\'', [classId]).first['total'] as int;
  }

  List<String> _monitorNamesForClass(int classId) {
    return _db.select(
      'SELECT u.name FROM class_monitors cm JOIN users u ON u.id = cm.monitor_user_id WHERE cm.class_id = ? AND cm.status = \'ACTIVE\' ORDER BY u.name',
      [classId],
    ).map((r) => r['name'] as String).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Class Detail (Full relationships)
  // ──────────────────────────────────────────────────────────────

  ClassDetail? getClassDetail(int classId) {
    final classInfo = findClassById(classId);
    if (classInfo == null) return null;

    final teachers = _db.select(
      'SELECT tp.*, d.name AS department_name, u.name AS user_name, u.email AS user_email '
      'FROM teachers_profile tp '
      'JOIN users u ON u.id = tp.user_id '
      'JOIN departments d ON d.id = tp.department_id '
      'JOIN class_teachers ct ON ct.teacher_user_id = tp.user_id '
      'WHERE ct.class_id = ? ORDER BY ct.role_in_class DESC, u.name',
      [classId],
    ).map(_teacherProfileFromRow).toList();

    final students = _db.select(
      'SELECT sp.*, c.name AS course_name, u.name AS user_name, u.email AS user_email '
      'FROM students_profile sp '
      'JOIN users u ON u.id = sp.user_id '
      'JOIN courses c ON c.id = sp.course_id '
      'JOIN class_students cs ON cs.student_user_id = sp.user_id '
      'WHERE cs.class_id = ? AND cs.status = \'MATRICULADO\' ORDER BY u.name',
      [classId],
    ).map(_studentProfileFromRow).toList();

    final monitors = _db.select(
      'SELECT tp.*, d.name AS department_name, u.name AS user_name, u.email AS user_email '
      'FROM teachers_profile tp '
      'JOIN users u ON u.id = tp.user_id '
      'JOIN departments d ON d.id = tp.department_id '
      'JOIN class_monitors cm ON cm.monitor_user_id = tp.user_id '
      'WHERE cm.class_id = ? AND cm.status = \'ACTIVE\' ORDER BY u.name',
      [classId],
    ).map(_teacherProfileFromRow).toList();

    // Materials for this class (via subject)
    final materials = _db.select(
      'SELECT m.*, mv.sha256_hash, mv.version_number, mv.version_type '
      'FROM materials m '
      'LEFT JOIN material_versions mv ON mv.material_id = m.id AND mv.version_number = (SELECT COALESCE(MAX(version_number), 1) FROM material_versions WHERE material_id = m.id) '
      'WHERE m.class_id = ? OR m.subject_id = (SELECT subject_id FROM classes WHERE id = ?)'
      'ORDER BY m.created_at DESC LIMIT 20',
      [classId, classId],
    ).map((r) => Map<String, Object?>.from(r)).toList();

    return ClassDetail(
      classInfo: classInfo,
      teachers: teachers,
      students: students,
      monitors: monitors,
      materials: materials,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Class Teachers
  // ──────────────────────────────────────────────────────────────

  void assignTeacherToClass({
    required int classId,
    required int teacherUserId,
    String roleInClass = 'TITULAR',
  }) {
    _db.execute(
      'INSERT OR IGNORE INTO class_teachers (class_id, teacher_user_id, role_in_class, created_at) VALUES (?, ?, ?, CURRENT_TIMESTAMP)',
      [classId, teacherUserId, roleInClass],
    );
  }

  void removeTeacherFromClass(int classId, int teacherUserId) {
    _db.execute('DELETE FROM class_teachers WHERE class_id = ? AND teacher_user_id = ?', [classId, teacherUserId]);
  }

  List<Map<String, Object?>> listClassTeachers(int classId) {
    return _db.select(
      'SELECT ct.*, u.name, u.email FROM class_teachers ct JOIN users u ON u.id = ct.teacher_user_id WHERE ct.class_id = ? ORDER BY ct.role_in_class DESC, u.name',
      [classId],
    ).map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Class Students (Enrollments)
  // ──────────────────────────────────────────────────────────────

  int enrollStudent({
    required int classId,
    required int studentUserId,
  }) {
    _db.execute(
      'INSERT OR IGNORE INTO class_students (class_id, student_user_id, status, enrolled_at) VALUES (?, ?, \'MATRICULADO\', CURRENT_TIMESTAMP)',
      [classId, studentUserId],
    );
    return _db.lastInsertRowId;
  }

  void unenrollStudent(int classId, int studentUserId) {
    _db.execute('DELETE FROM class_students WHERE class_id = ? AND student_user_id = ?', [classId, studentUserId]);
  }

  void updateEnrollmentStatus(int classId, int studentUserId, String status) {
    _db.execute(
      'UPDATE class_students SET status = ? WHERE class_id = ? AND student_user_id = ?',
      [status, classId, studentUserId],
    );
  }

  List<Enrollment> listEnrollments({int? studentUserId, int? classId, String? status, int limit = 200, int offset = 0}) {
    final where = <String>[];
    final params = <Object?>[];
    if (studentUserId != null) {
      where.add('cs.student_user_id = ?');
      params.add(studentUserId);
    }
    if (classId != null) {
      where.add('cs.class_id = ?');
      params.add(classId);
    }
    if (status != null) {
      where.add('cs.status = ?');
      params.add(status);
    }
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT cs.*, u.name AS student_name, u.email AS student_email, cl.code AS class_code, s.name AS subject_name '
      'FROM class_students cs '
      'JOIN users u ON u.id = cs.student_user_id '
      'JOIN classes cl ON cl.id = cs.class_id '
      'JOIN subjects s ON s.id = cl.subject_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY cs.enrolled_at DESC LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_enrollmentFromRow).toList();
  }

  Enrollment _enrollmentFromRow(Row row) {
    return Enrollment(
      id: row['id'] as int? ?? 0,
      studentUserId: row['student_user_id'] as int,
      classId: row['class_id'] as int,
      status: row['status'] as String,
      enrolledAt: DateTime.parse(row['enrolled_at'] as String),
      studentName: row['student_name'] as String?,
      studentEmail: row['student_email'] as String?,
      classCode: row['class_code'] as String?,
      subjectName: row['subject_name'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Class Monitors
  // ──────────────────────────────────────────────────────────────

  void assignMonitor({
    required int classId,
    required int monitorUserId,
    required int assignedByUserId,
  }) {
    _db.execute(
      'INSERT OR IGNORE INTO class_monitors (class_id, monitor_user_id, assigned_by_user_id, status, created_at) VALUES (?, ?, ?, \'ACTIVE\', CURRENT_TIMESTAMP)',
      [classId, monitorUserId, assignedByUserId],
    );
  }

  void removeMonitor(int classId, int monitorUserId) {
    _db.execute('DELETE FROM class_monitors WHERE class_id = ? AND monitor_user_id = ?', [classId, monitorUserId]);
  }

  void updateMonitorStatus(int classId, int monitorUserId, String status) {
    _db.execute(
      'UPDATE class_monitors SET status = ? WHERE class_id = ? AND monitor_user_id = ?',
      [status, classId, monitorUserId],
    );
  }

  List<Map<String, Object?>> listClassMonitors(int classId) {
    return _db.select(
      'SELECT cm.*, u.name, u.email FROM class_monitors cm JOIN users u ON u.id = cm.monitor_user_id WHERE cm.class_id = ? ORDER BY u.name',
      [classId],
    ).map((r) => Map<String, Object?>.from(r)).toList();
  }

  // ──────────────────────────────────────────────────────────────
  // Teacher Profiles
  // ──────────────────────────────────────────────────────────────

  TeacherProfile? getTeacherProfile(int userId) {
    final rows = _db.select(
      'SELECT tp.*, d.name AS department_name, u.name AS user_name, u.email AS user_email '
      'FROM teachers_profile tp '
      'JOIN users u ON u.id = tp.user_id '
      'JOIN departments d ON d.id = tp.department_id '
      'WHERE tp.user_id = ?',
      [userId],
    );
    return rows.isEmpty ? null : _teacherProfileFromRow(rows.first);
  }

  List<TeacherProfile> listTeacherProfiles({int? departmentId, int limit = 200, int offset = 0}) {
    final where = departmentId != null ? 'WHERE tp.department_id = ?' : '';
    final params = departmentId != null ? [departmentId] : [];
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT tp.*, d.name AS department_name, u.name AS user_name, u.email AS user_email '
      'FROM teachers_profile tp '
      'JOIN users u ON u.id = tp.user_id '
      'JOIN departments d ON d.id = tp.department_id '
      '$where ORDER BY u.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_teacherProfileFromRow).toList();
  }

  void createOrUpdateTeacherProfile({
    required int userId,
    required int departmentId,
    String? academicTitle,
    String? officeLocation,
  }) {
    final existing = _db.select('SELECT 1 FROM teachers_profile WHERE user_id = ?', [userId]);
    if (existing.isEmpty) {
      _db.execute(
        'INSERT INTO teachers_profile (user_id, department_id, academic_title, office_location) VALUES (?, ?, ?, ?)',
        [userId, departmentId, academicTitle, officeLocation],
      );
    } else {
      _db.execute(
        'UPDATE teachers_profile SET department_id = ?, academic_title = ?, office_location = ? WHERE user_id = ?',
        [departmentId, academicTitle, officeLocation, userId],
      );
    }
  }

  TeacherProfile _teacherProfileFromRow(Row row) {
    return TeacherProfile(
      userId: row['user_id'] as int,
      departmentId: row['department_id'] as int,
      academicTitle: row['academic_title'] as String?,
      officeLocation: row['office_location'] as String?,
      departmentName: row['department_name'] as String?,
      userName: row['user_name'] as String?,
      userEmail: row['user_email'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Student Profiles
  // ──────────────────────────────────────────────────────────────

  StudentProfile? getStudentProfile(int userId) {
    final rows = _db.select(
      'SELECT sp.*, c.name AS course_name, u.name AS user_name, u.email AS user_email '
      'FROM students_profile sp '
      'JOIN users u ON u.id = sp.user_id '
      'JOIN courses c ON c.id = sp.course_id '
      'WHERE sp.user_id = ?',
      [userId],
    );
    return rows.isEmpty ? null : _studentProfileFromRow(rows.first);
  }

  List<StudentProfile> listStudentProfiles({int? courseId, int limit = 200, int offset = 0}) {
    final where = courseId != null ? 'WHERE sp.course_id = ?' : '';
    final params = courseId != null ? [courseId] : [];
    params.add(limit);
    params.add(offset);

    final rows = _db.select(
      'SELECT sp.*, c.name AS course_name, u.name AS user_name, u.email AS user_email '
      'FROM students_profile sp '
      'JOIN users u ON u.id = sp.user_id '
      'JOIN courses c ON c.id = sp.course_id '
      '$where ORDER BY u.name LIMIT ? OFFSET ?',
      params,
    );
    return rows.map(_studentProfileFromRow).toList();
  }

  void createOrUpdateStudentProfile({
    required int userId,
    required int courseId,
    required int entryPeriodId,
    int currentSemester = 1,
  }) {
    final existing = _db.select('SELECT 1 FROM students_profile WHERE user_id = ?', [userId]);
    if (existing.isEmpty) {
      _db.execute(
        'INSERT INTO students_profile (user_id, course_id, entry_period_id, current_semester) VALUES (?, ?, ?, ?)',
        [userId, courseId, entryPeriodId, currentSemester],
      );
    } else {
      _db.execute(
        'UPDATE students_profile SET course_id = ?, entry_period_id = ?, current_semester = ? WHERE user_id = ?',
        [courseId, entryPeriodId, currentSemester, userId],
      );
    }
  }

  StudentProfile _studentProfileFromRow(Row row) {
    return StudentProfile(
      userId: row['user_id'] as int,
      courseId: row['course_id'] as int,
      entryPeriodId: row['entry_period_id'] as int,
      currentSemester: row['current_semester'] as int,
      courseName: row['course_name'] as String?,
      userName: row['user_name'] as String?,
      userEmail: row['user_email'] as String?,
    );
  }

  // ──────────────────────────────────────────────────────────────
  // Accessibility Preferences
  // ──────────────────────────────────────────────────────────────

  Map<String, Object?> getAccessibilityPreferences(int userId) {
    final rows = _db.select('SELECT * FROM student_accessibility_preferences WHERE user_id = ?', [userId]);
    if (rows.isEmpty) {
      return {
        'preferredFormat': 'html',
        'neededAssistiveTech': '',
        'authorizedObservations': '',
        'consentGivenAt': null,
      };
    }
    return Map<String, Object?>.from(rows.first);
  }

  void saveAccessibilityPreferences({
    required int userId,
    required String preferredFormat,
    String? neededAssistiveTech,
    String? authorizedObservations,
  }) {
    _db.execute(
      'INSERT INTO student_accessibility_preferences (user_id, preferred_format, needed_assistive_tech, authorized_observations, consent_given_at, updated_at) '
      'VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP) '
      'ON CONFLICT(user_id) DO UPDATE SET preferred_format = ?, needed_assistive_tech = ?, authorized_observations = ?, updated_at = CURRENT_TIMESTAMP',
      [userId, preferredFormat, neededAssistiveTech, authorizedObservations, preferredFormat, neededAssistiveTech, authorizedObservations],
    );
  }
}

extension ClassCopyWith on Class {
  Class copyWith({
    List<String>? teacherNames,
    int? studentCount,
    List<String>? monitorNames,
  }) {
    return Class(
      id: id,
      courseId: courseId,
      subjectId: subjectId,
      academicPeriodId: academicPeriodId,
      code: code,
      location: location,
      scheduleDescription: scheduleDescription,
      status: status,
      createdAt: createdAt,
      updatedAt: updatedAt,
      courseName: courseName,
      subjectName: subjectName,
      periodCode: periodCode,
      teacherNames: teacherNames ?? this.teacherNames,
      studentCount: studentCount ?? this.studentCount,
      monitorNames: monitorNames ?? this.monitorNames,
    );
  }
}