package com.shopmanagement.repository;

import com.shopmanagement.entity.Village;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface VillageRepository extends JpaRepository<Village, Long> {

    List<Village> findByIsActiveTrueOrderByDisplayOrderAscNameAsc();

    List<Village> findAllByOrderByDisplayOrderAscNameAsc();

    List<Village> findByIsActiveTrueAndNameContainingIgnoreCaseOrderByDisplayOrderAscNameAsc(String query);

    /** Matches the English name, the Tamil name or the district, so a Tamil-keyboard user gets suggestions too. */
    @org.springframework.data.jpa.repository.Query("""
            SELECT v FROM Village v
            WHERE v.isActive = true AND (
                LOWER(v.name) LIKE LOWER(CONCAT('%', :q, '%'))
                OR v.nameTamil LIKE CONCAT('%', :q, '%')
                OR LOWER(v.district) LIKE LOWER(CONCAT('%', :q, '%')))
            ORDER BY v.displayOrder ASC, v.name ASC
            """)
    List<Village> searchActive(@org.springframework.data.repository.query.Param("q") String query);

    Optional<Village> findFirstByIsActiveTrueAndNameIgnoreCase(String name);
}
