package com.shopmanagement.customer.controller;

import com.shopmanagement.common.dto.ApiResponse;
import com.shopmanagement.dto.customer.CategoryResponse;
import com.shopmanagement.product.dto.ShopProductResponse;
import com.shopmanagement.product.entity.ProductCategory;
import com.shopmanagement.product.repository.ProductCategoryRepository;
import com.shopmanagement.product.service.ShopProductService;
import com.shopmanagement.shop.dto.ShopResponse;
import com.shopmanagement.shop.service.ShopService;
import com.shopmanagement.service.ShopPaymentCollectService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;

@RestController("customerShopControllerUnique")
@RequestMapping("/api/customer")
@RequiredArgsConstructor
@Slf4j
public class CustomerShopController {

    private final ShopService shopService;
    private final ShopProductService shopProductService;
    private final ProductCategoryRepository categoryRepository;
    private final ShopPaymentCollectService shopPaymentCollectService;
    private final com.shopmanagement.shop.service.ShopVisitService shopVisitService;

    @GetMapping("/shops")
    public ResponseEntity<ApiResponse<Page<ShopResponse>>> getAllShops(
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String search,
            @RequestParam(required = false) String category) {

        try {
            log.info("Customer fetching shops - page: {}, size: {}, search: {}, category: {}", page, size, search, category);

            Pageable pageable = PageRequest.of(page, size, Sort.by("name"));
            Page<ShopResponse> shops = shopService.getActiveShops(pageable, search, category);

            log.info("Successfully fetched {} shops", shops.getTotalElements());
            return ResponseEntity.ok(ApiResponse.success(shops, "Shops fetched successfully"));
        } catch (Exception e) {
            log.error("Error fetching shops", e);
            return ResponseEntity.status(500)
                    .body(ApiResponse.error("Failed to fetch shops: " + e.getMessage(), "FETCH_SHOPS_ERROR"));
        }
    }

    @GetMapping("/shops/{shopId}")
    public ResponseEntity<ApiResponse<ShopResponse>> getShopById(@PathVariable Long shopId) {
        log.info("Customer fetching shop details for ID: {}", shopId);

        if (!shopPaymentCollectService.isCurrentlyPaid(shopId)) {
            return ResponseEntity.status(404)
                    .body(ApiResponse.error("SHOP_NOT_FOUND", "Shop not found"));
        }

        ShopResponse shop = shopService.getShopById(shopId);
        return ResponseEntity.ok(ApiResponse.success(shop, "Shop details fetched successfully"));
    }

    /**
     * The app calls this each time a customer opens a shop, so the admin and the shop
     * owner can see who visited. Never fails the caller: a lost history row must not
     * stop a customer opening a shop.
     */
    @PostMapping("/shops/{shopId}/visit")
    public ResponseEntity<ApiResponse<Void>> recordShopVisit(
            @PathVariable Long shopId,
            @RequestParam(defaultValue = "false") boolean website) {
        try {
            shopVisitService.recordVisit(shopId, website);
        } catch (Exception e) {
            log.warn("Could not record visit to shop {}: {}", shopId, e.getMessage());
        }
        return ResponseEntity.ok(ApiResponse.success(null, "Visit recorded"));
    }

    @GetMapping("/shops/{shopId}/products")
    public ResponseEntity<ApiResponse<Page<ShopProductResponse>>> getShopProducts(
            @PathVariable Long shopId,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String search,
            @RequestParam(required = false) String category) {
        
        log.info("Customer fetching products for shop: {} - page: {}, size: {}, category: {}, search: {}", shopId, page, size, category, search);
        
        Pageable pageable = PageRequest.of(page, size,
            Sort.by(Sort.Order.asc("displayOrder").nullsLast())
                .and(Sort.by(Sort.Order.desc("isFeatured")))
                .and(Sort.by(Sort.Order.asc("customName"))));
        
        // Only fetch available products for customers
        Page<ShopProductResponse> products = shopProductService.getAvailableShopProducts(shopId, search, category, pageable);
        
        return ResponseEntity.ok(ApiResponse.success(products, "Products fetched successfully"));
    }

    @GetMapping("/shops/{shopId}/products/{productId}")
    public ResponseEntity<ApiResponse<ShopProductResponse>> getProductDetails(
            @PathVariable Long shopId,
            @PathVariable Long productId) {
        
        log.info("Customer fetching product details - shopId: {}, productId: {}", shopId, productId);
        
        ShopProductResponse product = shopProductService.getProductDetails(shopId, productId);
        return ResponseEntity.ok(ApiResponse.success(product, "Product details fetched successfully"));
    }

