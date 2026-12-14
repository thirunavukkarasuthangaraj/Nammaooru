package com.shopmanagement.shop.repository;

import com.shopmanagement.shop.entity.Shop;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.JpaSpecificationExecutor;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface ShopRepository extends JpaRepository<Shop, Long>, JpaSpecificationExecutor<Shop> {

    Optional<Shop> findByShopId(String shopId);

    Optional<Shop> findBySlug(String slug);

    boolean existsByShopId(String shopId);

    boolean existsBySlug(String slug);

    Page<Shop> findByIsActiveTrue(Pageable pageable);

    Page<Shop> findByStatus(Shop.ShopStatus status, Pageable pageable);

    Page<Shop> findByBusinessType(Shop.BusinessType businessType, Pageable pageable);

    Page<Shop> findByCityIgnoreCaseContaining(String city, Pageable pageable);

    Page<Shop> findByStateIgnoreCaseContaining(String state, Pageable pageable);

    @Query("SELECT s FROM Shop s WHERE " +
           "LOWER(s.name) LIKE LOWER(CONCAT('%', :searchTerm, '%')) OR " +
           "LOWER(s.description) LIKE LOWER(CONCAT('%', :searchTerm, '%')) OR " +
           "LOWER(s.ownerName) LIKE LOWER(CONCAT('%', :searchTerm, '%')) OR " +
           "LOWER(s.businessName) LIKE LOWER(CONCAT('%', :searchTerm, '%')) OR " +
           "LOWER(s.city) LIKE LOWER(CONCAT('%', :searchTerm, '%'))")
    Page<Shop> searchShops(@Param("searchTerm") String searchTerm, Pageable pageable);

    // A shop is listed wherever it says it delivers: the only distance test is the
    // shop's own delivery_radius. The caller's radius used to be a second cap (the app
    // sends 50 km for the shop list and 10 km for Home), which hid a shop from a
    // customer 60 km away even after its owner set a 300 km radius. It is still
    // accepted so installed apps keep working, but no longer narrows the result.
    @Query(value = "SELECT * FROM shops s WHERE s.latitude IS NOT NULL AND s.longitude IS NOT NULL " +
           "AND s.is_active = true AND s.status = 'APPROVED' AND s.payment_blocked = false AND s.mobile_app_enabled = true " +
           "AND :radiusInKm >= 0 " +
           "AND (6371 * acos(cos(radians(:lat)) * cos(radians(s.latitude)) * cos(radians(s.longitude) - radians(:lng)) + sin(radians(:lat)) * sin(radians(s.latitude)))) <= COALESCE(NULLIF(s.delivery_radius, 0), 5.0) " +
           "ORDER BY (6371 * acos(cos(radians(:lat)) * cos(radians(s.latitude)) * cos(radians(s.longitude) - radians(:lng)) + sin(radians(:lat)) * sin(radians(s.latitude)))) ASC",
           nativeQuery = true)
    List<Shop> findShopsWithinRadius(@Param("lat") double latitude,
                                   @Param("lng") double longitude,
                                   @Param("radiusInKm") double radiusInKm);

    // Localities where active shops exist (address line and city), with a
    // representative coordinate — lets customers find villages like "Mittur"
    // that free geocoders don't know, straight from our own shop data.
    @Query(value = "SELECT loc AS name, AVG(latitude) AS lat, AVG(longitude) AS lng, COUNT(*) AS shop_count FROM ( " +
           "  SELECT TRIM(address_line1) AS loc, latitude, longitude FROM shops " +
           "    WHERE is_active = true AND status = 'APPROVED' AND payment_blocked = false AND mobile_app_enabled = true AND latitude IS NOT NULL AND longitude IS NOT NULL " +
           "  UNION ALL " +
           "  SELECT TRIM(city), latitude, longitude FROM shops " +
           "    WHERE is_active = true AND status = 'APPROVED' AND payment_blocked = false AND mobile_app_enabled = true AND latitude IS NOT NULL AND longitude IS NOT NULL " +
           ") t WHERE loc IS NOT NULL AND loc <> '' AND LOWER(loc) LIKE LOWER(CONCAT('%', :query, '%')) " +
           "GROUP BY loc ORDER BY COUNT(*) DESC LIMIT 5",
           nativeQuery = true)
    List<Object[]> searchShopLocalities(@Param("query") String query);

    // Nearest registered shop to a raw coordinate, ignoring each shop's own
    // delivery radius (unlike findShopsWithinRadius) — used purely as a
    // city/pincode fallback when on-device reverse geocoding has no postal
    // code for a rural pin, which is common outside well-mapped towns.
    @Query(value = "SELECT city, postal_code, state, " +
           "(6371 * acos(cos(radians(:lat)) * cos(radians(latitude)) * cos(radians(longitude) - radians(:lng)) + sin(radians(:lat)) * sin(radians(latitude)))) AS distance_km " +
           "FROM shops WHERE is_active = true AND status = 'APPROVED' AND payment_blocked = false AND mobile_app_enabled = true " +
           "AND latitude IS NOT NULL AND longitude IS NOT NULL AND postal_code IS NOT NULL AND postal_code <> '' " +
           "ORDER BY distance_km ASC LIMIT 1",
           nativeQuery = true)
    List<Object[]> findNearestShopLocation(@Param("lat") double lat, @Param("lng") double lng);

    @Query("SELECT s FROM Shop s WHERE s.isActive = true AND s.status = 'APPROVED' AND s.paymentBlocked = false ORDER BY s.rating DESC")
    List<Shop> findTopRatedShops(Pageable pageable);

    @Query("SELECT s FROM Shop s WHERE s.isFeatured = true AND s.isActive = true AND s.status = 'APPROVED' AND s.paymentBlocked = false")
    List<Shop> findFeaturedShops();

    @Query("SELECT COUNT(s) FROM Shop s WHERE s.status = :status")
    long countByStatus(@Param("status") Shop.ShopStatus status);

    long countByIsActiveTrue();

    @Query("SELECT s.businessType, COUNT(s) FROM Shop s GROUP BY s.businessType")
    List<Object[]> getShopCountByBusinessType();

    @Query("SELECT DISTINCT s FROM Shop s LEFT JOIN FETCH s.images WHERE s.id IN :ids")
    List<Shop> findAllWithImagesByIds(@Param("ids") List<Long> ids);

    @Query("SELECT DISTINCT s FROM Shop s LEFT JOIN FETCH s.documents WHERE s.id IN :ids")
    List<Shop> findAllWithDocumentsByIds(@Param("ids") List<Long> ids);

    Optional<Shop> findByCreatedBy(String createdBy);
    
    Optional<Shop> findByOwnerEmail(String ownerEmail);

    boolean existsByOwnerPhone(String ownerPhone);
}
