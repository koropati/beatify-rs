import 'dart:typed_data';

/// Captcha gambar untuk login: [id] dikirim bersama jawaban, [image] berupa PNG.
class CaptchaEntity {
  final String id;
  final Uint8List image;

  const CaptchaEntity({required this.id, required this.image});

  /// Dari respons `GET /api/auth/captcha` (`image` berupa data URI PNG).
  factory CaptchaEntity.fromJson(Map<String, dynamic> json) => CaptchaEntity(
    id: json['captcha_id'],
    image: UriData.parse(json['image']).contentAsBytes(),
  );
}
