enum CourseSource {
  synced,
  manual,
}

class CourseItem {
  final String id;
  final String name;
  final String teacher;
  final int dayOfWeek; // 1 = Monday .. 7 = Sunday
  final int startPeriod; // 1..11
  final int endPeriod; // 1..11
  final List<int> weeks; // sorted unique week numbers
  final String weeksText;
  final String location;
  final String courseCode;
  final String credits;
  final String courseType; // e.g. 初修 / 重修
  final String note;
  final CourseSource source;
  final bool isEditedByUser;
  final bool isHidden;
  final int colorIndex;

  const CourseItem({
    required this.id,
    required this.name,
    required this.teacher,
    required this.dayOfWeek,
    required this.startPeriod,
    required this.endPeriod,
    required this.weeks,
    required this.weeksText,
    required this.location,
    this.courseCode = '',
    this.credits = '',
    this.courseType = '',
    this.note = '',
    this.source = CourseSource.synced,
    this.isEditedByUser = false,
    this.isHidden = false,
    this.colorIndex = 0,
  });

  bool get isRetake => courseType.contains('重修') || courseType.contains('补修');

  /// Short room label for week grid bubbles (e.g. "明辨楼302 软件体系..." -> "明辨楼302")
  String get shortLocation {
    final trimmed = location.trim();
    if (trimmed.isEmpty) return '';
    final spaceIdx = trimmed.indexOf(' ');
    return spaceIdx > 0 ? trimmed.substring(0, spaceIdx) : trimmed;
  }

  bool occursInWeek(int week) => !isHidden && weeks.contains(week);

  /// Stable fingerprint for synced courses so refreshing can match
  /// previously edited or hidden synced items without losing user tweaks.
  static String makeSyncedId({
    required String name,
    required int dayOfWeek,
    required int startPeriod,
    required int endPeriod,
    required List<int> weeks,
  }) {
    final w = [...weeks]..sort();
    return 'sync_${name.trim()}_d${dayOfWeek}_p$startPeriod-${endPeriod}_w${w.join(",")}';
  }

