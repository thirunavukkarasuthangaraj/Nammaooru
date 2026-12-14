package com.shopmanagement.shop.repository;

import com.shopmanagement.shop.entity.ShopVisit;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDateTime;

@Repository
public interface ShopVisitRepository extends JpaRepository<ShopVisit, Long> {

    Page<ShopVisit> findByShopIdOrderByVisitedAtDesc(Long shopId, Pageable pageable);

    long countByShopId(Long shopId);

    long countByShopIdAndOpenedWebsiteTrue(Long shopId);

    long countByShopIdAndVisitedAtGreaterThanEqual(Long shopId, LocalDateTime from);

    /** Signed-in customers only: one guest visit cannot be told apart from another. */
    @Query("SELECT COUNT(DISTINCT v.userId) FROM ShopVisit v WHERE v.shopId = :shopId AND v.userId IS NOT NULL")
    long countDistinctVisitors(@Param("shopId") Long shopId);
}
