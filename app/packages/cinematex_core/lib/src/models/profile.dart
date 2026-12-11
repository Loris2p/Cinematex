/// Household viewer profile stored in the `profiles` collection.
final class Profile {
  const Profile({
    this.id,
    required this.name,
    required this.avatarUrl,
    required this.isKid,
    this.preferredAudioLang,
    this.preferredSubtitleLang,
  });

  /// Firestore document ID (extracted from document `name`, never stored in `fields`).
  final String? id;

  /// Display name of the profile.
  final String name;

  /// Avatar URL or identifier.
  final String avatarUrl;

  /// Whether this profile is a kid profile.
  final bool isKid;

  /// Preferred audio ISO language code (e.g. `"fr"`, `"en"`).
  final String? preferredAudioLang;

  /// Preferred subtitle ISO language code (e.g. `"fr"`, `"none"`).
  final String? preferredSubtitleLang;

  Profile copyWith({
    String? id,
    String? name,
    String? avatarUrl,
    bool? isKid,
    String? preferredAudioLang,
    String? preferredSubtitleLang,
  }) {
    return Profile(
      id: id ?? this.id,
      name: name ?? this.name,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isKid: isKid ?? this.isKid,
      preferredAudioLang: preferredAudioLang ?? this.preferredAudioLang,
      preferredSubtitleLang:
          preferredSubtitleLang ?? this.preferredSubtitleLang,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Profile &&
            other.id == id &&
            other.name == name &&
            other.avatarUrl == avatarUrl &&
            other.isKid == isKid &&
            other.preferredAudioLang == preferredAudioLang &&
            other.preferredSubtitleLang == preferredSubtitleLang);
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    avatarUrl,
    isKid,
    preferredAudioLang,
    preferredSubtitleLang,
  );

  @override
  String toString() => 'Profile(id: $id, name: $name, isKid: $isKid)';
}
