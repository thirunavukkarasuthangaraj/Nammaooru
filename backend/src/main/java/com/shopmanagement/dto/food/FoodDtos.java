package com.shopmanagement.dto.food;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;

/**
 * Request and response shapes for bulk food ordering. The customer app reads and writes
 * exactly these field names (food_order_models.dart), so rename here and there together.
 */
public final class FoodDtos {

    private FoodDtos() {
    }

    // ------------------------------------------------------------------ menu (read)

    /** A ready pack: {@code price} is for the whole pack, which feeds {@code serves}. */
    public record Pack(Long id, String name, String nameTamil, String description,
                       String category, Integer serves, BigDecimal price, String emoji,
                       String imageUrl, List<String> items) {
    }

    /** A ready function menu, priced per guest. */
    public record Plan(Long id, String name, String nameTamil, String tagline,
                       BigDecimal pricePerHead, List<String> items, boolean popular,
                       String emoji, String imageUrl) {
    }

    /** A single dish or an extra, priced per guest. */
    public record PerHeadItem(Long id, String name, String nameTamil,
                              BigDecimal pricePerHead, String emoji, String imageUrl) {
    }

    public record Tier(Integer minGuests, BigDecimal percentOff) {
    }

    /** Everything the customer screen needs for one shop, in one call. */
    public record Menu(boolean enabled, List<Pack> packs, List<Plan> plans,
                       List<PerHeadItem> dishes, List<PerHeadItem> addOns,
                       List<Tier> priceTiers, int packNoticeHours, int functionNoticeHours,
                       int minFunctionGuests, int maxDaysAhead) {
    }

    // ------------------------------------------------------------------ menu (write)

    /**
     * One menu line as the shop saves it. {@code kind} is PACK, PLAN, DISH or ADDON.
     * {@code id} is null for a new line and set to change an existing one.
     */
    public record ItemInput(Long id, String kind, String name, String nameTamil,
                            String description, String category, Integer serves,
                            BigDecimal price, String emoji, String imageUrl,
                            List<String> items, Boolean popular, Integer displayOrder) {
    }

    /**
     * The whole menu, saved in one go. Lines left out of {@code items} are switched off,
     * so the list sent is the menu the customer sees.
     */
    public record SaveMenuRequest(Boolean enabled, Integer packNoticeHours,
                                  Integer functionNoticeHours, Integer minFunctionGuests,
                                  Integer maxDaysAhead, List<ItemInput> items,
                                  List<Tier> priceTiers) {
    }

    // ------------------------------------------------------------------ orders

    public record PackLine(Long packId, Integer quantity) {
    }

    /**
     * What the customer sends. PACK uses {@code packs}. FUNCTION uses {@code guests},
     * {@code addOnIds}, {@code eventType} and either {@code planId} or {@code dishIds}.
     * {@code estimatedTotal} is what the app showed; it is logged, never trusted.
     */
    public record PlaceOrderRequest(Long shopId, String mode, List<PackLine> packs,
                                    Long planId, List<Long> dishIds, Integer guests,
                                    List<Long> addOnIds, String eventType,
                                    LocalDateTime neededAt, String deliveryType,
                                    String address, String notes,
                                    BigDecimal estimatedTotal) {
    }

    public record OrderLine(String kind, String name, BigDecimal unitPrice,
                            Integer quantity, BigDecimal lineTotal) {
    }

    public record OrderView(Long id, String reference, Long shopId, String shopName,
                            String customerName, String customerPhone, String mode,
                            Integer guests, String eventType, LocalDateTime neededAt,
                            String deliveryType, String address, String notes,
                            BigDecimal subtotal, BigDecimal percentOff, BigDecimal discount,
                            BigDecimal total, String status, String shopNote,
                            LocalDateTime createdAt, List<OrderLine> lines) {
    }

    /** {@code status} is CONFIRMED, REJECTED, CANCELLED or COMPLETED. */
    public record StatusUpdate(String status, String shopNote) {
    }
}
