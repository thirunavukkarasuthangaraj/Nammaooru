package com.shopmanagement.repository;

import com.shopmanagement.entity.ContactView;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import java.time.LocalDateTime;
import java.util.List;

@Repository
public interface ContactViewRepository extends JpaRepository<ContactView, Long> {
    // Admin "Contact Views" page: Call taps only, never plain post opens.
    Page<ContactView> findByViewTypeOrderByViewedAtDesc(String viewType, Pageable pageable);
    List<ContactView> findByPostTypeAndPostIdAndViewTypeOrderByViewedAtDesc(String postType, Long postId, String viewType);

    // Post owner: everything logged against one of their own posts.
    List<ContactView> findByOwnerUserIdAndPostTypeAndPostIdOrderByViewedAtDesc(Long ownerUserId, String postType, Long postId);

    boolean existsByViewerUserIdAndPostTypeAndPostIdAndViewTypeAndViewedAtAfter(
            Long viewerUserId, String postType, Long postId, String viewType, LocalDateTime after);

    /** Per post of this owner: [postType, postId, distinct viewers, distinct callers]. */
    @Query("SELECT c.postType, c.postId, COUNT(DISTINCT c.viewerUserId), "
            + "COUNT(DISTINCT CASE WHEN c.viewType = 'CONTACT' THEN c.viewerUserId ELSE NULL END) "
            + "FROM ContactView c WHERE c.ownerUserId = :ownerId AND c.viewerUserId <> :ownerId "
            + "GROUP BY c.postType, c.postId")
    List<Object[]> summarizeByOwner(@Param("ownerId") Long ownerId);
    long countByViewerUserId(Long userId);
}
