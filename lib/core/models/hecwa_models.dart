import 'dart:convert';

/// Represents a family member profile under `users/{uid}/profiles/{profileId}`.
class FamilyProfile {
  const FamilyProfile({
    required this.id,
    required this.name,
    required this.relation,
    required this.age,
    required this.gender,
    required this.preferredLanguage,
    this.allergies = const [],
    this.conditions = const [],
    this.dietGuide,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String name;
  final String relation;
  final int age;
  final String gender;
  final String preferredLanguage;
  final List<String> allergies;
  final List<String> conditions;
  final Map<String, dynamic>? dietGuide;
  final int updatedAt;
  final bool isSynced;

  FamilyProfile copyWith({
    String? id,
    String? name,
    String? relation,
    int? age,
    String? gender,
    String? preferredLanguage,
    List<String>? allergies,
    List<String>? conditions,
    Map<String, dynamic>? dietGuide,
    int? updatedAt,
    bool? isSynced,
  }) {
    return FamilyProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      relation: relation ?? this.relation,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      allergies: allergies ?? this.allergies,
      conditions: conditions ?? this.conditions,
      dietGuide: dietGuide ?? this.dietGuide,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'name': name,
    'relation': relation,
    'age': age,
    'gender': gender,
    'preferredLanguage': preferredLanguage,
    'allergies': allergies,
    'conditions': conditions,
    if (dietGuide != null) 'dietGuide': dietGuide,
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory FamilyProfile.fromFirestore(String id, Map<String, dynamic> data) {
    return FamilyProfile(
      id: id,
      name: (data['name'] ?? 'Family Member').toString(),
      relation: (data['relation'] ?? 'Self').toString(),
      age: (data['age'] is num) ? (data['age'] as num).toInt() : 30,
      gender: (data['gender'] ?? 'Unspecified').toString(),
      preferredLanguage: (data['preferredLanguage'] ?? 'ur').toString(),
      allergies: _stringList(data['allergies']),
      conditions: _stringList(data['conditions']),
      dietGuide: data['dietGuide'] is Map
          ? Map<String, dynamic>.from(data['dietGuide'] as Map)
          : null,
      updatedAt: _intTimestamp(data['updatedAt']),
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'name': name,
    'relation': relation,
    'age': age,
    'gender': gender,
    'preferred_language': preferredLanguage,
    'allergies_json': jsonEncode(allergies),
    'conditions_json': jsonEncode(conditions),
    'diet_guide_json': dietGuide == null ? null : jsonEncode(dietGuide),
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory FamilyProfile.fromSqliteMap(Map<String, Object?> map) {
    final dietRaw = map['diet_guide_json'] as String?;
    return FamilyProfile(
      id: map['id']! as String,
      name: map['name']! as String,
      relation: (map['relation'] as String?) ?? 'Self',
      age: (map['age'] as int?) ?? 30,
      gender: (map['gender'] as String?) ?? 'Unspecified',
      preferredLanguage: (map['preferred_language'] as String?) ?? 'ur',
      allergies: _decodeStringList(map['allergies_json'] as String?),
      conditions: _decodeStringList(map['conditions_json'] as String?),
      dietGuide: dietRaw != null && dietRaw.isNotEmpty
          ? Map<String, dynamic>.from(jsonDecode(dietRaw) as Map)
          : null,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Seeded Pakistani medicine catalog record (`medicines/{medicineId}`).
class MedicineCatalogItem {
  const MedicineCatalogItem({
    required this.id,
    required this.brand,
    required this.salt,
    required this.strength,
    required this.form,
    required this.manufacturer,
    required this.drapRegNo,
    required this.officialPricePkr,
    this.packSize = '',
    this.category = '',
    this.allergyGroup = '',
    this.foodTiming = 'anytime',
    this.purposeEn = '',
  });

  final String id;
  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String manufacturer;
  final String drapRegNo;
  final int officialPricePkr;
  final String packSize;
  final String category;
  final String allergyGroup;
  final String foodTiming;
  final String purposeEn;

  factory MedicineCatalogItem.fromJson(Map<String, dynamic> json) {
    return MedicineCatalogItem(
      id: json['id'].toString(),
      brand: json['brand'].toString(),
      salt: json['salt'].toString(),
      strength: json['strength'].toString(),
      form: json['form'].toString(),
      manufacturer: json['manufacturer'].toString(),
      drapRegNo: json['drapRegNo'].toString(),
      officialPricePkr: (json['officialPricePkr'] as num).toInt(),
      packSize: (json['packSize'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      allergyGroup: (json['allergyGroup'] ?? '').toString(),
      foodTiming: (json['foodTiming'] ?? 'anytime').toString(),
      purposeEn: (json['purposeEn'] ?? '').toString(),
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'manufacturer': manufacturer,
    'drap_reg_no': drapRegNo,
    'official_price_pkr': officialPricePkr,
    'pack_size': packSize,
    'category': category,
    'allergy_group': allergyGroup,
    'food_timing': foodTiming,
    'purpose_en': purposeEn,
  };

  factory MedicineCatalogItem.fromSqliteMap(Map<String, Object?> map) {
    return MedicineCatalogItem(
      id: map['id']! as String,
      brand: map['brand']! as String,
      salt: map['salt']! as String,
      strength: map['strength']! as String,
      form: map['form']! as String,
      manufacturer: (map['manufacturer'] as String?) ?? '',
      drapRegNo: (map['drap_reg_no'] as String?) ?? '',
      officialPricePkr: (map['official_price_pkr'] as int?) ?? 0,
      packSize: (map['pack_size'] as String?) ?? '',
      category: (map['category'] as String?) ?? '',
      allergyGroup: (map['allergy_group'] as String?) ?? '',
      foodTiming: (map['food_timing'] as String?) ?? 'anytime',
      purposeEn: (map['purpose_en'] as String?) ?? '',
    );
  }
}

/// Curated drug-salt interaction pair (`interactions/{pairId}`).
class DrugInteractionPair {
  const DrugInteractionPair({
    required this.id,
    required this.saltA,
    required this.saltB,
    required this.severity,
    required this.note,
  });

  final String id;
  final String saltA;
  final String saltB;
  final String severity;
  final String note;

  factory DrugInteractionPair.fromJson(Map<String, dynamic> json) {
    return DrugInteractionPair(
      id: json['id'].toString(),
      saltA: json['saltA'].toString(),
      saltB: json['saltB'].toString(),
      severity: json['severity'].toString(),
      note: json['note'].toString(),
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'salt_a': saltA,
    'salt_b': saltB,
    'severity': severity,
    'note': note,
  };

  factory DrugInteractionPair.fromSqliteMap(Map<String, Object?> map) {
    return DrugInteractionPair(
      id: map['id']! as String,
      saltA: map['salt_a']! as String,
      saltB: map['salt_b']! as String,
      severity: map['severity']! as String,
      note: map['note']! as String,
    );
  }
}

/// Active or past medication record (`profiles/{profileId}/medications/{medId}`).
class MedicationRecord {
  const MedicationRecord({
    required this.id,
    required this.profileId,
    required this.brand,
    required this.salt,
    required this.strength,
    required this.form,
    required this.doseCode,
    required this.times,
    required this.withFood,
    required this.startDate,
    this.endDate,
    this.stock = 30,
    this.active = true,
    this.estimatedPkrSavings = 0,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String profileId;
  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String doseCode;
  final List<String> times;
  final String withFood;
  final int startDate;
  final int? endDate;
  final int stock;
  final bool active;
  final int estimatedPkrSavings;
  final int updatedAt;
  final bool isSynced;

  MedicationRecord copyWith({
    String? brand,
    String? salt,
    String? strength,
    String? form,
    String? doseCode,
    List<String>? times,
    String? withFood,
    int? startDate,
    int? endDate,
    int? stock,
    bool? active,
    int? estimatedPkrSavings,
    int? updatedAt,
    bool? isSynced,
  }) {
    return MedicationRecord(
      id: id,
      profileId: profileId,
      brand: brand ?? this.brand,
      salt: salt ?? this.salt,
      strength: strength ?? this.strength,
      form: form ?? this.form,
      doseCode: doseCode ?? this.doseCode,
      times: times ?? this.times,
      withFood: withFood ?? this.withFood,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      stock: stock ?? this.stock,
      active: active ?? this.active,
      estimatedPkrSavings: estimatedPkrSavings ?? this.estimatedPkrSavings,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'profileId': profileId,
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'doseCode': doseCode,
    'times': times,
    'withFood': withFood != 'before_food',
    'startDate': _toIsoDate(startDate),
    if (endDate != null) 'endDate': _toIsoDate(endDate!),
    'stock': stock,
    'active': active,
    'notes': 'food:$withFood;pkrSavings:$estimatedPkrSavings',
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory MedicationRecord.fromFirestore(
    String id,
    String profileId,
    Map<String, dynamic> data,
  ) {
    final notes = (data['notes'] ?? '').toString();
    var foodTiming = data['withFood'] == false ? 'before_food' : 'after_food';
    var parsedSavings = 0;
    for (final part in notes.split(';')) {
      if (part.startsWith('food:')) {
        foodTiming = part.substring(5);
      } else if (part.startsWith('pkrSavings:')) {
        parsedSavings = int.tryParse(part.substring(11)) ?? 0;
      }
    }
    return MedicationRecord(
      id: id,
      profileId: profileId,
      brand: (data['brand'] ?? '').toString(),
      salt: (data['salt'] ?? '').toString(),
      strength: (data['strength'] ?? '').toString(),
      form: (data['form'] ?? 'Tablet').toString(),
      doseCode: (data['doseCode'] ?? 'OD').toString(),
      times: _stringList(data['times']),
      withFood: foodTiming,
      startDate: _intTimestamp(data['startDate']),
      endDate: data['endDate'] == null ? null : _intTimestamp(data['endDate']),
      stock: (data['stock'] is num) ? (data['stock'] as num).toInt() : 30,
      active: data['active'] != false,
      estimatedPkrSavings: parsedSavings,
      updatedAt: _intTimestamp(data['updatedAt']),
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'brand': brand,
    'salt': salt,
    'strength': strength,
    'form': form,
    'dose_code': doseCode,
    'times_json': jsonEncode(times),
    'with_food': withFood,
    'start_date': startDate,
    'end_date': endDate,
    'stock': stock,
    'active': active ? 1 : 0,
    'estimated_pkr_savings': estimatedPkrSavings,
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory MedicationRecord.fromSqliteMap(Map<String, Object?> map) {
    return MedicationRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      brand: map['brand']! as String,
      salt: map['salt']! as String,
      strength: (map['strength'] as String?) ?? '',
      form: (map['form'] as String?) ?? 'Tablet',
      doseCode: (map['dose_code'] as String?) ?? 'OD',
      times: _decodeStringList(map['times_json'] as String?),
      withFood: (map['with_food'] as String?) ?? 'after_food',
      startDate: (map['start_date'] as int?) ?? 0,
      endDate: map['end_date'] as int?,
      stock: (map['stock'] as int?) ?? 30,
      active: (map['active'] as int? ?? 1) == 1,
      estimatedPkrSavings: (map['estimated_pkr_savings'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Dose log entry (`profiles/{profileId}/doseLogs/{logId}`).
class DoseLogRecord {
  const DoseLogRecord({
    required this.id,
    required this.profileId,
    required this.medId,
    required this.scheduledAt,
    required this.status,
    this.takenAt,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String profileId;
  final String medId;
  final int scheduledAt;
  final String status; // taken | missed | skipped
  final int? takenAt;
  final int updatedAt;
  final bool isSynced;

  DoseLogRecord copyWith({
    String? status,
    int? takenAt,
    int? updatedAt,
    bool? isSynced,
  }) {
    return DoseLogRecord(
      id: id,
      profileId: profileId,
      medId: medId,
      scheduledAt: scheduledAt,
      status: status ?? this.status,
      takenAt: takenAt ?? this.takenAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'profileId': profileId,
    'medId': medId,
    'scheduledAt': _toIsoDate(scheduledAt),
    'status': status,
    if (takenAt != null) 'takenAt': _toIsoDate(takenAt!),
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory DoseLogRecord.fromFirestore(
    String id,
    String profileId,
    Map<String, dynamic> data,
  ) {
    return DoseLogRecord(
      id: id,
      profileId: profileId,
      medId: (data['medId'] ?? '').toString(),
      scheduledAt: _intTimestamp(data['scheduledAt']),
      status: (data['status'] ?? 'taken').toString(),
      takenAt: data['takenAt'] == null ? null : _intTimestamp(data['takenAt']),
      updatedAt: _intTimestamp(data['updatedAt']),
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'med_id': medId,
    'scheduled_at': scheduledAt,
    'status': status,
    'taken_at': takenAt,
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory DoseLogRecord.fromSqliteMap(Map<String, Object?> map) {
    return DoseLogRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      medId: map['med_id']! as String,
      scheduledAt: (map['scheduled_at'] as int?) ?? 0,
      status: (map['status'] as String?) ?? 'taken',
      takenAt: map['taken_at'] as int?,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Vital reading record (`profiles/{profileId}/vitals/{vitalId}`).
class VitalRecord {
  const VitalRecord({
    required this.id,
    required this.profileId,
    required this.type,
    required this.value,
    this.secondaryValue,
    required this.unit,
    required this.source,
    this.note = '',
    required this.takenAt,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String profileId;
  final String type; // bp | sugar | hba1c | cholesterol
  final double value;
  final double? secondaryValue; // diastolic for bp
  final String unit;
  final String source; // photo | chat | lab | manual
  final String note;
  final int takenAt;
  final int updatedAt;
  final bool isSynced;

  VitalRecord copyWith({bool? isSynced, int? updatedAt}) {
    return VitalRecord(
      id: id,
      profileId: profileId,
      type: type,
      value: value,
      secondaryValue: secondaryValue,
      unit: unit,
      source: source,
      note: note,
      takenAt: takenAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'profileId': profileId,
    'type': type,
    'value': value,
    if (secondaryValue != null) 'secondaryValue': secondaryValue,
    'unit': unit,
    'source': source,
    'note': note,
    'takenAt': _toIsoDate(takenAt),
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory VitalRecord.fromFirestore(
    String id,
    String profileId,
    Map<String, dynamic> data,
  ) {
    return VitalRecord(
      id: id,
      profileId: profileId,
      type: (data['type'] ?? 'sugar').toString(),
      value: (data['value'] is num) ? (data['value'] as num).toDouble() : 0,
      secondaryValue: (data['secondaryValue'] is num)
          ? (data['secondaryValue'] as num).toDouble()
          : null,
      unit: (data['unit'] ?? 'mg/dL').toString(),
      source: (data['source'] ?? 'manual').toString(),
      note: (data['note'] ?? '').toString(),
      takenAt: _intTimestamp(data['takenAt']),
      updatedAt: _intTimestamp(data['updatedAt']),
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'type': type,
    'value': value,
    'secondary_value': secondaryValue,
    'unit': unit,
    'source': source,
    'note': note,
    'taken_at': takenAt,
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory VitalRecord.fromSqliteMap(Map<String, Object?> map) {
    return VitalRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      type: (map['type'] as String?) ?? 'sugar',
      value: (map['value'] as num?)?.toDouble() ?? 0,
      secondaryValue: (map['secondary_value'] as num?)?.toDouble(),
      unit: (map['unit'] as String?) ?? 'mg/dL',
      source: (map['source'] as String?) ?? 'manual',
      note: (map['note'] as String?) ?? '',
      takenAt: (map['taken_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Prescription or lab report scan record (`profiles/{profileId}/scans/{scanId}`).
class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.profileId,
    required this.type,
    this.imageUrl = '',
    required this.extracted,
    required this.summaryLocalized,
    required this.summaryEn,
    required this.safety,
    this.trace = const [],
    required this.createdAt,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String profileId;
  final String type; // prescription | lab | medicine_box
  final String imageUrl;
  final Map<String, dynamic> extracted;
  final String summaryLocalized;
  final String summaryEn;
  final Map<String, dynamic> safety;
  final List<Map<String, dynamic>> trace;
  final int createdAt;
  final int updatedAt;
  final bool isSynced;

  ScanRecord copyWith({bool? isSynced, int? updatedAt}) {
    return ScanRecord(
      id: id,
      profileId: profileId,
      type: type,
      imageUrl: imageUrl,
      extracted: extracted,
      summaryLocalized: summaryLocalized,
      summaryEn: summaryEn,
      safety: safety,
      trace: trace,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'profileId': profileId,
    'type': type,
    'imageUrl': imageUrl,
    'extracted': extracted,
    'summaryLocalized': summaryLocalized,
    'summaryEn': summaryEn,
    'safety': safety,
    'trace': trace,
    'createdAt': _toIsoDate(createdAt),
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory ScanRecord.fromFirestore(
    String id,
    String profileId,
    Map<String, dynamic> data,
  ) {
    final rawTrace = data['trace'];
    return ScanRecord(
      id: id,
      profileId: profileId,
      type: (data['type'] ?? 'prescription').toString(),
      imageUrl: (data['imageUrl'] ?? '').toString(),
      extracted: data['extracted'] is Map
          ? Map<String, dynamic>.from(data['extracted'] as Map)
          : const {},
      summaryLocalized: (data['summaryLocalized'] ?? '').toString(),
      summaryEn: (data['summaryEn'] ?? '').toString(),
      safety: data['safety'] is Map
          ? Map<String, dynamic>.from(data['safety'] as Map)
          : const {},
      trace: rawTrace is List
          ? rawTrace
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : const [],
      createdAt: _intTimestamp(data['createdAt']),
      updatedAt: _intTimestamp(data['updatedAt']),
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'type': type,
    'image_url': imageUrl,
    'extracted_json': jsonEncode(extracted),
    'summary_localized': summaryLocalized,
    'summary_en': summaryEn,
    'safety_json': jsonEncode(safety),
    'trace_json': jsonEncode(trace),
    'created_at': createdAt,
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory ScanRecord.fromSqliteMap(Map<String, Object?> map) {
    final traceDecoded = jsonDecode((map['trace_json'] as String?) ?? '[]');
    return ScanRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      type: (map['type'] as String?) ?? 'prescription',
      imageUrl: (map['image_url'] as String?) ?? '',
      extracted: Map<String, dynamic>.from(
        jsonDecode((map['extracted_json'] as String?) ?? '{}') as Map,
      ),
      summaryLocalized: (map['summary_localized'] as String?) ?? '',
      summaryEn: (map['summary_en'] as String?) ?? '',
      safety: Map<String, dynamic>.from(
        jsonDecode((map['safety_json'] as String?) ?? '{}') as Map,
      ),
      trace: traceDecoded is List
          ? traceDecoded
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : const [],
      createdAt: (map['created_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Intelligent structured health memory extracted from natural AI conversations
/// (`users/{uid}/profiles/{profileId}/memories/{memoryId}` + SQLite `health_memories`).
class HealthMemoryRecord {
  const HealthMemoryRecord({
    required this.id,
    required this.profileId,
    required this.category,
    required this.topic,
    required this.summary,
    this.status = 'active',
    required this.recordedDate,
    this.isSensitive = false,
    this.userConfirmed = true,
    required this.createdAt,
    required this.updatedAt,
    this.isSynced = false,
  });

  final String id;
  final String profileId;
  final String category; // symptom | profile_update | condition | allergy | preference | note
  final String topic;
  final String summary;
  final String status; // active | improved | resolved | updated
  final String recordedDate; // YYYY-MM-DD
  final bool isSensitive;
  final bool userConfirmed;
  final int createdAt;
  final int updatedAt;
  final bool isSynced;

  HealthMemoryRecord copyWith({
    String? summary,
    String? status,
    String? recordedDate,
    bool? isSensitive,
    bool? userConfirmed,
    int? updatedAt,
    bool? isSynced,
  }) {
    return HealthMemoryRecord(
      id: id,
      profileId: profileId,
      category: category,
      topic: topic,
      summary: summary ?? this.summary,
      status: status ?? this.status,
      recordedDate: recordedDate ?? this.recordedDate,
      isSensitive: isSensitive ?? this.isSensitive,
      userConfirmed: userConfirmed ?? this.userConfirmed,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'id': id,
    'profileId': profileId,
    'category': category,
    'topic': topic,
    'summary': summary,
    'status': status,
    'recordedDate': recordedDate,
    'isSensitive': isSensitive,
    'userConfirmed': userConfirmed,
    'createdAt': _toIsoDate(createdAt),
    'updatedAt': _toIsoDate(updatedAt),
  };

  factory HealthMemoryRecord.fromFirestore(
    String id,
    String profileId,
    Map<String, dynamic> data,
  ) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final created = data['createdAt'] != null
        ? _intTimestamp(data['createdAt'])
        : now;
    return HealthMemoryRecord(
      id: id,
      profileId: profileId,
      category: (data['category'] ?? 'note').toString(),
      topic: (data['topic'] ?? 'health').toString(),
      summary: (data['summary'] ?? '').toString(),
      status: (data['status'] ?? 'active').toString(),
      recordedDate:
          (data['recordedDate'] ??
                  DateTime.fromMillisecondsSinceEpoch(
                    created,
                  ).toIso8601String().substring(0, 10))
              .toString(),
      isSensitive: data['isSensitive'] == true,
      userConfirmed: data['userConfirmed'] != false,
      createdAt: created,
      updatedAt: data['updatedAt'] != null
          ? _intTimestamp(data['updatedAt'])
          : created,
      isSynced: true,
    );
  }

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'category': category,
    'topic': topic,
    'summary': summary,
    'status': status,
    'recorded_date': recordedDate,
    'is_sensitive': isSensitive ? 1 : 0,
    'user_confirmed': userConfirmed ? 1 : 0,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'is_synced': isSynced ? 1 : 0,
  };

  factory HealthMemoryRecord.fromSqliteMap(Map<String, Object?> map) {
    return HealthMemoryRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      category: (map['category'] as String?) ?? 'note',
      topic: (map['topic'] as String?) ?? 'health',
      summary: (map['summary'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'active',
      recordedDate: (map['recorded_date'] as String?) ?? '',
      isSensitive: (map['is_sensitive'] as int? ?? 0) == 1,
      userConfirmed: (map['user_confirmed'] as int? ?? 1) == 1,
      createdAt: (map['created_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
      isSynced: (map['is_synced'] as int? ?? 0) == 1,
    );
  }
}

/// Local SQLite index of saved AI conversation titles for instant ChatGPT-style
/// Drawer rendering offline while full messages sync online via Cloud Firestore.
class LocalChatThreadRecord {
  const LocalChatThreadRecord({
    required this.id,
    required this.profileId,
    required this.title,
    this.preview = '',
    this.messageCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String profileId;
  final String title;
  final String preview;
  final int messageCount;
  final int createdAt;
  final int updatedAt;

  Map<String, Object?> toSqliteMap() => {
    'id': id,
    'profile_id': profileId,
    'title': title,
    'preview': preview,
    'message_count': messageCount,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  factory LocalChatThreadRecord.fromSqliteMap(Map<String, Object?> map) {
    return LocalChatThreadRecord(
      id: map['id']! as String,
      profileId: map['profile_id']! as String,
      title: (map['title'] as String?) ?? 'Health chat',
      preview: (map['preview'] as String?) ?? '',
      messageCount: (map['message_count'] as int?) ?? 0,
      createdAt: (map['created_at'] as int?) ?? 0,
      updatedAt: (map['updated_at'] as int?) ?? 0,
    );
  }
}

List<String> _stringList(dynamic raw) {
  if (raw is List) {
    return raw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
  }
  return const [];
}

List<String> _decodeStringList(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    return _stringList(decoded);
  } catch (_) {
    return const [];
  }
}

String _toIsoDate(int millis) {
  return DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
      .toIso8601String();
}

int _intTimestamp(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed.millisecondsSinceEpoch;
  }
  try {
    // Support Firestore Timestamp via dynamic duck-typing without coupling core model to cloud_firestore.
    final millis = (raw as dynamic).millisecondsSinceEpoch;
    if (millis is int) return millis;
  } catch (_) {}
  return DateTime.now().millisecondsSinceEpoch;
}
