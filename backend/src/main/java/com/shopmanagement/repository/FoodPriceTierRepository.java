package com.shopmanagement.repository;

import com.shopmanagement.entity.FoodPriceTier;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface FoodPriceTierRepository extends JpaRepository<FoodPriceTier, Long> {

    List<FoodPriceTier> findByShopIdOrderByMinGuestsAsc(Long shopId);

    void deleteByShopId(Long shopId);
}
