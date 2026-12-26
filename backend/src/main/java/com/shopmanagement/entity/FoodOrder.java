package com.shopmanagement.entity;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.EqualsAndHashCode;
import lombok.NoArgsConstructor;
import lombok.ToString;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

/**
 * A bulk food order: packs for a small group, or a per-guest menu for a function.
 *
 * Not an {@link Order}. It is booked days ahead and the shop confirms it by phone, so it
 * never reserves stock, books a delivery slot or starts a driver search.
 */
@Entity
@Table(name = "food_orders")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class FoodOrder {

    public enum Mode { PACK, FUNCTION }

    public enum Status { REQUESTED, CONFIRMED, REJECTED, CANCELLED, COMPLETED }

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    /** The number the customer and the shop quote to each other. */
    @Column(unique = true, length = 30)
    private String reference;

    @Column(name = "shop_id", nullable = false)
    private Long shopId;

    /** The login that placed it. */
    @Column(nullable = false, length = 150)
    private String username;

    @Column(name = "customer_name", length = 150)
    private String customerName;

    @Column(name = "customer_phone", length = 20)
    private String customerPhone;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Mode mode;

    /** People the order feeds. */
    private Integer guests;

    @Column(name = "event_type", length = 50)
    private String eventType;

    @Column(name = "needed_at", nullable = false)
    private LocalDateTime neededAt;

    /** HOME_DELIVERY or SELF_PICKUP, the same words an ordinary order uses. */
    @Column(name = "delivery_type", nullable = false, length = 20)
    private String deliveryType;

    @Column(length = 500)
    private String address;

    @Column(length = 500)
    private String notes;

    @Column(nullable = false, precision = 12, scale = 2)
    private BigDecimal subtotal;

    @Builder.Default
    @Column(name = "percent_off", nullable = false, precision = 5, scale = 2)
    private BigDecimal percentOff = BigDecimal.ZERO;

    @Builder.Default
    @Column(nullable = false, precision = 12, scale = 2)
    private BigDecimal discount = BigDecimal.ZERO;

    @Column(nullable = false, precision = 12, scale = 2)
    private BigDecimal total;

    @Builder.Default
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Status status = Status.REQUESTED;

    /** What the shop told the customer when confirming or rejecting. */
    @Column(name = "shop_note", length = 500)
    private String shopNote;

    @Builder.Default
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt = LocalDateTime.now();

    @Builder.Default
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt = LocalDateTime.now();

    @Builder.Default
    @OneToMany(mappedBy = "foodOrder", cascade = CascadeType.ALL, orphanRemoval = true)
    @ToString.Exclude
    @EqualsAndHashCode.Exclude
    private List<FoodOrderLine> lines = new ArrayList<>();
}
