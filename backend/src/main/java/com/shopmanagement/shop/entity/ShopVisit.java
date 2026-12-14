package com.shopmanagement.shop.entity;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;

/**
 * One customer opening a shop in the app. Kept as history for every shop; for a shop
 * that opens its own website these rows are our only record of the traffic we send it.
 */
@Entity
@Table(name = "shop_visits")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ShopVisit {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "shop_id", nullable = false)
    private Long shopId;

    /** Null when the customer was browsing without signing in. */
    @Column(name = "user_id")
    private Long userId;

    /** Copied at visit time so the history still reads correctly if the account changes. */
    @Column(name = "visitor_name")
    private String visitorName;

    @Column(name = "visitor_phone", length = 20)
    private String visitorPhone;

    /** True when this open showed the shop's own website rather than our product screens. */
    @Builder.Default
    @Column(name = "opened_website", nullable = false)
    private Boolean openedWebsite = false;

    @Column(name = "visited_at", nullable = false)
    private LocalDateTime visitedAt;

    @PrePersist
    public void prePersist() {
        if (visitedAt == null) visitedAt = LocalDateTime.now();
    }
}
