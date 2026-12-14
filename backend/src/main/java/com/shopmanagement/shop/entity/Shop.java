package com.shopmanagement.shop.entity;

import jakarta.persistence.*;
import jakarta.validation.constraints.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import lombok.ToString;
import lombok.EqualsAndHashCode;
import org.springframework.data.annotation.CreatedDate;
import org.springframework.data.annotation.LastModifiedDate;
import org.springframework.data.jpa.domain.support.AuditingEntityListener;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

@Entity
@Table(name = "shops")
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@EntityListeners(AuditingEntityListener.class)
public class Shop {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @NotBlank
    @Size(max = 255)
    @Column(nullable = false)
    private String name;

    @Size(max = 255)
    @Column(name = "name_tamil")
    private String nameTamil;

    @Size(max = 2000)
    @Column(columnDefinition = "TEXT")
    private String description;

    @NotBlank
    @Size(max = 50)
    @Column(name = "shop_id", unique = true, nullable = false)
    private String shopId;

    @NotBlank
    @Size(max = 255)
    @Column(unique = true, nullable = false)
    private String slug;

    // Owner Information
    @NotBlank
    @Size(max = 255)
    @Column(name = "owner_name", nullable = false)
    private String ownerName;

    @NotBlank
    @Email
    @Size(max = 255)
    @Column(name = "owner_email", nullable = false)
    private String ownerEmail;

    @NotBlank
    @Size(max = 20)
    @Column(name = "owner_phone", nullable = false)
    private String ownerPhone;

    @Size(max = 255)
    @Column(name = "business_name")
    private String businessName;

    @NotNull
    @Enumerated(EnumType.STRING)
    @Column(name = "business_type", nullable = false)
    private BusinessType businessType;

    // Address Information
    @NotBlank
    @Size(max = 500)
    @Column(name = "address_line1", nullable = false)
    private String addressLine1;

    @NotBlank
    @Size(max = 100)
    @Column(nullable = false)
    private String city;

    @NotBlank
    @Size(max = 100)
    @Column(nullable = false)
    private String state;

    @NotBlank
    @Size(max = 20)
    @Column(name = "postal_code", nullable = false)
    private String postalCode;

    @Size(max = 100)
    @Builder.Default
    @Column(nullable = false)
    private String country = "India";

    @DecimalMin(value = "-90.0")
    @DecimalMax(value = "90.0")
    @Column(precision = 10, scale = 6)
    private BigDecimal latitude;

    @DecimalMin(value = "-180.0")
    @DecimalMax(value = "180.0")
    @Column(precision = 10, scale = 6)
    private BigDecimal longitude;

    // Business Settings
    @DecimalMin(value = "0.0")
    @Builder.Default
    @Column(name = "min_order_amount", precision = 10, scale = 2)
    private BigDecimal minOrderAmount = BigDecimal.ZERO;

    @DecimalMin(value = "0.0")
    @Builder.Default
    @Column(name = "delivery_radius", precision = 8, scale = 2)
    private BigDecimal deliveryRadius = new BigDecimal("5.0");


    /**
     * Minutes this shop needs to prepare an order before a driver can collect it.
     * The customer-facing estimate is this plus travel time for the distance, replacing
     * the flat "30 minutes" every shop used to promise regardless of how far away it was.
     */
    @Builder.Default
    @Min(value = 0)
    @Column(name = "preparation_time_minutes", nullable = false)
    private Integer preparationTimeMinutes = 20;

    /**
     * Maximum scheduled orders this shop will accept into one delivery window.
     * Without a cap a single 9-11 slot takes fifty orders and none of them arrive,
     * which is worse for the customer than the order being refused up front.
     */
    @Builder.Default
    @Min(value = 1)
    @Column(name = "max_orders_per_slot", nullable = false)
    private Integer maxOrdersPerSlot = 10;

    @DecimalMin(value = "0.0")
    @Column(name = "free_delivery_above", precision = 10, scale = 2)
    private BigDecimal freeDeliveryAbove;

    // Shop owner delivers orders themselves - no delivery partner needed
    @Builder.Default
    @Column(name = "self_delivery_enabled")
    private Boolean selfDeliveryEnabled = false;

    // Whether this shop accepts Razorpay online payment at checkout. Defaults
    // true so existing shops keep today's behavior (every shop currently
    // shows Online Payment); shop owners can opt out from their profile if
    // they don't want to deal with gateway settlement.
    @Builder.Default
    @Column(name = "online_payment_enabled")
    private Boolean onlinePaymentEnabled = true;

    // Flat fee the shop owner charges when self-delivering; null means fall back
    // to the platform's distance-based delivery_fee_ranges table.
    @DecimalMin(value = "0.0")
    @Column(name = "self_delivery_fee", precision = 10, scale = 2)
    private BigDecimal selfDeliveryFee;

