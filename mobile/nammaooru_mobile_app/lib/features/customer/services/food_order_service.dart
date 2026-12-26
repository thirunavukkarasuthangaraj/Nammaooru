import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/config/env_config.dart';
import '../../../core/storage/secure_storage.dart';
import '../models/food_order_models.dart';

/// The only place the bulk food ordering screen talks to the backend.
///
///   GET  /customer/shops/{shopId}/food-menu   -> { data: FoodMenu }
///        One config drives the whole screen: packs, function menus, single
///        dishes, extras, head-count price steps and notice hours.
///   POST /customer/food-orders                -> { data: { reference, total } }
///
/// The JSON shapes are in food_order_models.dart, and FoodDtos.java on the server.
class FoodOrderService {
  static const String _baseUrl = EnvConfig.fullApiUrl;

  /// Throws when the menu cannot be loaded. A shop that does not take food
  /// orders is not an error: it returns a menu with `enabled` false.
  Future<FoodMenu> getMenu(int shopId) async {
    final url = Uri.parse('$_baseUrl/customer/shops/$shopId/food-menu');
    final response = await http.get(url).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('Could not load the menu (${response.statusCode})');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    final data = body is Map<String, dynamic> ? body['data'] : null;
    if (data is! Map<String, dynamic>) {
      throw Exception('Could not read the menu');
    }
    return FoodMenu.fromJson(data);
  }

  Future<FoodOrderResult> placeOrder(FoodOrderRequest request) async {
    try {
      final token = await SecureStorage.getAuthToken();
      final response = await http
          .post(
            Uri.parse('$_baseUrl/customer/food-orders'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(request.toJson()),
          )
          .timeout(const Duration(seconds: 20));

      final body = response.bodyBytes.isNotEmpty
          ? jsonDecode(utf8.decode(response.bodyBytes))
          : null;
      final map = body is Map<String, dynamic> ? body : <String, dynamic>{};

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = map['data'];
        return FoodOrderResult(
          success: true,
          message: map['message']?.toString() ?? 'Order request sent',
          reference: data is Map ? data['reference']?.toString() : null,
        );
      }
      return FoodOrderResult(
        success: false,
        message: map['message']?.toString() ??
            'Could not send the order. Please try again.',
      );
    } catch (_) {
      return const FoodOrderResult(
        success: false,
        message: 'Could not reach the server. Check your internet and retry.',
      );
    }
  }
}
