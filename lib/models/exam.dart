import 'course.dart';

enum ExamSource {
  manual,
  synced,
}

/// 一场考试。日期用 `YYYY-MM-DD`、时间用 `HH:mm` 字符串存储，
/// 这样手填与教务解析的脏数据（如 8:30 / 08:30:00）都能无损归一。
class ExamItem {
  final String id;
  final String subject;
  final String date; // YYYY-MM-DD
  final String startTime; // HH:mm 或空
  final String endTime; // HH:mm 或空
  final String location;
  final String seat;
  final String note;
  final int colorIndex;

  /// 用户手动选过色系后置为 true，后续同步/同科匹配不再覆盖。
  final bool colorPinned;

  /// 用户编辑过已同步考试：重同步时保留用户版本（同课程 isEditedByUser）。
  final bool isEditedByUser;

  /// 用户删除已同步考试后的墓碑：不显示、不提醒，重同步不复活。
  final bool isHidden;
  final ExamSource source;

  const ExamItem({
    required this.id,
    required this.subject,
    required this.date,
    this.startTime = '',
    this.endTime = '',
    this.location = '',
    this.seat = '',
    this.note = '',
    this.colorIndex = 0,
    this.colorPinned = false,
    this.isEditedByUser = false,
    this.isHidden = false,
    this.source = ExamSource.manual,
  });

  static String normalizeName(String raw) {
    return raw
        .trim()
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .toLowerCase();
  }

  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String normalizeTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    final m = RegExp(r'^(\d{1,2})[:：](\d{1,2})').firstMatch(s);
    if (m == null) return s;
    final h = int.tryParse(m.group(1)!) ?? 0;
    final mi = int.tryParse(m.group(2)!) ?? 0;
    return '${h.clamp(0, 23).toString().padLeft(2, '0')}:${mi.clamp(0, 59).toString().padLeft(2, '0')}';
  }

  DateTime? get dateOnly {
    final parts = date.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    final dt = DateTime(y, m, d);
    // DateTime 会溢出归一（2026-02-30 -> 03-02），非法日期必须判空，
    // 否则显示日期与星期/倒计时/提醒的实际日期对不上。
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  DateTime? get startDateTime {
    final d = dateOnly;
    final t = normalizeTime(startTime);
    if (d == null || t.isEmpty) return null;
    final parts = t.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final mi = int.tryParse(parts[1]);
    if (h == null || mi == null) return null;
    return DateTime(d.year, d.month, d.day, h, mi);
  }

  DateTime? get endDateTime {
    final d = dateOnly;
    final t = normalizeTime(endTime);
    if (d == null) return null;
    if (t.isEmpty) {
      final s = startDateTime;
      return s?.add(const Duration(minutes: 120));
    }
    final parts = t.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final mi = int.tryParse(parts[1]);
    if (h == null || mi == null) return null;
    return DateTime(d.year, d.month, d.day, h, mi);
  }

  bool isEndedAt(DateTime now) {
    final d = dateOnly;
    if (d == null) return false;
    final end = endDateTime ??
        (startDateTime != null
            ? startDateTime!.add(const Duration(minutes: 120))
            : DateTime(d.year, d.month, d.day, 23, 59, 59));
    return !end.isAfter(now);
  }

  int daysFrom(DateTime today) {
    final d = dateOnly;
    if (d == null) return 0;
    final base = DateTime(today.year, today.month, today.day);
    return d.difference(base).inDays;
  }

  String get timeRangeLabel {
    final s = normalizeTime(startTime);
    final e = normalizeTime(endTime);
    if (s.isEmpty && e.isEmpty) return '';
    if (s.isNotEmpty && e.isNotEmpty) return '$s – $e';
    return s.isNotEmpty ? s : e;
  }

  ExamItem copyWith({
    String? id,
    String? subject,
    String? date,
    String? startTime,
    String? endTime,
    String? location,
    String? seat,
    String? note,
    int? colorIndex,
    bool? colorPinned,
    bool? isEditedByUser,
    bool? isHidden,
    ExamSource? source,
  }) {
    return ExamItem(
      id: id ?? this.id,
      subject: subject ?? this.subject,
      date: date ?? this.date,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      location: location ?? this.location,
      seat: seat ?? this.seat,
      note: note ?? this.note,
      colorIndex: colorIndex ?? this.colorIndex,
      colorPinned: colorPinned ?? this.colorPinned,
      isEditedByUser: isEditedByUser ?? this.isEditedByUser,
      isHidden: isHidden ?? this.isHidden,
      source: source ?? this.source,
    );
  }

  factory ExamItem.fromJson(Map<String, dynamic> json) {
    final subject = (json['subject'] as String? ?? '').trim();
    final date = (json['date'] as String? ?? '').trim();
    return ExamItem(
      id: json['id'] as String? ??
          makeSyncedId(
            subject: subject,
            date: date,
            startTime: json['startTime'] as String? ?? '',
            location: json['location'] as String? ?? '',
            seat: json['seat'] as String? ?? '',
          ),
      subject: subject,
      date: date,
      startTime: normalizeTime(json['startTime'] as String? ?? ''),
      endTime: normalizeTime(json['endTime'] as String? ?? ''),
      location: (json['location'] as String? ?? '').trim(),
      seat: (json['seat'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
      colorIndex: (json['colorIndex'] as num?)?.toInt() ??
          CourseItem.defaultColorIndexForName(subject),
      colorPinned: json['colorPinned'] == true,
      isEditedByUser: json['isEditedByUser'] == true,
      isHidden: json['isHidden'] == true,
      source: (json['source'] as String?) == 'synced'
          ? ExamSource.synced
          : ExamSource.manual,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'subject': subject,
        'date': date,
        'startTime': startTime,
        'endTime': endTime,
        'location': location,
        'seat': seat,
        'note': note,
        'colorIndex': colorIndex,
        'colorPinned': colorPinned,
        if (isEditedByUser) 'isEditedByUser': true,
        if (isHidden) 'isHidden': true,
        'source': source == ExamSource.synced ? 'synced' : 'manual',
      };

  static String makeSyncedId({
    required String subject,
    required String date,
    required String startTime,
    required String location,
    required String seat,
  }) {
    final raw = '${normalizeName(subject)}|$date|${normalizeTime(startTime)}|'
        '${location.trim()}|${seat.trim()}';
    var hash = 0;
    for (final code in raw.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return 'sync_exam_$hash';
  }

  factory ExamItem.fromParserJson(Map<String, dynamic> json) {
    final subject = (json['subject'] as String? ??
            json['courseName'] as String? ??
            json['name'] as String? ??
            '')
        .trim();
    final date = (json['date'] as String? ?? '').trim();
    final startTime = normalizeTime(json['startTime'] as String? ?? '');
    final endTime = normalizeTime(json['endTime'] as String? ?? '');
    final location = (json['location'] as String? ?? '').trim();
    final seat =
        (json['seat'] as String? ?? json['seatNo'] as String? ?? '').trim();
    final note = (json['note'] as String? ?? '').trim();
    return ExamItem(
      id: makeSyncedId(
        subject: subject,
        date: date,
        startTime: startTime,
        location: location,
        seat: seat,
      ),
      subject: subject,
      date: date,
      startTime: startTime,
      endTime: endTime,
      location: location,
      seat: seat,
      note: note,
      colorIndex: CourseItem.defaultColorIndexForName(subject),
      source: ExamSource.synced,
    );
  }
}
