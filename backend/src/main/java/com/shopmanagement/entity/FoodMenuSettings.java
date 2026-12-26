package com.shopmanagement.entity;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

/**
 * Whether a shop takes bulk food orders, and the rules it takes them under.
 * No row for a shop means it does not offer them.
 */
@Entity
@Table(name = "food_menu_settings")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class FoodMenuSettings {

    @Id
    @Column(name = "shop_id")
    private Long shopId;

    @Builder.Default
    @Column(nullable = false)
    private Boolean enabled = false;

    /** Smallest gap, in hours, between placing a pack order and needing the food. */
    @Builder.Default
    @Column(name = "pack_notice_hours", nullable = false)
    private Integer packNoticeHours = 6;

    @Builder.Default
    @Column(name = "function_notice_hours", nullable = false)
    private Integer functionNoticeHours = 72;

    @Builder.Default
    @Column(name = "min_function_guests", nullable = false)
    private Integer minFunctionGuests = 50;

    @Builder.Default
    @Column(name = "max_days_ahead", nullable = false)
    private Integer maxDaysAhead = 60;

    @Column(name = "updated_by", length = 150)
    private String updatedBy;

    @Builder.Default
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt = LocalDateTime.now();
}
