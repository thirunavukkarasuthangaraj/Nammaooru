package com.shopmanagement.repository;

import com.shopmanagement.entity.FoodOrder;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface FoodOrderRepository extends JpaRepository<FoodOrder, Long> {

    /** A shop's orders, the soonest event first. */
    List<FoodOrder> findByShopIdOrderByNeededAtAsc(Long shopId);

    List<FoodOrder> findByUsernameOrderByCreatedAtDesc(String username);
}