    @DecimalMin(value = "0.0")
    @DecimalMax(value = "100.0")
    @Builder.Default
    @Column(name = "commission_rate", precision = 5, scale = 2)
    private BigDecimal commissionRate = new BigDecimal("15.0");

    // Legal Information
    @Size(max = 15)
    @Column(name = "gst_number")
    private String gstNumber;

    @Size(max = 10)
    @Column(name = "pan_number")
    private String panNumber;

    @Size(max = 20)
    @Column(name = "fssai_certificate_number")
    private String fssaiCertificateNumber;

    @Size(max = 30)
    @Column(name = "grocery_license_number")
    private String groceryLicenseNumber;

    // Payment Information
    @Size(max = 100)
    @Column(name = "upi_id")
    private String upiId;

    /** Server-backed receipt designer configuration shared by print, WhatsApp and email. */
    @Column(name = "bill_settings_json", columnDefinition = "TEXT")
    private String billSettingsJson;

    /**
     * The shop's own website or web store. When set, the customer app opens this page
     * inside the app instead of our product screens, so a shop that already sells online
     * can be listed without re-entering its catalogue. Only an admin may set it, because
     * it sends customers to a page we do not control.
     */
    @Size(max = 500)
    @Column(name = "website_url", length = 500)
    private String websiteUrl;

    /**
     * Switch for {@link #websiteUrl}. The app opens the website only when this is true
     * and a link is saved, so the link can be kept while the shop is switched back to
     * our own product screens.
     */
    @Builder.Default
    @Column(name = "website_enabled", nullable = false)
    private Boolean websiteEnabled = false;

    // Status and Flags
    @Enumerated(EnumType.STRING)
    @Builder.Default
    @Column(nullable = false)
    private ShopStatus status = ShopStatus.PENDING;

    @Builder.Default
    @Column(name = "is_active")
    private Boolean isActive = true;

    // Recomputed on payment success and by a daily scheduled job (ShopPaymentCollectService).
    // True when the shop owner owes the current period's pay-and-use amount.
    @Builder.Default
    @Column(name = "payment_blocked", nullable = false)
    private Boolean paymentBlocked = false;

    // Super admin toggle: when false the shop is hidden from all customer-facing queries
    @Builder.Default
    @Column(name = "mobile_app_enabled", nullable = false)
    private Boolean mobileAppEnabled = true;

    @Builder.Default
    @Column(name = "is_verified")
    private Boolean isVerified = false;

    @Builder.Default
    @Column(name = "is_featured")
    private Boolean isFeatured = false;

    // Availability Management
    @Builder.Default
    @Column(name = "is_available")
    private Boolean isAvailable = true;
    
    @Column(name = "availability_updated_at")
    private LocalDateTime availabilityUpdatedAt;
    
    @Builder.Default
    @Column(name = "is_manual_override")
    private Boolean isManualOverride = false;
    
    @Size(max = 500)
    @Column(name = "availability_override_reason")
    private String availabilityOverrideReason;

    // Performance Metrics
    @DecimalMin(value = "0.0")
    @DecimalMax(value = "5.0")
    @Builder.Default
    @Column(precision = 3, scale = 2)
    private BigDecimal rating = BigDecimal.ZERO;

    @Min(0)
    @Builder.Default
    @Column(name = "total_orders")
    private Integer totalOrders = 0;

    @DecimalMin(value = "0.0")
    @Builder.Default
    @Column(name = "total_revenue", precision = 15, scale = 2)
    private BigDecimal totalRevenue = BigDecimal.ZERO;

    @Min(0)
    @Builder.Default
    @Column(name = "product_count")
    private Integer productCount = 0;

    // Audit Fields
    @Size(max = 255)
    @Column(name = "created_by")
    private String createdBy;

    @Size(max = 255)
    @Column(name = "updated_by")
    private String updatedBy;

    // Timestamps
    @CreatedDate
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;

    @LastModifiedDate
    @Column(name = "updated_at")
    private LocalDateTime updatedAt;

    // Relationships - Using Set instead of List to avoid MultipleBagFetchException
    @OneToMany(mappedBy = "shop", cascade = CascadeType.ALL, fetch = FetchType.EAGER)
    @Builder.Default
    @ToString.Exclude
    @EqualsAndHashCode.Exclude
    private Set<ShopImage> images = new HashSet<>();

    @OneToMany(mappedBy = "shop", cascade = CascadeType.ALL, fetch = FetchType.EAGER)
    @Builder.Default
    @ToString.Exclude
    @EqualsAndHashCode.Exclude
    private Set<ShopDocument> documents = new HashSet<>();

    public enum BusinessType {
        GROCERY, FASHION, PHARMACY, RESTAURANT, GENERAL, FORMER_PRODUCTS, FOOD, MEDICINE, PARCEL
    }

    public enum ShopStatus {
        PENDING, APPROVED, REJECTED, SUSPENDED
    }
}
