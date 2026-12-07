import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/env_config.dart';
import '../storage/secure_storage.dart';

/// Records who looked at a post, so its owner can see them under My Posts:
///  - [log] when someone taps Call / WhatsApp (they saw the phone number)
///  - [logPostView] when someone opens the post
/// Fire-and-forget: call without awaiting so it never blocks the UI.
class ContactViewService {
  static final ContactViewService _instance = ContactViewService._internal();
  factory ContactViewService() => _instance;
  ContactViewService._internal();

  /// Call this when user taps the call/show-number button on any post.
  /// [postType] — e.g. MARKETPLACE, LABOUR, JOBS, RENTAL, WOMENS_CORNER, FARMER, TRAVEL, PARCEL
  /// [postId] — the post's numeric ID
  /// [postTitle] — title of the post (for display in history)
  /// [sellerPhone] — the phone number that was revealed
  /// [ownerUserId] — user ID of the post owner (the server resolves it itself when it can)
  static Future<void> log({
    required String postType,
    required dynamic postId,
    required String postTitle,
    required String sellerPhone,
    int? ownerUserId,
  }) =>
      _send(
        postType: postType,
        postId: postId,
        postTitle: postTitle,
        sellerPhone: sellerPhone,
        ownerUserId: ownerUserId,
      );

  /// Call this once when a post's detail screen opens. The server ignores the owner
  /// viewing their own post and repeat opens by the same person within a day.
  static Future<void> logPostView({
    required String postType,
    required dynamic postId,
    String postTitle = '',
  }) =>
      _send(postType: postType, postId: postId, postTitle: postTitle, viewType: 'VIEW');

  static Future<void> _send({
    required String postType,
    required dynamic postId,
    required String postTitle,
    String? sellerPhone,
    int? ownerUserId,
    String? viewType,
  }) async {
    try {
      final id = int.tryParse(postId.toString()) ?? 0;
      if (id <= 0) return;

      final token = await SecureStorage.getAuthToken();
      if (token == null) return; // Not logged in — skip

      final uri = Uri.parse('${EnvConfig.baseUrl}/api/contact-views');
      await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode({
          'postType': postType,
          'postId': id,
          'postTitle': postTitle,
          if (sellerPhone != null) 'sellerPhone': sellerPhone,
          if (ownerUserId != null) 'ownerUserId': ownerUserId,
          if (viewType != null) 'viewType': viewType,
        }),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Silent fail — logging should never block the call action
    }
  }
}
