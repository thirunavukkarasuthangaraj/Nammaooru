package com.shopmanagement.controller;

import com.shopmanagement.common.dto.ApiResponse;
import com.shopmanagement.common.util.ResponseUtil;
import com.shopmanagement.dto.food.FoodDtos.Menu;
import com.shopmanagement.dto.food.FoodDtos.OrderView;
import com.shopmanagement.dto.food.FoodDtos.PlaceOrderRequest;
import com.shopmanagement.dto.food.FoodDtos.SaveMenuRequest;
import com.shopmanagement.dto.food.FoodDtos.StatusUpdate;
import com.shopmanagement.service.FoodOrderingService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Bulk food ordering: packs for a small group and per-guest menus for a function.
 *
 * Two audiences, two path families:
 *   /api/customer/...   the customer app. These paths are open in SecurityConfig, so the
 *                       menu loads before login; placing an order still needs a login,
 *                       which the service checks itself.
 *   /api/food-menu/..., /api/food-orders/...   the shop and admins. Login is required by
 *                       SecurityConfig, and the service checks the caller owns the shop.
 */
@RestController
@RequiredArgsConstructor
@Slf4j
public class FoodOrderingController {

    private final FoodOrderingService foodOrderingService;

    // ------------------------------------------------------------------- customer app

    @GetMapping("/api/customer/shops/{shopId}/food-menu")
    public ResponseEntity<ApiResponse<Menu>> customerMenu(@PathVariable Long shopId) {
        return ResponseUtil.success(foodOrderingService.getCustomerMenu(shopId));
    }

    @PostMapping("/api/customer/food-orders")
    public ResponseEntity<ApiResponse<OrderView>> placeOrder(
            @RequestBody PlaceOrderRequest request, Authentication authentication) {
        OrderView order = foodOrderingService.placeOrder(request, authentication);
        // Only after the order is committed, so the shop is never told about one that
        // then failed to save.
        foodOrderingService.notifyShopOfNewOrder(order);
        return ResponseUtil.created(order, "Order request sent");
    }

    @GetMapping("/api/customer/food-orders/my")
    public ResponseEntity<ApiResponse<List<OrderView>>> myOrders(Authentication authentication) {
        return ResponseUtil.success(foodOrderingService.getMyOrders(authentication));
    }

    @PostMapping("/api/customer/food-orders/{orderId}/cancel")
    public ResponseEntity<ApiResponse<OrderView>> cancelMyOrder(
            @PathVariable Long orderId, Authentication authentication) {
        return ResponseUtil.success(
                foodOrderingService.cancelMyOrder(orderId, authentication), "Order cancelled");
    }

    // ---------------------------------------------------------------- shop and admins

    /** The menu as the shop edits it, returned even while food ordering is off. */
    @GetMapping("/api/food-menu/shop/{shopId}")
    public ResponseEntity<ApiResponse<Menu>> menuForManagement(
            @PathVariable Long shopId, Authentication authentication) {
        return ResponseUtil.success(
                foodOrderingService.getMenuForManagement(shopId, authentication));
    }

    /**
     * Save the whole menu: settings, every item and the head-count discount steps. Items
     * left out are switched off. This is how a shop's food menu data is created.
     */
    @PutMapping("/api/food-menu/shop/{shopId}")
    public ResponseEntity<ApiResponse<Menu>> saveMenu(
            @PathVariable Long shopId, @RequestBody SaveMenuRequest request,
            Authentication authentication) {
        return ResponseUtil.success(
                foodOrderingService.saveMenu(shopId, request, authentication), "Menu saved");
    }

    @GetMapping("/api/food-orders/shop/{shopId}")
    public ResponseEntity<ApiResponse<List<OrderView>>> shopOrders(
            @PathVariable Long shopId, Authentication authentication) {
        return ResponseUtil.success(foodOrderingService.getShopOrders(shopId, authentication));
    }

    /** Confirm, reject, cancel or complete an order. */
    @PutMapping("/api/food-orders/{orderId}/status")
    public ResponseEntity<ApiResponse<OrderView>> updateStatus(
            @PathVariable Long orderId, @RequestBody StatusUpdate update,
            Authentication authentication) {
        OrderView order = foodOrderingService.updateStatus(orderId, update, authentication);
        foodOrderingService.notifyCustomerOfStatus(
                order, foodOrderingService.usernameOf(orderId));
        return ResponseUtil.success(order, "Order updated");
    }

    // ------------------------------------------------------------------------ errors

    /** Something the caller can fix. The message is written to be shown as it is. */
    @ExceptionHandler(FoodOrderingService.Rejected.class)
    public ResponseEntity<ApiResponse<Object>> rejected(FoodOrderingService.Rejected e) {
        return ResponseUtil.badRequest(e.getMessage());
    }

    @ExceptionHandler(FoodOrderingService.Forbidden.class)
    public ResponseEntity<ApiResponse<Object>> forbidden(FoodOrderingService.Forbidden e) {
        return ResponseUtil.error(HttpStatus.FORBIDDEN, "4003", e.getMessage());
    }
}
