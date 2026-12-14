package com.shopmanagement.shop.service;

import com.shopmanagement.shop.dto.ShopCreateRequest;
import com.shopmanagement.shop.dto.ShopResponse;
import com.shopmanagement.shop.dto.ShopUpdateRequest;
import com.shopmanagement.shop.entity.Shop;
import com.shopmanagement.shop.exception.ShopNotFoundException;
import com.shopmanagement.shop.mapper.ShopMapper;
import com.shopmanagement.shop.repository.ShopRepository;
import com.shopmanagement.shop.util.ShopSlugGenerator;
import com.shopmanagement.service.EmailService;
import com.shopmanagement.service.AuthService;
import com.shopmanagement.service.SmsService;
import com.shopmanagement.entity.User;
import com.shopmanagement.entity.Order;
import com.shopmanagement.entity.OrderItem;
import com.shopmanagement.entity.OrderAssignment;
import com.shopmanagement.repository.UserRepository;
import com.shopmanagement.repository.OrderRepository;
import com.shopmanagement.repository.OrderAssignmentRepository;
import com.shopmanagement.product.repository.ShopProductRepository;
import com.shopmanagement.product.entity.ShopProduct;
import com.shopmanagement.dto.order.OrderResponse;
import com.shopmanagement.service.FirebaseNotificationService;
import com.shopmanagement.entity.UserFcmToken;
import com.shopmanagement.repository.UserFcmTokenRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.data.jpa.domain.Specification;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.HashMap;
import java.util.UUID;
import java.util.Optional;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class ShopService {

    private final ShopRepository shopRepository;
    private final ShopMapper shopMapper;
    private final ShopSlugGenerator slugGenerator;
    private final EmailService emailService;
    private final AuthService authService;
    private final SmsService smsService;
    private final UserRepository userRepository;
    private final OrderRepository orderRepository;
    private final OrderAssignmentRepository orderAssignmentRepository;
    private final ShopProductRepository shopProductRepository;
    private final FirebaseNotificationService firebaseNotificationService;
    private final UserFcmTokenRepository userFcmTokenRepository;
    private final com.shopmanagement.service.BusinessHoursService businessHoursService;
    private final org.springframework.security.crypto.password.PasswordEncoder passwordEncoder;

    @Transactional
    public ShopResponse createShop(ShopCreateRequest request) {
        log.info("Creating new shop: {}", request.getName());

        // Check for duplicate phone number
        if (request.getOwnerPhone() != null && !request.getOwnerPhone().isEmpty()) {
            if (shopRepository.existsByOwnerPhone(request.getOwnerPhone())) {
                throw new IllegalArgumentException("A shop is already registered with this mobile number: " + request.getOwnerPhone());
            }
        }

        // Check for duplicate email
        if (request.getOwnerEmail() != null && !request.getOwnerEmail().isEmpty()) {
            if (shopRepository.findByOwnerEmail(request.getOwnerEmail()).isPresent()) {
                throw new IllegalArgumentException("A shop is already registered with this email: " + request.getOwnerEmail());
            }
        }

        String shopId = generateShopId();
        String slug = generateUniqueSlug(request.getName(), request.getCity());
        
        Shop shop = shopMapper.toEntity(request);
        shop.setShopId(shopId);
        shop.setSlug(slug);
        shop.setCreatedBy(getCurrentUsername());
        shop.setStatus(Shop.ShopStatus.PENDING);
        
        if (request.getCountry() == null || request.getCountry().isEmpty()) {
            shop.setCountry("India");
        }
        
        Shop savedShop = shopRepository.save(shop);
        log.info("Shop created successfully with ID: {} - Status: {}", savedShop.getShopId(), savedShop.getStatus());

        // Send shop registration confirmation email
        try {
            sendShopRegistrationConfirmationEmail(savedShop);
        } catch (Exception e) {
            log.error("Failed to send shop registration confirmation email for shop: {}", savedShop.getShopId(), e);
        }

        // No login account yet — document upload right after registration is
        // done anonymously (see ShopDocumentController), and the shop owner's
        // account + credentials are only created once an admin approves the
        // shop (see updateShopStatus()).
        return shopMapper.toResponse(savedShop);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getAllShops(Specification<Shop> spec, Pageable pageable) {
        if (spec != null) {
            return shopRepository.findAll(spec, pageable)
                    .map(shopMapper::toResponse);
        }
        return shopRepository.findAll(pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getAllShops(Pageable pageable) {
        return getAllShops(null, pageable);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getActiveShops(Pageable pageable) {
        return shopRepository.findByIsActiveTrue(pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getShopsByStatus(Shop.ShopStatus status, Pageable pageable) {
        return shopRepository.findByStatus(status, pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getShopsByBusinessType(Shop.BusinessType businessType, Pageable pageable) {
        return shopRepository.findByBusinessType(businessType, pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getShopsAwaitingApproval(Pageable pageable) {
        return shopRepository.findByStatus(Shop.ShopStatus.PENDING, pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> getAllShopsForApproval(Pageable pageable) {
        // Get all shops regardless of status for admin review
        return shopRepository.findAll(pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public long countShopsByStatus(Shop.ShopStatus status) {
        return shopRepository.countByStatus(status);
    }

    @Transactional(readOnly = true)
    public Map<String, Object> getDocumentVerificationStatus(Long shopId) {
        // Get shop to ensure it exists
        Shop shop = shopRepository.findById(shopId)
                .orElseThrow(() -> new RuntimeException("Shop not found with id: " + shopId));

        Map<String, Object> status = new HashMap<>();
        status.put("shopId", shopId);
        status.put("shopName", shop.getName());
        status.put("overallStatus", shop.getStatus().name());

        // Mock document verification status - replace with actual logic
        Map<String, Object> documents = new HashMap<>();
        documents.put("businessLicense", Map.of("status", "VERIFIED", "uploadedAt", "2025-09-15T10:30:00"));
        documents.put("gstCertificate", Map.of("status", "VERIFIED", "uploadedAt", "2025-09-15T10:35:00"));
        documents.put("panCard", Map.of("status", "VERIFIED", "uploadedAt", "2025-09-15T10:40:00"));
        documents.put("addressProof", Map.of("status", "VERIFIED", "uploadedAt", "2025-09-15T10:45:00"));

        status.put("documents", documents);
        status.put("allDocumentsVerified", true);
        status.put("lastUpdated", LocalDateTime.now());

        return status;
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> searchShops(String searchTerm, Pageable pageable) {
        return shopRepository.searchShops(searchTerm, pageable)
                .map(shopMapper::toResponse);
    }

    @Transactional(readOnly = true)
    public Page<ShopResponse> filterShops(Specification<Shop> spec, Pageable pageable) {
        Page<Shop> shopPage = shopRepository.findAll(spec, pageable);
        
        // Fetch complete shop data with images and documents separately to avoid MultipleBagFetchException
        List<Long> shopIds = shopPage.getContent().stream()
                .map(Shop::getId)
                .toList();
        
        if (shopIds.isEmpty()) {
            return shopPage.map(shopMapper::toResponse);
        }
        
        // Fetch shops with images and documents separately
        List<Shop> shopsWithImages = shopRepository.findAllWithImagesByIds(shopIds);
        List<Shop> shopsWithDocuments = shopRepository.findAllWithDocumentsByIds(shopIds);
        
        // Create maps for quick lookup
        Map<Long, Shop> imageMap = shopsWithImages.stream()
                .collect(Collectors.toMap(Shop::getId, shop -> shop));
        Map<Long, Shop> documentMap = shopsWithDocuments.stream()
                .collect(Collectors.toMap(Shop::getId, shop -> shop));
        
        // Map to responses maintaining the original order
        List<ShopResponse> responses = shopPage.getContent().stream()
                .map(shop -> {
                    // Enrich shop with images and documents
                    Shop shopWithImages = imageMap.get(shop.getId());
                    Shop shopWithDocuments = documentMap.get(shop.getId());
                    
                    if (shopWithImages != null && shopWithImages.getImages() != null) {
                        shop.setImages(shopWithImages.getImages());
                    }
                    if (shopWithDocuments != null && shopWithDocuments.getDocuments() != null) {
                        shop.setDocuments(shopWithDocuments.getDocuments());
                    }
                    
                    return shopMapper.toResponse(shop);
                })
                .toList();
        
        return new org.springframework.data.domain.PageImpl<>(
            responses, pageable, shopPage.getTotalElements());
    }

    @Transactional(readOnly = true)
    public ShopResponse getShopById(Long id) {
        Shop shop = shopRepository.findById(id)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with id: " + id));
        return toResponseWithOpenStatus(shop);
    }

    @Transactional(readOnly = true)
    public ShopResponse getShopByShopId(String shopId) {
        Shop shop = shopRepository.findByShopId(shopId)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with shop ID: " + shopId));
        return toResponseWithOpenStatus(shop);
    }

    @Transactional(readOnly = true)
    public ShopResponse getShopBySlug(String slug) {
        Shop shop = shopRepository.findBySlug(slug)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with slug: " + slug));
        return toResponseWithOpenStatus(shop);
    }

    private ShopResponse toResponseWithOpenStatus(Shop shop) {
        ShopResponse response = shopMapper.toResponse(shop);
        try {
            response.setIsOpenNow(resolveIsOpenNow(shop));
        } catch (Exception e) {
            log.warn("Failed to check business hours for shop {}: {}", shop.getId(), e.getMessage());
            response.setIsOpenNow(shop.getIsActive());
        }
        return response;
    }

    @Transactional(readOnly = true)
    public ShopResponse getShopByOwnerUsername(String username) {
        log.info("Looking up shop for owner username: {}", username);

        // First find the user by username
        User user = userRepository.findByUsername(username).orElse(null);
        if (user == null) {
            log.warn("User not found: {}", username);
            return null;
        }

        // Find shop by owner email (shop links to user via email)
        Shop shop = shopRepository.findByOwnerEmail(user.getEmail()).orElse(null);

        if (shop == null) {
            log.warn("No shop found for user: {} (email: {})", username, user.getEmail());
            return null;
        }

        log.info("Found shop {} for user {}", shop.getName(), username);
        return shopMapper.toResponse(shop);
    }

    public ShopResponse updateShop(Long id, ShopUpdateRequest request) {
        log.info("Updating shop with ID: {}", id);
        
        Shop shop = shopRepository.findById(id)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with id: " + id));

        String previousWebsiteUrl = shop.getWebsiteUrl();
        Boolean previousWebsiteEnabled = shop.getWebsiteEnabled();

        shopMapper.updateEntityFromRequest(request, shop);
        shop.setUpdatedBy(getCurrentUsername());

        // The website link sends customers to a page we do not control, so a shop owner
        // saving their own profile must not be able to set or change it.
        if (!isCurrentUserAdmin()) {
            shop.setWebsiteUrl(previousWebsiteUrl);
            shop.setWebsiteEnabled(previousWebsiteEnabled);
        } else if (shop.getWebsiteUrl() != null && shop.getWebsiteUrl().isBlank()) {
            // The mapper skips nulls, so an empty string is how the admin form clears the link.
            shop.setWebsiteUrl(null);
        } else if (shop.getWebsiteUrl() != null) {
            shop.setWebsiteUrl(shop.getWebsiteUrl().trim());
        }
        
        if (request.getName() != null && !request.getName().equals(shop.getName()) && request.getCity() != null) {
            String newSlug = generateUniqueSlug(request.getName(), request.getCity());
            shop.setSlug(newSlug);
        }

        Shop updatedShop = shopRepository.save(shop);
        log.info("Shop updated successfully: {}", updatedShop.getShopId());
        
        return shopMapper.toResponse(updatedShop);
    }

    public void deleteShop(Long id) {
        log.info("Soft deleting shop with ID: {}", id);

        Shop shop = shopRepository.findById(id)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with id: " + id));

        // Check if shop has active orders
        boolean hasActiveOrders = orderRepository.existsByShopIdAndStatusIn(
            shop.getId(),
            List.of(Order.OrderStatus.PENDING, Order.OrderStatus.CONFIRMED,
                   Order.OrderStatus.PREPARING, Order.OrderStatus.READY_FOR_PICKUP,
                   Order.OrderStatus.OUT_FOR_DELIVERY)
        );

        if (hasActiveOrders) {
            throw new RuntimeException("Cannot delete shop with active orders. Please complete or cancel all active orders first.");
        }

        // Soft delete: Set shop as inactive and status as SUSPENDED
        shop.setIsActive(false);
        shop.setStatus(Shop.ShopStatus.SUSPENDED);
        shop.setUpdatedBy(getCurrentUsername());

        shopRepository.save(shop);
        log.info("Shop soft deleted successfully (marked as inactive): {}", shop.getShopId());
    }

    // Customer-facing methods
    public Page<ShopResponse> getActiveShops(Pageable pageable, String search, String category) {
        log.info("Fetching active shops for customers - search: {}, category: {}", search, category);

        Specification<Shop> spec = Specification.where(
            (root, query, cb) -> cb.and(
                cb.equal(root.get("status"), Shop.ShopStatus.APPROVED),
                cb.equal(root.get("isActive"), true),
                cb.equal(root.get("paymentBlocked"), false),
                cb.equal(root.get("mobileAppEnabled"), true)
            )
        );

        if (search != null && !search.isEmpty()) {
            String searchPattern = "%" + search.toLowerCase() + "%";
            spec = spec.and((root, query, cb) -> cb.or(
                cb.like(cb.lower(root.get("name")), searchPattern),
                cb.like(cb.lower(root.get("businessName")), searchPattern),
                cb.like(cb.lower(root.get("description")), searchPattern)
            ));
        }

        if (category != null && !category.isEmpty()) {
            final String upperCategory = category.toUpperCase();
            // "food" category should match both FOOD and RESTAURANT business types
            if ("FOOD".equals(upperCategory)) {
                spec = spec.and((root, query, cb) -> cb.or(
                    cb.equal(root.get("businessType"), Shop.BusinessType.FOOD),
                    cb.equal(root.get("businessType"), Shop.BusinessType.RESTAURANT)
                ));
            } else {
                try {
                    Shop.BusinessType bt = Shop.BusinessType.valueOf(upperCategory);
                    spec = spec.and((root, query, cb) -> cb.equal(root.get("businessType"), bt));
                } catch (IllegalArgumentException e) {
                    log.warn("Unknown category filter: {}", category);
                }
            }
        }

        Page<Shop> shops = shopRepository.findAll(spec, pageable);
        return shops.map(shop -> {
            ShopResponse response = shopMapper.toResponse(shop);
            try {
                boolean isOpenNow = resolveIsOpenNow(shop);
                response.setIsOpenNow(isOpenNow);
                log.debug("Shop {} ({}) - isOpenNow: {}", shop.getName(), shop.getId(), isOpenNow);
            } catch (Exception e) {
                log.warn("Failed to check business hours for shop {}: {}", shop.getId(), e.getMessage());
                // Fallback to isActive if business hours check fails
                response.setIsOpenNow(shop.getIsActive());
            }
            return response;
        });
    }

    /**
     * Resolves whether a shop is currently open, honoring the shop owner's manual
     * closed/open override before falling back to the business-hours schedule.
     */
    private boolean resolveIsOpenNow(Shop shop) {
        if (Boolean.TRUE.equals(shop.getIsManualOverride())) {
            return Boolean.TRUE.equals(shop.getIsAvailable());
        }
        return businessHoursService.isShopOpenNow(shop.getId());
    }

    public ShopResponse approveShop(Long id) {
        return updateShopStatus(id, Shop.ShopStatus.APPROVED);
    }

    public ShopResponse approveShop(Long id, String notes) {
        return updateShopStatus(id, Shop.ShopStatus.APPROVED, notes);
    }

    public ShopResponse rejectShop(Long id) {
        return updateShopStatus(id, Shop.ShopStatus.REJECTED);
    }

    public ShopResponse rejectShop(Long id, String reason) {
        return updateShopStatus(id, Shop.ShopStatus.REJECTED, reason);
    }

    public ShopResponse suspendShop(Long id) {
        return updateShopStatus(id, Shop.ShopStatus.SUSPENDED);
    }

    @Transactional
    public ShopResponse setMobileAppEnabled(Long id, boolean enabled) {
        log.info("Setting mobileAppEnabled={} for shop ID: {}", enabled, id);

        Shop shop = shopRepository.findById(id)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with id: " + id));

        shop.setMobileAppEnabled(enabled);
        Shop updatedShop = shopRepository.save(shop);
        return shopMapper.toResponse(updatedShop);
    }

    private ShopResponse updateShopStatus(Long id, Shop.ShopStatus status) {
        return updateShopStatus(id, status, null);
    }

    private ShopResponse updateShopStatus(Long id, Shop.ShopStatus status, String notes) {
        log.info("Updating shop status to {} for shop ID: {} with notes: {}", status, id, notes);
        
        Shop shop = shopRepository.findById(id)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with id: " + id));
        
        shop.setStatus(status);
        // Note: updatedBy will be set to shop owner username in APPROVED case
        
        if (status == Shop.ShopStatus.APPROVED) {
            shop.setIsVerified(true);

            try {
                // Check if user with this email or mobile number already exists
                User existingUser = authService.findUserByEmail(shop.getOwnerEmail());
                if (existingUser == null && shop.getOwnerPhone() != null) {
                    existingUser = authService.findUserByMobileNumber(shop.getOwnerPhone());
                }

                if (existingUser != null && existingUser.getRole() == User.UserRole.SHOP_OWNER) {
                    // The account was already provisioned at registration time
                    // (self-registered shops now get a login immediately, see
                    // createShop()/provisionShopOwnerAccount()). Resetting the
                    // password here would silently log them out of a session
                    // they're already using — just confirm approval instead.
                    log.info("Shop owner account already exists for: {} - sending approval notice only (no credential reset)", shop.getOwnerEmail());
                    shop.setUpdatedBy(existingUser.getUsername());

                    try {
                        emailService.sendShopApprovalEmail(shop.getOwnerEmail(), shop.getOwnerName(), shop.getName(), "APPROVED");
                    } catch (Exception emailError) {
                        log.error("Failed to send shop approval email to: {} for shop: {}", shop.getOwnerEmail(), shop.getName(), emailError);
                    }
                } else {
                    // Legacy path: the shop was created directly by an admin, so
                    // no login exists yet for this owner — create one now.
                    // Username is the owner's own mobile number (or email if no
                    // phone) rather than a generated string — it's what they'll
                    // actually remember, and AuthService.authenticate() already
                    // accepts either as the login identifier.
                    log.info("Starting user creation process for shop: {}", shop.getName());
                    String loginIdentifier = (shop.getOwnerPhone() != null && !shop.getOwnerPhone().isEmpty())
                            ? shop.getOwnerPhone()
                            : shop.getOwnerEmail();
                    String username = loginIdentifier;
                    String temporaryPassword = generateTemporaryPassword();
                    User shopOwnerUser;

                    if (existingUser != null) {
                        log.info("User already exists with email/mobile: {} - upgrading to SHOP_OWNER role", shop.getOwnerEmail());
                        shopOwnerUser = authService.upgradeUserToShopOwner(existingUser.getEmail(), temporaryPassword);
                        username = shopOwnerUser.getUsername();
                    } else {
                        shopOwnerUser = authService.createShopOwnerUser(username, shop.getOwnerEmail(), shop.getOwnerPhone(), temporaryPassword);
                    }
                    log.info("Successfully provisioned shop owner user: {} for shop: {}", username, shop.getName());

                    shop.setCreatedBy(username);
                    shop.setUpdatedBy(username);

                    try {
                        emailService.sendShopOwnerWelcomeEmail(
                            shop.getOwnerEmail(),
                            shop.getOwnerName(),
                            loginIdentifier,
                            temporaryPassword,
                            shop.getName()
                        );
                        log.info("Welcome email sent successfully to: {} with login identifier: {}", shop.getOwnerEmail(), loginIdentifier);
                    } catch (Exception emailError) {
                        log.error("Failed to send welcome email to: {} for shop: {}", shop.getOwnerEmail(), shop.getName(), emailError);
                        // Email failed but user was created - this is a partial success
                        // Admin should be notified to manually send credentials
                    }

                    if (shop.getOwnerPhone() != null && !shop.getOwnerPhone().isEmpty()) {
                        try {
                            String smsMessage = String.format(
                                "Welcome to NammaOoru! Your shop '%s' has been approved.\n\n" +
                                "Login Credentials:\n" +
                                "Username: %s\n" +
                                "Password: %s\n\n" +
                                "Login at: https://nammaoorudelivary.in\n\n" +
                                "Please change your password after first login.",
                                shop.getName(),
                                loginIdentifier,
                                temporaryPassword
                            );

                            smsService.sendCustomSms(shop.getOwnerPhone(), smsMessage, "SHOP_APPROVAL");
                            log.info("Credentials SMS sent successfully to: {} for shop: {}", shop.getOwnerPhone(), shop.getName());
                        } catch (Exception smsError) {
                            log.error("Failed to send credentials SMS to: {} for shop: {}", shop.getOwnerPhone(), shop.getName(), smsError);
                            // Continue even if SMS fails - email should have the credentials
                        }
                    }
                }
            } catch (Exception e) {
                log.error("Failed to finalize shop owner account for shop: {} - Error: {}", shop.getName(), e.getMessage(), e);
                // Continue with shop approval even if account handling fails
                // This can be handled manually by admin later
                shop.setUpdatedBy(getCurrentUsername());
            }
        } else {
            // For rejected/suspended statuses, set updatedBy to current admin
            shop.setUpdatedBy(getCurrentUsername());
        }
        
        Shop updatedShop = shopRepository.save(shop);
        log.info("Shop status updated successfully: {}", updatedShop.getShopId());
        
        return shopMapper.toResponse(updatedShop);
    }
    
    private String generateUsername(String ownerName) {
        // Generate username from owner name
        String cleanedName = ownerName.toLowerCase().replaceAll("[^a-z0-9]", "");

        // Handle empty cleaned name
        if (cleanedName.isEmpty()) {
            cleanedName = "user";
        }

        String baseUsername = cleanedName.substring(0, Math.min(cleanedName.length(), 10));

        // Add random numbers to ensure uniqueness
        String randomSuffix = String.valueOf((int)(Math.random() * 1000));
        return baseUsername + randomSuffix;
    }
    
    private String generateTemporaryPassword() {
        // Generate a secure temporary password. Excludes look-alike characters
        // (0/O, 1/I/l) — an emailed/texted password with those is easy to
        // mistype when read back off a screen, causing "invalid password"
        // logins that are actually just transcription errors.
        String chars = "ABCDEFGHJKMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
        StringBuilder password = new StringBuilder();
        for (int i = 0; i < 12; i++) {
            password.append(chars.charAt((int) (Math.random() * chars.length())));
        }
        return password.toString();
    }

    /** Localities (village/town names from shop addresses) matching the query. */
    @Transactional(readOnly = true)
    public List<java.util.Map<String, Object>> searchShopLocalities(String query) {
        return shopRepository.searchShopLocalities(query).stream().map(row -> {
            java.util.Map<String, Object> m = new java.util.HashMap<>();
            m.put("name", row[0]);
            m.put("latitude", row[1] != null ? ((Number) row[1]).doubleValue() : null);
            m.put("longitude", row[2] != null ? ((Number) row[2]).doubleValue() : null);
            return m;
        }).filter(m -> m.get("latitude") != null && m.get("longitude") != null)
          .collect(Collectors.toList());
    }

    /** Nearest registered shop's city/pincode/state for a raw coordinate — fallback
     *  when on-device reverse geocoding returns no postal code for a rural pin. */
    @Transactional(readOnly = true)
    public java.util.Map<String, Object> findNearestShopLocation(double lat, double lng) {
        List<Object[]> rows = shopRepository.findNearestShopLocation(lat, lng);
        if (rows.isEmpty()) {
            return null;
        }
        Object[] row = rows.get(0);
        java.util.Map<String, Object> result = new java.util.HashMap<>();
        result.put("city", row[0]);
        result.put("postalCode", row[1]);
        result.put("state", row[2]);
        result.put("distanceKm", row[3] != null ? ((Number) row[3]).doubleValue() : null);
        return result;
    }

    @Transactional(readOnly = true)
    public List<ShopResponse> getNearbyShops(double latitude, double longitude, double radiusInKm) {
        List<Shop> nearbyShops = shopRepository.findShopsWithinRadius(latitude, longitude, radiusInKm);
        return nearbyShops.stream()
                .map(shop -> {
                    ShopResponse response = shopMapper.toResponse(shop);
                    try {
                        response.setIsOpenNow(resolveIsOpenNow(shop));
                    } catch (Exception e) {
                        log.warn("Failed to check business hours for shop {}: {}", shop.getId(), e.getMessage());
                        response.setIsOpenNow(shop.getIsActive());
                    }
                    return response;
                })
                .collect(Collectors.toList());
    }

    @Transactional(readOnly = true)
    public List<ShopResponse> getFeaturedShops() {
        List<Shop> featuredShops = shopRepository.findFeaturedShops();
        return featuredShops.stream()
                .map(shopMapper::toResponse)
                .collect(Collectors.toList());
    }

    private String generateShopId() {
        String shopId;
        do {
            shopId = "SH" + UUID.randomUUID().toString().substring(0, 8).toUpperCase();
        } while (shopRepository.existsByShopId(shopId));
        return shopId;
    }

    private String generateUniqueSlug(String name, String city) {
        String baseSlug = slugGenerator.generateUniqueSlug(name, city);
        String slug = baseSlug;
        int counter = 1;
        
        while (shopRepository.existsBySlug(slug)) {
            slug = baseSlug + "-" + counter;
            counter++;
        }
        
        return slug;
    }

    private String getCurrentUsername() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        return authentication != null ? authentication.getName() : "system";
    }

    private boolean isCurrentUserAdmin() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication == null) {
            return false;
        }
        return authentication.getAuthorities().stream()
                .map(org.springframework.security.core.GrantedAuthority::getAuthority)
                .anyMatch(a -> a.equals("ROLE_SUPER_ADMIN") || a.equals("ROLE_ADMIN"));
    }

    // Statistics methods
    public long getTotalShopsCount() {
        return shopRepository.count();
    }

    public long getActiveShopsCount() {
        return shopRepository.countByIsActiveTrue();
    }

    public long getPendingShopsCount() {
        return shopRepository.countByStatus(Shop.ShopStatus.PENDING);
    }

    public long getRejectedShopsCount() {
        return shopRepository.countByStatus(Shop.ShopStatus.REJECTED);
    }

    public long getSuspendedShopsCount() {
        return shopRepository.countByStatus(Shop.ShopStatus.SUSPENDED);
    }

    public ShopResponse getCurrentUserShop() {
        String currentUsername = getCurrentUsername();
        log.info("Getting shop for current user: {}", currentUsername);
        
        // For shop owners, find their shop by createdBy
        // For admin users, just return the first active shop as a demo
        if ("admin".equals(currentUsername)) {
            log.info("Admin user accessing shop demo - returning first active shop");
            Page<Shop> activeShopsPage = shopRepository.findByIsActiveTrue(PageRequest.of(0, 1));
            if (activeShopsPage.isEmpty()) {
                throw new ShopNotFoundException("No active shops available for demo");
            }
            return shopMapper.toResponse(activeShopsPage.getContent().get(0));
        }
        
        Shop shop = shopRepository.findByCreatedBy(currentUsername)
            .orElseThrow(() -> new ShopNotFoundException("No shop found for current user"));
        
        return shopMapper.toResponse(shop);
    }

    @Transactional(readOnly = true)
    public Shop getShopByOwner(String username) {
        log.info("Getting shop entity for user: {}", username);
        
        // For admin users, return first active shop as demo
        if ("admin".equals(username) || "superadmin".equals(username)) {
            log.info("Admin user accessing shop demo - returning first active shop");
            Page<Shop> activeShopsPage = shopRepository.findByIsActiveTrue(PageRequest.of(0, 1));
            if (activeShopsPage.isEmpty()) {
                return null;
            }
            return activeShopsPage.getContent().get(0);
        }
        
        // First try to find by createdBy (for shops created by the user directly)
        Shop shop = shopRepository.findByCreatedBy(username).orElse(null);
        if (shop != null) {
            return shop;
        }
        
        // If not found, try to find by owner email matching the user's email
        // Get the user's email from the database
        User user = userRepository.findByUsername(username).orElse(null);
        if (user != null && user.getEmail() != null) {
            log.info("Looking for shop by owner email: {}", user.getEmail());
            return shopRepository.findByOwnerEmail(user.getEmail()).orElse(null);
        }
        
        return null;
    }

    private void sendShopRegistrationConfirmationEmail(Shop shop) {
        try {
            emailService.sendShopRegistrationConfirmationEmail(
                shop.getOwnerEmail(),
                shop.getOwnerName(),
                shop.getName(),
                shop.getShopId()
            );
            log.info("Shop registration confirmation email sent to: {}", shop.getOwnerEmail());
        } catch (Exception e) {
            log.error("Failed to send shop registration confirmation email for shop: {}", shop.getShopId(), e);
            throw e;
        }
    }

    @Transactional(readOnly = true)
    public Map<String, Object> getApprovalStats() {
        long totalShops = getTotalShopsCount();
        long pendingShops = getPendingShopsCount();
        long approvedShops = shopRepository.countByStatus(Shop.ShopStatus.APPROVED);
        long rejectedShops = getRejectedShopsCount();
        long suspendedShops = getSuspendedShopsCount();
        
        return Map.of(
            "total", totalShops,
            "pending", pendingShops,
            "approved", approvedShops,
            "rejected", rejectedShops,
            "suspended", suspendedShops,
            "pendingPercentage", totalShops > 0 ? (pendingShops * 100.0 / totalShops) : 0,
            "approvedPercentage", totalShops > 0 ? (approvedShops * 100.0 / totalShops) : 0
        );
    }

    @Transactional(readOnly = true)
    public Map<String, Object> getShopDashboard(String shopIdOrId) {
        Shop shop;

        // Check if input is numeric (database ID) or string (shopId like "SHOP-xxx")
        try {
            Long numericId = Long.parseLong(shopIdOrId);
            shop = shopRepository.findById(numericId)
                    .orElseThrow(() -> new ShopNotFoundException("Shop not found with ID: " + shopIdOrId));
        } catch (NumberFormatException e) {
            // Not numeric, treat as shopId string
            shop = shopRepository.findByShopId(shopIdOrId)
                    .orElseThrow(() -> new ShopNotFoundException("Shop not found with shop ID: " + shopIdOrId));
        }

        Map<String, Object> dashboard = new HashMap<>();

        // Basic shop info
        dashboard.put("shopInfo", Map.of(
            "shopId", shop.getShopId(),
            "name", shop.getName(),
            "status", shop.getStatus().toString(),
            "isActive", shop.getIsActive(),
            "isVerified", shop.getIsVerified(),
            "businessType", shop.getBusinessType().toString(),
            "city", shop.getCity(),
            "state", shop.getState()
        ));

        // Calculate real order metrics
        Long totalOrders = orderRepository.countOrdersByShop(shop.getId());
        BigDecimal totalRevenue = orderRepository.getTotalRevenueByShop(shop.getId());
        if (totalRevenue == null) totalRevenue = BigDecimal.ZERO;

        BigDecimal avgOrderValue = orderRepository.getAverageOrderValueByShop(shop.getId());
        if (avgOrderValue == null) avgOrderValue = BigDecimal.ZERO;

        // Get status breakdown
        List<Object[]> statusBreakdownData = orderRepository.getOrderStatusDistribution(shop.getId());
        Map<String, Long> statusBreakdown = new HashMap<>();
        statusBreakdown.put("PENDING", 0L);
        statusBreakdown.put("CONFIRMED", 0L);
        statusBreakdown.put("PREPARING", 0L);
        statusBreakdown.put("READY", 0L);
        statusBreakdown.put("OUT_FOR_DELIVERY", 0L);
        statusBreakdown.put("DELIVERED", 0L);
        statusBreakdown.put("CANCELLED", 0L);

        long completedOrders = 0;
        for (Object[] row : statusBreakdownData) {
            String orderStatus = row[0].toString();
            Long count = (Long) row[1];
            statusBreakdown.put(orderStatus, count);
            if ("DELIVERED".equals(orderStatus)) {
                completedOrders += count;
            }
        }

        // Get today's orders (requires a custom query - using approximate for now)
        LocalDateTime todayStart = LocalDateTime.now().toLocalDate().atStartOfDay();
        Long todayOrders = orderRepository.countByShopIdAndCreatedAtAfter(shop.getId(), todayStart);
        if (todayOrders == null) todayOrders = 0L;

        BigDecimal todayRevenue = orderRepository.getTotalRevenueByShopAndDate(shop.getId(), todayStart);
        if (todayRevenue == null) todayRevenue = BigDecimal.ZERO;

        // Get monthly revenue (last 30 days)
        LocalDateTime monthStart = LocalDateTime.now().minusDays(30);
        BigDecimal monthlyRevenue = orderRepository.getTotalRevenueByShopAndDate(shop.getId(), monthStart);
        if (monthlyRevenue == null) monthlyRevenue = BigDecimal.ZERO;

        dashboard.put("orderMetrics", Map.of(
            "totalOrders", totalOrders != null ? totalOrders.intValue() : 0,
            "todayOrders", todayOrders.intValue(),
            "pendingOrders", statusBreakdown.get("PENDING").intValue(),
            "completedOrders", (int) completedOrders,
            "cancelledOrders", statusBreakdown.get("CANCELLED").intValue(),
            "totalRevenue", totalRevenue,
            "todayRevenue", todayRevenue,
            "monthlyRevenue", monthlyRevenue,
            "averageOrderValue", avgOrderValue
        ));

        // Calculate real product metrics
        long totalProducts = shopProductRepository.countByShop(shop);
        long activeProducts = shopProductRepository.countAvailableProductsByShop(shop);
        long inactiveProducts = totalProducts - activeProducts;
        long outOfStockProducts = shopProductRepository.findOutOfStockProducts(shop).size();
        long lowStockProducts = shopProductRepository.findLowStockProducts(shop).size();

        dashboard.put("productMetrics", Map.of(
            "totalProducts", (int) totalProducts,
            "activeProducts", (int) activeProducts,
            "inactiveProducts", (int) inactiveProducts,
            "outOfStockProducts", (int) outOfStockProducts,
            "lowStockProducts", (int) lowStockProducts
        ));

        // Performance metrics
        dashboard.put("performanceMetrics", Map.of(
            "rating", shop.getRating() != null ? shop.getRating() : BigDecimal.ZERO,
            "totalReviews", 0,
            "completionRate", 0.0,
            "responseTime", "N/A",
            "customerSatisfaction", 0.0
        ));

        // Recent activity (mock data for now)
        dashboard.put("recentActivity", List.of());

        // Quick stats for the last 30 days
        Long monthlyOrders = orderRepository.countByShopIdAndCreatedAtAfter(shop.getId(), monthStart);
        if (monthlyOrders == null) monthlyOrders = 0L;

        dashboard.put("last30Days", Map.of(
            "newOrders", monthlyOrders.intValue(),
            "revenue", monthlyRevenue,
            "newCustomers", 0,
            "avgOrderValue", monthlyOrders > 0 ? monthlyRevenue.divide(BigDecimal.valueOf(monthlyOrders), 2, BigDecimal.ROUND_HALF_UP) : BigDecimal.ZERO
        ));

        return dashboard;
    }
    
    @Transactional(readOnly = true)
    public Map<String, Object> getShopOrders(String shopId, Pageable pageable, String status, String dateFrom, String dateTo) {
        Shop shop = shopRepository.findByShopId(shopId)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with shop ID: " + shopId));

        // Fetch orders from the database using the shop's internal ID with status filter
        Page<Order> orderPage;
        if (status != null && !status.isEmpty()) {
            // Filter by status with order items eagerly loaded
            Order.OrderStatus orderStatus = Order.OrderStatus.valueOf(status.toUpperCase());
            orderPage = orderRepository.findByShopIdAndStatusWithOrderItems(shop.getId(), orderStatus, pageable);
        } else {
            // Get all orders with order items eagerly loaded
            orderPage = orderRepository.findByShopIdWithOrderItems(shop.getId(), pageable);
        }

        // Query for active assignments for all orders
        List<Long> orderIds = orderPage.getContent().stream()
                .map(Order::getId)
                .collect(Collectors.toList());

        List<OrderAssignment.AssignmentStatus> activeStatuses = List.of(
                OrderAssignment.AssignmentStatus.ASSIGNED,
                OrderAssignment.AssignmentStatus.ACCEPTED,
                OrderAssignment.AssignmentStatus.PICKED_UP,
                OrderAssignment.AssignmentStatus.IN_TRANSIT
        );

        Map<Long, Boolean> orderAssignmentMap = new HashMap<>();
        for (Long orderId : orderIds) {
            Optional<OrderAssignment> activeAssignment = orderAssignmentRepository
                    .findActiveAssignmentByOrderId(orderId, activeStatuses);
            orderAssignmentMap.put(orderId, activeAssignment.isPresent());
        }

        // Convert to response DTOs with assignment info
        List<OrderResponse> orderResponses = orderPage.getContent().stream()
                .map(order -> convertToOrderResponse(order, orderAssignmentMap.get(order.getId())))
                .toList();
        
        // Calculate summary statistics
        Long totalOrders = orderRepository.countOrdersByShop(shop.getId());
        BigDecimal totalRevenue = orderRepository.getTotalRevenueByShop(shop.getId());
        if (totalRevenue == null) totalRevenue = BigDecimal.ZERO;
        
        BigDecimal avgOrderValue = orderRepository.getAverageOrderValueByShop(shop.getId());
        if (avgOrderValue == null) avgOrderValue = BigDecimal.ZERO;
        
        // Get status breakdown
        List<Object[]> statusBreakdownData = orderRepository.getOrderStatusDistribution(shop.getId());
        Map<String, Long> statusBreakdown = new HashMap<>();
        statusBreakdown.put("PENDING", 0L);
        statusBreakdown.put("CONFIRMED", 0L);
        statusBreakdown.put("PREPARING", 0L);
        statusBreakdown.put("READY", 0L);
        statusBreakdown.put("OUT_FOR_DELIVERY", 0L);
        statusBreakdown.put("DELIVERED", 0L);
        statusBreakdown.put("CANCELLED", 0L);
        
        for (Object[] row : statusBreakdownData) {
            String orderStatus = row[0].toString();
            Long count = (Long) row[1];
            statusBreakdown.put(orderStatus, count);
        }
        
        Map<String, Object> ordersData = new HashMap<>();
        ordersData.put("orders", orderResponses);
        ordersData.put("totalElements", orderPage.getTotalElements());
        ordersData.put("totalPages", orderPage.getTotalPages());
        ordersData.put("currentPage", orderPage.getNumber());
        ordersData.put("pageSize", orderPage.getSize());
        ordersData.put("hasNext", orderPage.hasNext());
        ordersData.put("hasPrevious", orderPage.hasPrevious());
        
        // Summary data
        ordersData.put("summary", Map.of(
            "totalOrders", totalOrders,
            "totalRevenue", totalRevenue,
            "avgOrderValue", avgOrderValue,
            "statusBreakdown", statusBreakdown
        ));
        
        return ordersData;
    }
    
    @Transactional(readOnly = true)
    public Map<String, Object> getShopAnalytics(String shopId, int days) {
        Shop shop = shopRepository.findByShopId(shopId)
                .orElseThrow(() -> new ShopNotFoundException("Shop not found with shop ID: " + shopId));
        
        Map<String, Object> analytics = new HashMap<>();
        
        // Time period info
        LocalDateTime endDate = LocalDateTime.now();
        LocalDateTime startDate = endDate.minusDays(days);
        
        analytics.put("period", Map.of(
            "startDate", startDate.toString(),
            "endDate", endDate.toString(),
            "days", days
        ));
        
        // Sales analytics (mock data for now)
        analytics.put("salesAnalytics", Map.of(
            "totalRevenue", BigDecimal.ZERO,
            "totalOrders", 0,
            "avgOrderValue", BigDecimal.ZERO,
            "revenueGrowth", 0.0,
            "orderGrowth", 0.0,
            "dailyRevenue", List.of(),
            "dailyOrders", List.of(),
            "hourlyPattern", Map.of(),
            "weekdayPattern", Map.of()
        ));
        
        // Customer analytics
        analytics.put("customerAnalytics", Map.of(
            "totalCustomers", 0,
            "newCustomers", 0,
            "returningCustomers", 0,
            "customerRetentionRate", 0.0,
            "avgOrdersPerCustomer", 0.0,
            "topCustomers", List.of()
        ));
        
        // Product analytics
        analytics.put("productAnalytics", Map.of(
            "totalProducts", 0,
            "bestSellingProducts", List.of(),
            "lowPerformingProducts", List.of(),
            "categoryPerformance", Map.of(),
            "stockAnalysis", Map.of(
                "totalItems", 0,
                "lowStock", 0,
                "outOfStock", 0,
                "overStock", 0
            )
        ));
        
        // Performance metrics
        analytics.put("performanceMetrics", Map.of(
            "orderFulfillmentRate", 0.0,
            "avgDeliveryTime", "N/A",
            "customerSatisfactionScore", 0.0,
            "returnRate", 0.0,
            "cancellationRate", 0.0
        ));
        
        // Geographic analytics
        analytics.put("geographicAnalytics", Map.of(
            "ordersByLocation", Map.of(),
            "deliveryZones", List.of(),
            "topDeliveryAreas", List.of()
        ));
        
        return analytics;
    }
    
    private OrderResponse convertToOrderResponse(Order order) {
        return convertToOrderResponse(order, null);
    }

    private OrderResponse convertToOrderResponse(Order order, Boolean assignedToDeliveryPartner) {
        // Convert order items to response DTOs
        List<OrderResponse.OrderItemResponse> orderItemResponses = order.getOrderItems() != null
                ? order.getOrderItems().stream()
                        .map(this::convertToOrderItemResponse)
                        .toList()
                : new ArrayList<>();

        // Use the provided assignedToDeliveryPartner value if available, otherwise try to get from order
        Boolean isAssigned = assignedToDeliveryPartner != null ?
                assignedToDeliveryPartner :
                order.getAssignedToDeliveryPartner();

        return OrderResponse.builder()
                .id(order.getId())
                .orderNumber(order.getOrderNumber())
                .status(order.getStatus())
                .paymentStatus(order.getPaymentStatus())
                .paymentMethod(order.getPaymentMethod())
                .customerId(order.getCustomer() != null ? order.getCustomer().getId() : null)
                .customerName(order.getCustomer() != null ?
                    order.getCustomer().getFirstName() + " " + order.getCustomer().getLastName() : null)
                .customerEmail(order.getCustomer() != null ? order.getCustomer().getEmail() : null)
                .customerPhone(order.getCustomer() != null ? order.getCustomer().getMobileNumber() : null)
                .shopId(order.getShop() != null ? order.getShop().getId() : null)
                .shopName(order.getShop() != null ? order.getShop().getName() : null)
                .shopAddress(order.getShop() != null ? order.getShop().getAddressLine1() : null)
                .subtotal(order.getSubtotal())
                .taxAmount(order.getTaxAmount())
                .deliveryFee(order.getDeliveryFee())
                .discountAmount(order.getDiscountAmount())
                .totalAmount(order.getTotalAmount())
                .notes(order.getNotes())
                .cancellationReason(order.getCancellationReason())
                .deliveryType(order.getDeliveryType() != null ? order.getDeliveryType().name() : null)
                .deliveryAddress(order.getDeliveryAddress())
                .deliveryCity(order.getDeliveryCity())
                .deliveryState(order.getDeliveryState())
                .deliveryPostalCode(order.getDeliveryPostalCode())
                .deliveryPhone(order.getDeliveryPhone())
                .deliveryContactName(order.getDeliveryContactName())
                .estimatedDeliveryTime(order.getEstimatedDeliveryTime())
                .actualDeliveryTime(order.getActualDeliveryTime())
                .scheduledFrom(order.getScheduledFrom())
                .scheduledUntil(order.getScheduledUntil())
                .orderItems(orderItemResponses)
                .assignedToDeliveryPartner(isAssigned)
                .driverSearchStartedAt(order.getDriverSearchStartedAt() != null
                        ? order.getDriverSearchStartedAt().toString()
                        : null)
                .driverSearchCompleted(order.getDriverSearchCompleted())
                .createdAt(order.getCreatedAt())
                .updatedAt(order.getUpdatedAt())
                .build();
    }

    private OrderResponse.OrderItemResponse convertToOrderItemResponse(OrderItem orderItem) {
        return OrderResponse.OrderItemResponse.builder()
                .id(orderItem.getId())
                .shopProductId(orderItem.getShopProduct() != null ? orderItem.getShopProduct().getId() : null)
                .productName(orderItem.getProductName())
                .productDescription(orderItem.getShopProduct() != null && orderItem.getShopProduct().getMasterProduct() != null
                        ? orderItem.getShopProduct().getMasterProduct().getDescription()
                        : null)
                .productSku(orderItem.getShopProduct() != null && orderItem.getShopProduct().getMasterProduct() != null
                        ? com.shopmanagement.common.util.SkuUtil.displaySku(orderItem.getShopProduct().getMasterProduct().getSku())
                        : null)
                .productImageUrl(orderItem.getShopProduct() != null && orderItem.getShopProduct().getMasterProduct() != null
                        ? orderItem.getShopProduct().getMasterProduct().getPrimaryImageUrl()
                        : null)
                .quantity(orderItem.getQuantity())
                .unitPrice(orderItem.getUnitPrice())
                .totalPrice(orderItem.getTotalPrice())
                .specialInstructions(orderItem.getSpecialInstructions())
                .build();
    }

    /**
     * Find and assign a driver for an order (called by shop owner to retry assignment)
     */
    @Transactional
    public Map<String, Object> findDriverForOrder(String orderNumber) {
        log.info("🔄 Shop owner requesting driver assignment for order: {}", orderNumber);

        Map<String, Object> result = new HashMap<>();

        // Find the order
        Order order = orderRepository.findByOrderNumber(orderNumber)
                .orElseThrow(() -> new RuntimeException("Order not found: " + orderNumber));

        // Check if order is in READY_FOR_PICKUP status
        if (order.getStatus() != Order.OrderStatus.READY_FOR_PICKUP) {
            result.put("success", false);
            result.put("message", "Order must be in READY_FOR_PICKUP status to assign driver");
            return result;
        }

        // Check if there's already an active assignment
        List<OrderAssignment.AssignmentStatus> activeStatuses = List.of(
                OrderAssignment.AssignmentStatus.ASSIGNED,
                OrderAssignment.AssignmentStatus.ACCEPTED,
                OrderAssignment.AssignmentStatus.PICKED_UP,
                OrderAssignment.AssignmentStatus.IN_TRANSIT
        );

        Optional<OrderAssignment> existingAssignment = orderAssignmentRepository
                .findActiveAssignmentByOrderId(order.getId(), activeStatuses);

        if (existingAssignment.isPresent()) {
            result.put("success", false);
            result.put("message", "Order already has an active driver assignment");
            result.put("driverName", existingAssignment.get().getDeliveryPartner().getFirstName());
            return result;
        }

        // Find available online drivers
        List<User> availablePartners = userRepository.findByRoleAndIsActiveAndIsAvailableAndIsOnline(
                User.UserRole.DELIVERY_PARTNER, true, true, true);

        log.info("📊 Found {} available drivers for order {}", availablePartners.size(), orderNumber);

        if (availablePartners.isEmpty()) {
            result.put("success", false);
            result.put("message", "No drivers available. Please try again later.");
            result.put("availableDrivers", 0);
            return result;
        }

        // Select best driver (first available for now, can be improved with distance calculation)
        User selectedPartner = availablePartners.get(0);

        // Create new assignment
        BigDecimal deliveryFee = order.getDeliveryFee();
        BigDecimal partnerCommission = deliveryFee != null ?
                deliveryFee.multiply(BigDecimal.valueOf(0.8)) : BigDecimal.ZERO;

        LocalDateTime now = LocalDateTime.now();
        OrderAssignment newAssignment = OrderAssignment.builder()
                .order(order)
                .deliveryPartner(selectedPartner)
                .status(OrderAssignment.AssignmentStatus.ASSIGNED)
                .assignmentType(OrderAssignment.AssignmentType.MANUAL)
                .assignedAt(now)
                .deliveryFee(deliveryFee)
                .partnerCommission(partnerCommission)
                .assignmentNotes("Manually assigned by shop owner via Find Driver")
                .createdBy("shop_owner")
                .updatedBy("shop_owner")
                .build();
        newAssignment.setCreatedAt(now);
        newAssignment.setUpdatedAt(now);
        orderAssignmentRepository.save(newAssignment);

        log.info("✅ Order {} assigned to driver {} (ID: {})",
                orderNumber, selectedPartner.getFirstName(), selectedPartner.getId());

        // Send notification to driver
        try {
            List<UserFcmToken> driverTokens = userFcmTokenRepository.findActiveTokensByUserId(selectedPartner.getId());
            if (!driverTokens.isEmpty()) {
                firebaseNotificationService.sendOrderAssignmentNotificationToDriver(
                        order.getOrderNumber(),
                        driverTokens.get(0).getFcmToken(),
                        selectedPartner.getId(),
                        order.getShop().getName(),
                        order.getDeliveryAddress(),
                        deliveryFee != null ? deliveryFee.doubleValue() : 0.0
                );
                log.info("📱 Notification sent to driver for order {}", orderNumber);
            }
        } catch (Exception e) {
            log.warn("Failed to send notification to driver: {}", e.getMessage());
        }

        result.put("success", true);
        result.put("message", "Driver assigned successfully");
        result.put("driverName", selectedPartner.getFirstName());
        result.put("driverId", selectedPartner.getId());
        result.put("assignmentId", newAssignment.getId());

        return result;
    }

}