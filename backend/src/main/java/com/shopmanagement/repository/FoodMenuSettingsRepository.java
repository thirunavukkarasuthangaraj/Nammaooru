package com.shopmanagement.repository;

import com.shopmanagement.entity.FoodMenuSettings;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

@Repository
public interface FoodMenuSettingsRepository extends JpaRepository<FoodMenuSettings, Long> {
}
