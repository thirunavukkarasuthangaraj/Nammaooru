package com.shopmanagement.entity;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.math.BigDecimal;
import java.time.LocalDateTime;

/** One line of a shop's bulk food menu. What {@link #price} means depends on {@link Kind}. */
@Entity
@Table(name = "food_menu_items")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class FoodMenuItem {

    public enum Kind {
        /** A ready pack. Price is for the whole pack, which feeds {@code serves} people. */
        PACK,
        /** A ready function menu. Price is per guest. */
        PLAN,
        /** One dish for a build-your-own function menu. Price is per guest. */
        DISH,
        /** An extra on top of a function menu. Price is per guest. */
        ADDON
    }

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "shop_id", nullable = false)
    private Long shopId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private Kind kind;

    @Column(nullable = false, length = 150)
    private String name;

    @Column(name = "name_tamil", length = 150)
    private String nameTamil;

    @Column(length = 500)
    private String description;

    /** PACK only: rice, mix, tiffin, sweet. */
    @Column(length = 30)
    private String category;

    private Integer serves;

    @Column(nullable = false, precision = 10, scale = 2)
    private BigDecimal price;

    @Column(length = 16)
    private String emoji;

    @Column(name = "image_url", length = 500)
    private String imageUrl;

    /** What a mix pack or a plan includes, one dish per line. */
    @Column(name = "included_items", columnDefinition = "TEXT")
    private String includedItems;

    @Builder.Default
    @Column(nullable = false)
    private Boolean popular = false;

    @Builder.Default
    @Column(name = "display_order", nullable = false)
    private Integer displayOrder = 0;

    /** Removed items are switched off, never deleted, so an old order still resolves. */
    @Builder.Default
    @Column(name = "is_active", nullable = false)
    private Boolean isActive = true;

    @Builder.Default
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt = LocalDateTime.now();

    @Builder.Default
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt = LocalDateTime.now();
}
