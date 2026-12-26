package com.shopmanagement.entity;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.math.BigDecimal;

/**
 * A head-count discount for function orders: from {@code minGuests} guests, every guest
 * costs {@code percentOff} percent less. The highest tier reached applies.
 */
@Entity
@Table(name = "food_price_tiers",
       uniqueConstraints = @UniqueConstraint(columnNames = {"shop_id", "min_guests"}))
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class FoodPriceTier {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "shop_id", nullable = false)
    private Long shopId;

    @Column(name = "min_guests", nullable = false)
    private Integer minGuests;

    @Column(name = "percent_off", nullable = false, precision = 5, scale = 2)
    private BigDecimal percentOff;
}
