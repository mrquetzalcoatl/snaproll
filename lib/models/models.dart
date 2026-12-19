int _i(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

int? _iOrNull(dynamic value) {
  if (value == null) return null;
  return _i(value);
}

String _s(dynamic value) => value == null ? '' : '$value';

String? _sOrNull(dynamic value) {
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.role,
    required this.roleLabel,
    required this.phone,
    required this.avatarPath,
    required this.avatarUrl,
    required this.accent,
    required this.lastLoginAt,
    required this.createdAt,
  });

  final int id;
  final String name;
  final String role;
  final String roleLabel;
  final String phone;
  final String avatarPath;
  final String avatarUrl;
  final String accent;
  final String? lastLoginAt;
  final String? createdAt;

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: _i(json['id']),
      name: _s(json['name']),
      role: _s(json['role']),
      roleLabel: _s(json['role_label']),
      phone: _s(json['phone']),
      avatarPath: _s(json['avatar_path']),
      avatarUrl: _s(json['avatar_url']),
      accent: _s(json['accent']),
      lastLoginAt: _sOrNull(json['last_login_at']),
      createdAt: _sOrNull(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'role': role,
    'role_label': roleLabel,
    'phone': phone,
    'avatar_path': avatarPath,
    'avatar_url': avatarUrl,
    'accent': accent,
    'last_login_at': lastLoginAt,
    'created_at': createdAt,
  };
}

class AssignmentSummary {
  const AssignmentSummary({
    required this.total,
    required this.active,
    required this.waiting,
    required this.done,
    required this.failed,
  });

  const AssignmentSummary.empty()
    : total = 0,
      active = 0,
      waiting = 0,
      done = 0,
      failed = 0;

  final int total;
  final int active;
  final int waiting;
  final int done;
  final int failed;

  factory AssignmentSummary.fromJson(Map<String, dynamic> json) {
    return AssignmentSummary(
      total: _i(json['total']),
      active: _i(json['active']),
      waiting: _i(json['waiting']),
      done: _i(json['done']),
      failed: _i(json['failed']),
    );
  }
}

class Assignment {
  const Assignment({
    required this.id,
    required this.title,
    required this.type,
    required this.typeLabel,
    required this.priority,
    required this.status,
    required this.statusLabel,
    required this.address,
    required this.notes,
    required this.dueDate,
    required this.evidenceRequired,
    required this.companyId,
    required this.companyName,
    required this.companyLocation,
    required this.companyPhone,
    required this.evidenceCount,
    required this.reportCount,
    required this.lastReportStatus,
    required this.createdAt,
    required this.updatedAt,
    required this.completedAt,
    this.pendingSync = false,
  });

  final int id;
  final String title;
  final String type;
  final String typeLabel;
  final String priority;
  final String status;
  final String statusLabel;
  final String address;
  final String notes;
  final String? dueDate;
  final bool evidenceRequired;
  final int? companyId;
  final String companyName;
  final String companyLocation;
  final String companyPhone;
  final int evidenceCount;
  final int reportCount;
  final String? lastReportStatus;
  final String? createdAt;
  final String? updatedAt;
  final String? completedAt;

  /// Hay una operación guardada en el teléfono esperando conexión.
  final bool pendingSync;

