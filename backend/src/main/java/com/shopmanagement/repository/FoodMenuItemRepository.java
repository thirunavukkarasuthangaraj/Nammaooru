package com.shopmanagement.repository;

import com.shopmanagement.entity.FoodMenuItem;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface FoodMenuItemRepository extends JpaRepository<FoodMenuItem, Long> {

    List<FoodMenuItem> findByShopIdAndIsActiveTrueOrderByDisplayOrderAscIdAsc(Long shopId);

    List<FoodMenuItem> findByShopId(Long shopId);
}
