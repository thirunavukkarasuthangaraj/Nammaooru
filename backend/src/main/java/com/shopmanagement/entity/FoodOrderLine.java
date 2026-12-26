package com.shopmanagement.entity;

import com.fasterxml.jackson.annotation.JsonIgnore;
import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.EqualsAndHashCode;
import lombok.NoArgsConstructor;
import lombok.ToString;

import java.math.BigDecimal;

/**
 * One priced line of a {@link FoodOrder}. Name and price are copied from the menu at the
 * moment of ordering, so editing the menu later never rewrites what was ordered.
 */
@Entity
@Table(name = "food_order_lines")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class FoodOrderLine {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @JsonIgnore
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "food_order_id", nullable = false)
    @ToString.Exclude
    @EqualsAndHashCode.Exclude
    private FoodOrder foodOrder;

    @Column(name = "menu_item_id")
    private Long menuItemId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private FoodMenuItem.Kind kind;

    @Column(nullable = false, length = 150)
    private String name;

    @Column(name = "unit_price", nullable = false, precision = 10, scale = 2)
    private BigDecimal unitPrice;

    /** Packs for a PACK line; guests for a per-guest line. */
    @Column(nullable = false)
    private Integer quantity;

    @Column(name = "line_total", nullable = false, precision = 12, scale = 2)
    private BigDecimal lineTotal;
}