  Assignment copyWith({
    String? status,
    String? statusLabel,
    int? evidenceCount,
    int? reportCount,
    String? lastReportStatus,
    bool? pendingSync,
  }) {
    return Assignment(
      id: id,
      title: title,
      type: type,
      typeLabel: typeLabel,
      priority: priority,
      status: status ?? this.status,
      statusLabel: statusLabel ?? this.statusLabel,
      address: address,
      notes: notes,
      dueDate: dueDate,
      evidenceRequired: evidenceRequired,
      companyId: companyId,
      companyName: companyName,
      companyLocation: companyLocation,
      companyPhone: companyPhone,
      evidenceCount: evidenceCount ?? this.evidenceCount,
      reportCount: reportCount ?? this.reportCount,
      lastReportStatus: lastReportStatus ?? this.lastReportStatus,
      createdAt: createdAt,
      updatedAt: updatedAt,
      completedAt: completedAt,
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  bool get isActive =>
      const ['asignada', 'en_proceso', 'pendiente'].contains(status);
  bool get isWaiting => const ['enviada', 'en_revision'].contains(status);
  bool get isDone => const ['aprobada', 'finalizada'].contains(status);
  bool get isFailed => status == 'no_completada';
  bool get isClosed => isDone || isFailed;
  bool get isHistory => isWaiting || isClosed;
  bool get isOpenWork => isActive;

  factory Assignment.fromJson(Map<String, dynamic> json) {
    return Assignment(
      id: _i(json['id']),
      title: _s(json['title']),
      type: _s(json['type']),
      typeLabel: _s(json['type_label']),
      priority: _s(json['priority']),
      status: _s(json['status']),
      statusLabel: _s(json['status_label']),
      address: _s(json['address']),
      notes: _s(json['notes']),
      dueDate: _sOrNull(json['due_date']),
      evidenceRequired: _i(json['evidence_required']) == 1,
      companyId: _iOrNull(json['company_id']),
      companyName: _s(json['company_name']),
      companyLocation: _s(json['company_location']),
      companyPhone: _s(json['company_phone']),
      evidenceCount: _i(json['evidence_count']),
      reportCount: _i(json['report_count']),
      lastReportStatus: _sOrNull(json['last_report_status']),
      createdAt: _sOrNull(json['created_at']),
      updatedAt: _sOrNull(json['updated_at']),
      completedAt: _sOrNull(json['completed_at']),
    );
  }
}

class Evidence {
  const Evidence({
    required this.id,
    required this.assignmentId,
    required this.reportId,
    required this.uploadedBy,
    required this.kind,
    required this.type,
    required this.status,
    required this.note,
    required this.filePath,
    required this.fileUrl,
    required this.originalName,
    required this.mimeType,
    required this.fileSize,
    required this.createdAt,
  });

  final int id;
  final int assignmentId;
  final int? reportId;
  final int? uploadedBy;
  final String kind;
  final String type;
  final String status;
  final String note;
  final String filePath;
  final String fileUrl;
  final String originalName;
  final String mimeType;
  final int fileSize;
  final String? createdAt;

  bool get isReportAttachment => kind == 'reporte';
  bool get isApproved => status == 'Aprobada';

  factory Evidence.fromJson(Map<String, dynamic> json) {
    return Evidence(
      id: _i(json['id']),
      assignmentId: _i(json['assignment_id']),
      reportId: _iOrNull(json['report_id']),
      uploadedBy: _iOrNull(json['uploaded_by']),
      kind: _s(json['kind']),
      type: _s(json['type']),
      status: _s(json['status']),
      note: _s(json['note']),
      filePath: _s(json['file_path']),
      fileUrl: _s(json['file_url']),
      originalName: _s(json['original_name']),
      mimeType: _s(json['mime_type']),
      fileSize: _i(json['file_size']),
      createdAt: _sOrNull(json['created_at']),
    );
  }
}

/// Foto lista para enviarse junto con el reporte al finalizar la asignación.
class PendingPhoto {
  const PendingPhoto({
    required this.path,
    required this.fileName,
    required this.type,
  });

  final String path;
  final String fileName;
  final String type;
}

class Report {
  const Report({
    required this.id,
    required this.assignmentId,
    required this.userId,
    required this.note,
    required this.status,
    required this.statusLabel,
    required this.reviewedAt,
    required this.createdAt,
    required this.evidence,
  });

  final int id;
  final int assignmentId;
  final int? userId;
  final String note;
  final String status;
  final String statusLabel;
  final String? reviewedAt;
  final String? createdAt;
  final List<Evidence> evidence;

  factory Report.fromJson(Map<String, dynamic> json) {
    final rawEvidence = json['evidence'];
    return Report(
      id: _i(json['id']),
      assignmentId: _i(json['assignment_id']),
      userId: _iOrNull(json['user_id']),
      note: _s(json['note']),
      status: _s(json['status']),
      statusLabel: _s(json['status_label']),
      reviewedAt: _sOrNull(json['reviewed_at']),
      createdAt: _sOrNull(json['created_at']),
      evidence: rawEvidence is List
          ? rawEvidence
                .whereType<Map>()
                .map(
                  (item) => Evidence.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList()
          : const [],
    );
  }
}

class AssignmentDetail {
  const AssignmentDetail({
    required this.assignment,
    required this.evidence,
    required this.reports,
  });

  final Assignment assignment;
  final List<Evidence> evidence;
  final List<Report> reports;

  factory AssignmentDetail.fromJson(Map<String, dynamic> json) {
    final rawAssignment = json['assignment'];
    if (rawAssignment is! Map) {
      throw const FormatException('La asignación llegó incompleta.');
    }

    return AssignmentDetail(
      assignment: Assignment.fromJson(Map<String, dynamic>.from(rawAssignment)),
      evidence: (json['evidence'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Evidence.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      reports: (json['reports'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Report.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }
}
