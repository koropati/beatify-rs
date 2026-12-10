/// A PDF book shared to the server, readable by everyone.
class PublicBookEntity {
  final int id;
  final String title;
  final String fileUrl;
  final int ownerId;
  final String ownerUsername;

  const PublicBookEntity({
    required this.id,
    required this.title,
    required this.fileUrl,
    required this.ownerId,
    required this.ownerUsername,
  });

  factory PublicBookEntity.fromJson(Map<String, dynamic> json) =>
      PublicBookEntity(
        id: json['id'] as int,
        title: json['title'] as String,
        fileUrl: json['file_url'] as String,
        ownerId: json['owner_id'] as int,
        ownerUsername: json['owner_username'] as String,
      );
}
