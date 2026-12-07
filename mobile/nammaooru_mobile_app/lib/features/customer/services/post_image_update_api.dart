import 'package:dio/dio.dart';

import '../../../core/api/api_client.dart';
import '../../../core/utils/logger.dart';

/// Shared multipart calls behind every module's "edit my post photos" action.
/// Each *_service.dart exposes a thin wrapper so screens keep one service import.
class PostImageUpdateApi {
  /// Multi-photo modules: `PUT <path>` with `keepImageUrls` (final order, may
  /// contain `NEW:<i>` tokens) and `images` (the new files, in token order).
  static Future<Map<String, dynamic>> updateImages(
    String path, {
    required List<String> keepImageUrls,
    required List<String> newImagePaths,
    String tag = 'POST',
  }) async {
    try {
      Logger.api('Updating post photos: $path keep=${keepImageUrls.length} new=${newImagePaths.length}');

      final formMap = <String, dynamic>{
        'keepImageUrls': keepImageUrls.join(','),
      };
      final files = <MultipartFile>[];
      for (final p in newImagePaths) {
        if (p.isEmpty) continue;
        final name = p.split(RegExp(r'[\\/]')).last;
        files.add(await MultipartFile.fromFile(p,
            filename: name.isNotEmpty ? name : 'image.jpg'));
      }
      if (files.isNotEmpty) formMap['images'] = files;

      final response = await ApiClient.put(path, data: FormData.fromMap(formMap));
      return {
        'success': true,
        'data': response.data?['data'],
        'message': response.data?['message'] ?? 'Photos updated',
      };
    } on DioException catch (e) {
      Logger.e('Failed to update post photos', tag, e);
      return {
        'success': false,
        'message': e.response?.data?['message'] ?? 'Failed to update photos',
      };
    } catch (e) {
      Logger.e('Failed to update post photos', tag, e);
      return {'success': false, 'message': 'Failed to update photos: $e'};
    }
  }

  /// Single-photo modules (marketplace): replace or remove the one photo.
  static Future<Map<String, dynamic>> updateSingleImage(
    String path, {
    String? newImagePath,
    bool removeExisting = false,
    String tag = 'POST',
  }) async {
    try {
      Logger.api('Updating post photo: $path replace=${newImagePath != null} remove=$removeExisting');

      final formMap = <String, dynamic>{
        'removeExisting': removeExisting.toString(),
      };
      if (newImagePath != null && newImagePath.isNotEmpty) {
        final name = newImagePath.split(RegExp(r'[\\/]')).last;
        formMap['image'] = await MultipartFile.fromFile(newImagePath,
            filename: name.isNotEmpty ? name : 'image.jpg');
      }

      final response = await ApiClient.put(path, data: FormData.fromMap(formMap));
      return {
        'success': true,
        'data': response.data?['data'],
        'message': response.data?['message'] ?? 'Photo updated',
      };
    } on DioException catch (e) {
      Logger.e('Failed to update post photo', tag, e);
      return {
        'success': false,
        'message': e.response?.data?['message'] ?? 'Failed to update photo',
      };
    } catch (e) {
      Logger.e('Failed to update post photo', tag, e);
      return {'success': false, 'message': 'Failed to update photo: $e'};
    }
  }
}