  static int defaultColorIndexForName(String name) {
    var hash = 0;
    for (final code in name.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash % 10;
  }

  CourseItem copyWith({
    String? id,
    String? name,
    String? teacher,
    int? dayOfWeek,
    int? startPeriod,
    int? endPeriod,
    List<int>? weeks,
    String? weeksText,
    String? location,
    String? courseCode,
    String? credits,
    String? courseType,
    String? note,
    CourseSource? source,
    bool? isEditedByUser,
    bool? isHidden,
    int? colorIndex,
  }) {
    return CourseItem(
      id: id ?? this.id,
      name: name ?? this.name,
      teacher: teacher ?? this.teacher,
      dayOfWeek: dayOfWeek ?? this.dayOfWeek,
      startPeriod: startPeriod ?? this.startPeriod,
      endPeriod: endPeriod ?? this.endPeriod,
      weeks: weeks ?? this.weeks,
      weeksText: weeksText ?? this.weeksText,
      location: location ?? this.location,
      courseCode: courseCode ?? this.courseCode,
      credits: credits ?? this.credits,
      courseType: courseType ?? this.courseType,
      note: note ?? this.note,
      source: source ?? this.source,
      isEditedByUser: isEditedByUser ?? this.isEditedByUser,
      isHidden: isHidden ?? this.isHidden,
      colorIndex: colorIndex ?? this.colorIndex,
    );
  }

  factory CourseItem.fromParserJson(Map<String, dynamic> json) {
    final name = (json['name'] as String? ?? '').trim();
    final dayOfWeek = (json['dayOfWeek'] as num?)?.toInt() ?? 1;
    final startPeriod = (json['startPeriod'] as num?)?.toInt() ?? 1;
    final endPeriod = (json['endPeriod'] as num?)?.toInt() ?? startPeriod;
    final weeks = ((json['weeks'] as List<dynamic>?) ?? const [])
        .map((e) => (e as num).toInt())
        .toSet()
        .toList()
      ..sort();
    final isAutoExempt = json['isAutoExempt'] as bool? ?? false;

    return CourseItem(
      id: makeSyncedId(
        name: name,
        dayOfWeek: dayOfWeek,
        startPeriod: startPeriod,
        endPeriod: endPeriod,
        weeks: weeks,
      ),
      name: name,
      teacher: (json['teacher'] as String? ?? '').trim(),
      dayOfWeek: dayOfWeek,
      startPeriod: startPeriod,
      endPeriod: endPeriod,
      weeks: weeks,
      weeksText:
          (json['weeksText'] as String? ?? formatWeeksLabel(weeks)).trim(),
      location: (json['location'] as String? ?? '').trim(),
      courseCode: (json['courseCode'] as String? ?? '').trim(),
      credits: (json['credits'] as String? ?? '').trim(),
      courseType: (json['courseType'] as String? ?? '').trim(),
      source: CourseSource.synced,
      isEditedByUser: false,
      isHidden: isAutoExempt,
      colorIndex: defaultColorIndexForName(name),
    );
  }

  factory CourseItem.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    final weeks = ((json['weeks'] as List<dynamic>?) ?? const [])
        .map((e) => (e as num).toInt())
        .toList()
      ..sort();
    return CourseItem(
      id: json['id'] as String? ?? '',
      name: name,
      teacher: json['teacher'] as String? ?? '',
      dayOfWeek: (json['dayOfWeek'] as num?)?.toInt() ?? 1,
      startPeriod: (json['startPeriod'] as num?)?.toInt() ?? 1,
      endPeriod: (json['endPeriod'] as num?)?.toInt() ?? 2,
      weeks: weeks,
      weeksText: json['weeksText'] as String? ?? formatWeeksLabel(weeks),
      location: json['location'] as String? ?? '',
      courseCode: json['courseCode'] as String? ?? '',
      credits: json['credits'] as String? ?? '',
      courseType: json['courseType'] as String? ?? '',
      note: json['note'] as String? ?? '',
      source: (json['source'] as String?) == 'manual'
          ? CourseSource.manual
          : CourseSource.synced,
      isEditedByUser: json['isEditedByUser'] as bool? ?? false,
      isHidden: json['isHidden'] as bool? ?? false,
      colorIndex: (json['colorIndex'] as num?)?.toInt() ??
          defaultColorIndexForName(name),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'teacher': teacher,
        'dayOfWeek': dayOfWeek,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'weeks': weeks,
        'weeksText': weeksText,
        'location': location,
        'courseCode': courseCode,
        'credits': credits,
        'courseType': courseType,
        'note': note,
        'source': source == CourseSource.manual ? 'manual' : 'synced',
        'isEditedByUser': isEditedByUser,
        'isHidden': isHidden,
        'colorIndex': colorIndex,
      };

  static String formatWeeksLabel(List<int> weeks) {
    if (weeks.isEmpty) return '';
    final sorted = [...weeks]..sort();
    final ranges = <String>[];
    var start = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i] == prev + 1) {
        prev = sorted[i];
      } else {
        ranges.add(start == prev ? '$start' : '$start-$prev');
        start = sorted[i];
        prev = sorted[i];
      }
    }
    ranges.add(start == prev ? '$start' : '$start-$prev');
    return '${ranges.join(",")}周';
  }
}

class UnslottedCourse {
  final String name;
  final String courseCode;
  final String teacher;
  final String credits;
  final String timeLocation;

  const UnslottedCourse({
    required this.name,
    this.courseCode = '',
    this.teacher = '',
    this.credits = '',
    this.timeLocation = '',
  });

  factory UnslottedCourse.fromJson(Map<String, dynamic> json) {
    return UnslottedCourse(
      name: (json['name'] as String? ?? '').trim(),
      courseCode: (json['courseCode'] as String? ?? '').trim(),
      teacher: (json['teacher'] as String? ?? '').trim(),
      credits: (json['credits'] as String? ?? '').trim(),
      timeLocation: (json['timeLocation'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'courseCode': courseCode,
        'teacher': teacher,
        'credits': credits,
        'timeLocation': timeLocation,
      };
}