    @GetMapping("/shops/{shopId}/categories")
    // Read-only transaction keeps the Hibernate session open while
    // createCategoryResponse touches the lazy parent proxy - without it,
    // the first shop with a product in a subcategory 500s with
    // "could not initialize proxy ... no Session".
    @Transactional(readOnly = true)
    public ResponseEntity<ApiResponse<List<CategoryResponse>>> getShopCategories(
            @PathVariable Long shopId,
            @RequestParam(defaultValue = "false") boolean includeSubgroups) {
        log.info("Customer fetching categories for shop: {} (includeSubgroups: {})", shopId, includeSubgroups);

        List<String> categoryNames = new ArrayList<>(shopProductService.getShopProductCategories(shopId));

        if (includeSubgroups) {
            // Newer app versions ask for subgroups too, so a shop owner's
            // freshly created subcategories (e.g. Rice Bag under Rice) show as
            // filter chips even before any product is assigned to them - and
            // parents of product-bearing subgroups are always present.
            Set<String> seen = categoryNames.stream()
                    .map(String::toLowerCase)
                    .collect(java.util.stream.Collectors.toCollection(HashSet::new));
            for (String categoryName : List.copyOf(categoryNames)) {
                categoryRepository.findByNameIgnoreCase(categoryName).ifPresent(cat -> {
                    categoryRepository.findActiveSubcategoriesOrderedBySort(cat.getId()).forEach(sub -> {
                        if (seen.add(sub.getName().toLowerCase())) {
                            categoryNames.add(sub.getName());
                        }
                    });
                    if (cat.getParent() != null
                            && seen.add(cat.getParent().getName().toLowerCase())) {
                        categoryNames.add(cat.getParent().getName());
                    }
                });
            }
        } else {
            // Old app versions render this list as one flat category grid -
            // keep it to root categories only so a subgroup gaining its first
            // product doesn't suddenly appear there as a new top-level card.
            categoryNames.removeIf(categoryName ->
                    categoryRepository.findByNameIgnoreCase(categoryName)
                            .map(cat -> cat.getParent() != null)
                            .orElse(false));
        }

        List<CategoryResponse> categories = categoryNames.stream()
                .map(categoryName -> createCategoryResponse(categoryName, shopId))
                .sorted((c1, c2) -> {
                    // Sort by database sortOrder, then by name
                    Optional<ProductCategory> cat1 = categoryRepository.findByNameIgnoreCase(c1.getName());
                    Optional<ProductCategory> cat2 = categoryRepository.findByNameIgnoreCase(c2.getName());

                    int sort1 = cat1.map(ProductCategory::getSortOrder).orElse(999);
                    int sort2 = cat2.map(ProductCategory::getSortOrder).orElse(999);

                    int sortCompare = Integer.compare(sort1, sort2);
                    return sortCompare != 0 ? sortCompare : c1.getName().compareTo(c2.getName());
                })
                .toList();

        return ResponseEntity.ok(ApiResponse.success(categories, "Categories fetched successfully"));
    }

    private CategoryResponse createCategoryResponse(String categoryName, Long shopId) {
        CategoryResponse category = new CategoryResponse();
        category.setName(categoryName);

        // Fetch actual category from database to get iconUrl, Tamil name, etc. (case-insensitive match)
        Optional<ProductCategory> categoryEntity = categoryRepository.findByNameIgnoreCase(categoryName);
        // Mobile filters compare this value with masterProduct.category.id, so it
        // must be the real database id (the old name hash never matched).
        category.setId(categoryEntity
                .map(cat -> String.valueOf(cat.getId()))
                .orElse(String.valueOf(categoryName.hashCode())));

        // Names come from the DB (product_categories.name / .name_tamil) — no hardcoded translations.
        category.setDisplayName(categoryEntity.map(ProductCategory::getName).orElse(categoryName));
        category.setDisplayNameTamil(categoryEntity.map(ProductCategory::getNameTamil).orElse(null));
        category.setDescription("Products in " + categoryName + " category");

        // Get actual product count for this category in this shop
        int productCount = shopProductService.getShopProductCountByCategory(shopId, categoryName);
        category.setProductCount(productCount);

        category.setIcon(getCategoryIcon(categoryName));
        category.setColor(getCategoryColor(categoryName));

        // Set imageUrl from database if available
        categoryEntity.ifPresent(cat -> {
            if (cat.getIconUrl() != null && !cat.getIconUrl().isEmpty()) {
                category.setImageUrl(cat.getIconUrl());
            }
            // Parent group (set via the shop-owner Categories page's "Parent
            // Category" field) - lets the app show grouped sections instead
            // of one flat list.
            if (cat.getParent() != null) {
                category.setParentId(String.valueOf(cat.getParent().getId()));
                category.setParentName(cat.getParent().getName());
            }
        });

        return category;
    }

    private String getCategoryIcon(String categoryName) {
        switch (categoryName.toLowerCase()) {
            case "grocery":
                return "shopping_bag";
            case "vegetables":
                return "eco";
            case "fruits":
                return "apple";
            case "dairy":
                return "egg";
            case "medicine":
                return "medical_services";
            case "rice":
                return "rice_bowl";
            default:
                return "category";
        }
    }

    private String getCategoryColor(String categoryName) {
        switch (categoryName.toLowerCase()) {
            case "grocery":
                return "#4CAF50";
            case "vegetables":
                return "#4CAF50";
            case "fruits":
                return "#FF9800";
            case "dairy":
                return "#2196F3";
            case "medicine":
                return "#F44336";
            case "rice":
                return "#FFC107";
            default:
                return "#4CAF50";
        }
    }
}
