import 'dart:convert';

class DoctorDirectoryEntry {
  final String id;
  final String fullName;
  final String? specialization;
  final String? qualification;
  final int? yearsExperience;
  final String? hospitalOrClinic;
  final String? clinicType;
  final String? city;
  final String? district;
  final String? state;
  final String? pinCode;
  final List<String> languages;
  final String? photoUrl;
  final bool profileApproved;

  const DoctorDirectoryEntry({
    required this.id,
    required this.fullName,
    this.specialization,
    this.qualification,
    this.yearsExperience,
    this.hospitalOrClinic,
    this.clinicType,
    this.city,
    this.district,
    this.state,
    this.pinCode,
    this.languages = const [],
    this.photoUrl,
    this.profileApproved = false,
  });

  static List<String> _strings(dynamic value) {
    if (value is List) {
      return value.map((item) => item.toString()).toList();
    }
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) {
          return decoded.map((item) => item.toString()).toList();
        }
      } catch (_) {
        return value
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
      }
    }
    return const [];
  }

  factory DoctorDirectoryEntry.fromJson(Map<String, dynamic> json) {
    return DoctorDirectoryEntry(
      id: json['id'].toString(),
      fullName: json['full_name'].toString(),
      specialization: json['specialization']?.toString(),
      qualification: json['qualification']?.toString(),
      yearsExperience: (json['years_experience'] as num?)?.toInt(),
      hospitalOrClinic: json['hospital_or_clinic']?.toString(),
      clinicType: json['clinic_type']?.toString(),
      city: json['city']?.toString(),
      district: json['district']?.toString(),
      state: json['state']?.toString(),
      pinCode: json['pin_code']?.toString(),
      languages: _strings(json['languages_spoken']),
      photoUrl: json['photo_url']?.toString(),
      profileApproved: json['profile_approved'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'specialization': specialization,
        'qualification': qualification,
        'years_experience': yearsExperience,
        'hospital_or_clinic': hospitalOrClinic,
        'clinic_type': clinicType,
        'city': city,
        'district': district,
        'state': state,
        'pin_code': pinCode,
        'languages_spoken': languages,
        'photo_url': photoUrl,
        'profile_approved': profileApproved,
      };

  String get displayName => specialization == null || specialization!.isEmpty
      ? fullName
      : '$fullName ($specialization)';
}
