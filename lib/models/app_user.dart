class AppUser {
  final String uid;
  final String? name;
  final String? email;
  final String? photoUrl;
  final DateTime? createdAt;

  const AppUser({
    required this.uid,
    this.name,
    this.email,
    this.photoUrl,
    this.createdAt,
  });

  factory AppUser.fromMap(String uid, Map<String, dynamic> data) {
    final created = data['createdAt'];
    return AppUser(
      uid: uid,
      name: data['name'] as String?,
      email: data['email'] as String?,
      photoUrl: data['photoUrl'] as String?,
      createdAt: created is DateTime ? created : null,
    );
  }
}
