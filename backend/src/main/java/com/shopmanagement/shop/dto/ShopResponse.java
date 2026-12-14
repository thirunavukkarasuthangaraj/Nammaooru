package com.shopmanagement.shop.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;

@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
public class ShopResponse {

    private Long id;
    private String name;
    private String nameTamil;
    private String description;
    private String shopId;
    private String slug;
    
    private String ownerName;
    private String ownerEmail;
    private String ownerPhone;
    private String businessName;
    private String businessType;
    
    private String addressLine1;
    private String city;
    private String state;
    private String postalCode;
    private String country;
    private BigDecimal latitude;
    private BigDecimal longitude;
    
    private BigDecimal minOrderAmount;
    private BigDecimal deliveryRadius;
    private BigDecimal freeDeliveryAbove;
    private Boolean selfDeliveryEnabled;
    private BigDecimal selfDeliveryFee;
    private Boolean onlinePaymentEnabled;

    /** Minutes the shop needs to get an order ready; sets the earliest delivery window. */
    private Integer preparationTimeMinutes;

    /** How many orders the shop will accept in one delivery window. */
    private Integer maxOrdersPerSlot;

    private BigDecimal commissionRate;
    
    private String gstNumber;
    private String panNumber;
    private String upiId;

    /** The shop's own website; when set the customer app opens it instead of our product screens. */
    private String websiteUrl;

    /** The app opens {@link #websiteUrl} only when this is true. */
    private Boolean websiteEnabled;

    private String status;
    private Boolean isActive;
    private Boolean mobileAppEnabled;
    private Boolean isVerified;
    private Boolean isFeatured;
    private Boolean isOpenNow;  // Real-time business hours status
    
    private BigDecimal rating;
    private Integer totalOrders;
    private BigDecimal totalRevenue;
    private Integer productCount;
    
    private String createdBy;
    private String updatedBy;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;
    
    private List<ShopImageResponse> images;
    private List<ShopDocumentResponse> documents;
}