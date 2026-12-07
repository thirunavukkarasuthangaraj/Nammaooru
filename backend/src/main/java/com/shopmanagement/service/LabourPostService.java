package com.shopmanagement.service;

import com.shopmanagement.dto.notification.NotificationRequest;
import com.shopmanagement.entity.LabourPost;
import com.shopmanagement.entity.LabourPost.LabourCategory;
import com.shopmanagement.entity.LabourPost.PostStatus;
import com.shopmanagement.entity.Notification;
import com.shopmanagement.entity.User;
import com.shopmanagement.repository.LabourPostRepository;
import com.shopmanagement.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;

@Service
@RequiredArgsConstructor
@Slf4j
public class LabourPostService {

    private final LabourPostRepository labourPostRepository;
    private final UserRepository userRepository;
    private final FileUploadService fileUploadService;
    private final NotificationService notificationService;
    private final EmailService emailService;
    private final SettingService settingService;
    private final PostModerationPolicy postModerationPolicy;
    private final PostImageOrderService postImageOrderService;
    private final UserPostLimitService userPostLimitService;
    private final PostPaymentService postPaymentService;
    private final GlobalPostLimitService globalPostLimitService;
    private final ObjectMapper objectMapper;
    private final PostSubscriptionService postSubscriptionService;

    @Transactional
    public LabourPost createPost(String name, String phone, String categoryStr,
                                  String experience, String location, String description,
                                  List<MultipartFile> images, String username,
                                  BigDecimal latitude, BigDecimal longitude) throws IOException {
        return createPost(name, phone, categoryStr, experience, location, description, images, username, latitude, longitude, null, false);
    }

    @Transactional
    public LabourPost createPost(String name, String phone, String categoryStr,
                                  String experience, String location, String description,
                                  List<MultipartFile> images, String username,
                                  BigDecimal latitude, BigDecimal longitude, Long paidTokenId, boolean isBanner) throws IOException {
        return createPost(name, phone, categoryStr, null, null, null, null, experience, location, description,
                images, username, latitude, longitude, paidTokenId, isBanner);
    }

    @Transactional
    public LabourPost createPost(String name, String phone, String categoryStr,
                                  String customCategory, BigDecimal ratePerDay, BigDecimal ratePerHour, String rateInfo,
                                  String experience, String location, String description,
                                  List<MultipartFile> images, String username,
                                  BigDecimal latitude, BigDecimal longitude, Long paidTokenId, boolean isBanner) throws IOException {
        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        // Check global post limit (1 free post across all modules)
        globalPostLimitService.checkGlobalPostLimit(user.getId(), paidTokenId);

        // Check post limit (user-specific override > global FeatureConfig limit)
        int postLimit = userPostLimitService.getEffectiveLimit(user.getId(), "LABOURS");
        if (postLimit > 0) {
            List<PostStatus> activeStatuses = List.of(PostStatus.PENDING_APPROVAL, PostStatus.APPROVED);
            long activeCount = labourPostRepository.countBySellerUserIdAndStatusIn(user.getId(), activeStatuses);
            if (activeCount >= postLimit) {
                if (paidTokenId == null) {
                    throw new RuntimeException("LIMIT_REACHED");
                }
                if (!postPaymentService.hasValidToken(paidTokenId, user.getId())) {
                    throw new RuntimeException("Invalid or expired payment token");
                }
            }
        }

        LabourCategory category;
        try {
            category = LabourCategory.valueOf(categoryStr.toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new RuntimeException("Invalid labour category: " + categoryStr);
        }

        String imageUrls = null;
        if (images != null && !images.isEmpty()) {
            List<String> uploadedUrls = new ArrayList<>();
            for (MultipartFile image : images) {
                if (image != null && !image.isEmpty()) {
                    uploadedUrls.add(fileUploadService.uploadFile(image, "labours"));
                }
            }
            if (!uploadedUrls.isEmpty()) {
                imageUrls = String.join(",", uploadedUrls);
            }
        }

        boolean autoApprove = Boolean.parseBoolean(
                settingService.getSettingValue("labour.post.auto_approve", "false"));

        LabourPost post = LabourPost.builder()
                .name(name)
                .phone(phone)
                .category(category)
                .customCategory(cleanCustomCategory(category, customCategory))
                .ratePerDay(cleanRate(ratePerDay))
                .ratePerHour(cleanRate(ratePerHour))
                .rateInfo(cleanOptional(rateInfo, 100))
                .experience(experience)
                .location(location)
                .description(description)
                .imageUrls(imageUrls)
                .latitude(latitude)
                .longitude(longitude)
                .sellerUserId(user.getId())
                .sellerName(user.getFullName())
                .status(autoApprove ? PostStatus.APPROVED : PostStatus.PENDING_APPROVAL)
                .isPaid(paidTokenId != null)
                .featured(isBanner)
                .build();

        // Set validity dates
        int durationDays = Integer.parseInt(
                settingService.getSettingValue("labour.post.duration_days", "30"));
        post.setValidFrom(LocalDateTime.now());
        if (durationDays > 0) {
            post.setValidTo(LocalDateTime.now().plusDays(durationDays));
        }

        // Balance day inheritance: free posts inherit remaining validity from most recently deleted post
        if (paidTokenId == null) {
            labourPostRepository.findTopBySellerUserIdAndStatusOrderByUpdatedAtDesc(
                    user.getId(), PostStatus.DELETED).ifPresent(deleted -> {
                if (deleted.getValidTo() != null && deleted.getValidTo().isAfter(LocalDateTime.now())) {
                    post.setValidTo(deleted.getValidTo());
                    log.info("Labour post inheriting balance days from deleted post id={}, validTo={}", deleted.getId(), deleted.getValidTo());
                }
            });
        }

        LabourPost saved = labourPostRepository.save(post);

        // Consume paid token if used
        if (paidTokenId != null) {
            postPaymentService.consumeToken(paidTokenId, user.getId(), saved.getId());
        }

        log.info("Labour post created: id={}, name={}, category={}, poster={}, autoApproved={}, paid={}, validTo={}",
                saved.getId(), name, category, username, autoApprove, paidTokenId != null, saved.getValidTo());

        if (autoApprove) {
            notifySellerPostStatus(saved, "Your labour listing for '" + saved.getName() + "' has been auto-approved and is now visible to others.");
            notifyCustomersNewPost(saved);
        } else {
            notifyAdminsNewPost(saved);
        }

        return saved;
    }

    /**
     * Public location search, scoped to the category the user is browsing when one
     * is selected. Matching is fuzzy (see LabourPostRepository.NORM_OPEN) so the
     * many English spellings of a Tamil town all find each other.
     *
     * @return the matching page, or null when the search text has no usable
     *         tokens (caller then falls back to the normal listing)
     */
    @Transactional(readOnly = true)
    public Page<LabourPost> searchByLocation(String search, String categoryStr, Pageable pageable) {
        String[] tokens = search == null ? new String[0]
                : Arrays.stream(search.trim().split("[^\\p{L}\\p{N}]+"))
                        .filter(t -> !t.isBlank())
                        .toArray(String[]::new);
        if (tokens.length == 0) {
            return null;
        }

        String category = null;
        if (categoryStr != null && !categoryStr.isBlank()) {
            try {
                category = LabourCategory.valueOf(categoryStr.trim().toUpperCase()).name();
            } catch (IllegalArgumentException e) {
                throw new RuntimeException("Invalid labour category: " + categoryStr);
            }
        }

        String[] statuses = getVisibleStatuses().stream().map(Enum::name).toArray(String[]::new);
        List<LabourPost> posts = labourPostRepository.searchVisibleByLocation(
                statuses, category, tokens, pageable.getPageSize(), (int) pageable.getOffset());
        long total = labourPostRepository.countVisibleByLocation(statuses, category, tokens);
        return new PageImpl<>(posts, pageable, total);
    }

    @Transactional(readOnly = true)
    public Page<LabourPost> getApprovedPosts(Pageable pageable, Double lat, Double lng, Double radiusKm) {
        List<PostStatus> visibleStatuses = getVisibleStatuses();

        if (lat != null && lng != null) {
            String[] statuses = visibleStatuses.stream().map(Enum::name).toArray(String[]::new);
            int limit = pageable.getPageSize();
            int offset = (int) pageable.getOffset();

            if (radiusKm != null) {
                List<LabourPost> posts = labourPostRepository.findNearbyPosts(statuses, lat, lng, radiusKm, limit, offset);
                long total = labourPostRepository.countNearbyPosts(statuses, lat, lng, radiusKm);
                return new PageImpl<>(posts, pageable, total);
            }

            // "All" - no radius cap, so include every approved post (even ones
            // without saved coordinates), nearest-first.
            List<LabourPost> posts = labourPostRepository.findAllSortedByDistance(statuses, lat, lng, limit, offset);
            long total = labourPostRepository.countByStatusIn(visibleStatuses);
            return new PageImpl<>(posts, pageable, total);
        }

        LocalDateTime cutoffDate = getCutoffDate();
        if (cutoffDate != null) {
            return labourPostRepository.findVisibleAfterFeaturedFirst(visibleStatuses, cutoffDate, pageable);
        }
        return labourPostRepository.findVisibleFeaturedFirst(visibleStatuses, pageable);
    }

    @Transactional(readOnly = true)
    public Page<LabourPost> getApprovedPostsByCategory(String categoryStr, Pageable pageable, Double lat, Double lng, Double radiusKm) {
        List<PostStatus> visibleStatuses = getVisibleStatuses();

        LabourCategory category;
        try {
            category = LabourCategory.valueOf(categoryStr.toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new RuntimeException("Invalid labour category: " + categoryStr);
        }

        if (lat != null && lng != null) {
            String[] statuses = visibleStatuses.stream().map(Enum::name).toArray(String[]::new);
            int limit = pageable.getPageSize();
            int offset = (int) pageable.getOffset();

            if (radiusKm != null) {
                List<LabourPost> posts = labourPostRepository.findNearbyPostsByCategory(statuses, category.name(), lat, lng, radiusKm, limit, offset);
                long total = labourPostRepository.countNearbyPostsByCategory(statuses, category.name(), lat, lng, radiusKm);
                return new PageImpl<>(posts, pageable, total);
            }

            // "All" - no radius cap, so include every approved post in this
            // category (even ones without saved coordinates), nearest-first.
            List<LabourPost> posts = labourPostRepository.findAllByCategorySortedByDistance(statuses, category.name(), lat, lng, limit, offset);
            long total = labourPostRepository.countByStatusInAndCategory(visibleStatuses, category);
            return new PageImpl<>(posts, pageable, total);
        }

        LocalDateTime cutoffDate = getCutoffDate();
        if (cutoffDate != null) {
            return labourPostRepository.findVisibleByCategoryAfterFeaturedFirst(visibleStatuses, category, cutoffDate, pageable);
        }
        return labourPostRepository.findVisibleByCategoryFeaturedFirst(visibleStatuses, category, pageable);
    }

    /** The typed trade only means something when the listed category is OTHER; drop it otherwise. */
    private static String cleanCustomCategory(LabourCategory category, String customCategory) {
        if (category != LabourCategory.OTHER) return null;
        return cleanOptional(customCategory, 100);
    }

    private static String cleanOptional(String value, int maxLength) {
        if (value == null) return null;
        String trimmed = value.trim();
        if (trimmed.isEmpty()) return null;
        return trimmed.length() > maxLength ? trimmed.substring(0, maxLength) : trimmed;
    }

    /** Zero or negative means "not quoted"; stored as null so cards hide it. */
    private static BigDecimal cleanRate(BigDecimal rate) {
        if (rate == null || rate.signum() <= 0) return null;
        return rate;
    }

    private static BigDecimal parseRate(Object value) {
        if (value == null) return null;
        String s = value.toString().replaceAll("[^0-9.]", "");
        if (s.isEmpty()) return null;
        try {
            return cleanRate(new BigDecimal(s));
        } catch (NumberFormatException e) {
            return null;
        }
    }

    private static void applyCustomCategoryAndRate(LabourPost post, Map<String, Object> updates) {
        if (updates.containsKey("customCategory")) {
            Object v = updates.get("customCategory");
            post.setCustomCategory(cleanCustomCategory(post.getCategory(), v != null ? v.toString() : null));
        } else if (post.getCategory() != LabourCategory.OTHER) {
            // Category was switched away from OTHER: the typed trade no longer applies.
            post.setCustomCategory(null);
        }
        if (updates.containsKey("ratePerDay")) post.setRatePerDay(parseRate(updates.get("ratePerDay")));
        if (updates.containsKey("ratePerHour")) post.setRatePerHour(parseRate(updates.get("ratePerHour")));
        if (updates.containsKey("rateInfo")) {
            Object v = updates.get("rateInfo");
            post.setRateInfo(cleanOptional(v != null ? v.toString() : null, 100));
        }
    }

    @Transactional(readOnly = true)
    public List<LabourPost> getMyPosts(String username) {
        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));
        return labourPostRepository.findBySellerUserIdAndStatusNotOrderByCreatedAtDesc(user.getId(), PostStatus.DELETED);
    }

    @Transactional(readOnly = true)
    public Page<LabourPost> getPendingPosts(Pageable pageable) {
        return labourPostRepository.findByStatusOrderByCreatedAtDesc(PostStatus.PENDING_APPROVAL, pageable);
    }

    @Transactional(readOnly = true)
    public Page<LabourPost> getReportedPosts(Pageable pageable) {
        // Exclude DELETED/REMOVED — once a reported post has been taken down there's
        // nothing left to review, so it shouldn't keep reappearing in the report queue.
        List<PostStatus> excluded = List.of(PostStatus.DELETED, PostStatus.REMOVED);
        return labourPostRepository.findByReportCountGreaterThanAndStatusNotInOrderByReportCountDesc(0, excluded, pageable);
    }

    @Transactional(readOnly = true)
    public Page<LabourPost> getAllPostsForAdmin(Pageable pageable, String search) {
        List<PostStatus> statuses = List.of(PostStatus.PENDING_APPROVAL, PostStatus.APPROVED, PostStatus.REJECTED, PostStatus.SOLD);
        if (search != null && !search.trim().isEmpty()) {
            return labourPostRepository.findByStatusInAndLocationContainingIgnoreCaseOrderByCreatedAtDesc(statuses, search.trim(), pageable);
        }
        return labourPostRepository.findByStatusInOrderByCreatedAtDesc(statuses, pageable);
    }

    @Transactional
    public LabourPost approvePost(Long id) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));
        post.setStatus(PostStatus.APPROVED);
        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post approved: id={}", id);

        notifySellerPostStatus(saved, "Your labour listing for '" + saved.getName() + "' has been approved and is now visible to others.");
        notifyCustomersNewPost(saved);

        return saved;
    }

    @Transactional
    public LabourPost rejectPost(Long id) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));
        post.setStatus(PostStatus.REJECTED);
        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post rejected: id={}", id);

        notifySellerPostStatus(saved, "Your labour listing for '" + saved.getName() + "' has been rejected by admin.");

        return saved;
    }

    @Transactional
    public LabourPost changePostStatus(Long id, String statusStr) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        PostStatus newStatus;
        try {
            newStatus = PostStatus.valueOf(statusStr.toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new RuntimeException("Invalid status: " + statusStr);
        }

        PostStatus oldStatus = post.getStatus();
        post.setStatus(newStatus);
        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post status changed: id={}, {} -> {}", id, oldStatus, newStatus);

        String message = getStatusChangeMessage(saved, newStatus);
        if (message != null) {
            notifySellerPostStatus(saved, message);
        }

        return saved;
    }

    private String getStatusChangeMessage(LabourPost post, PostStatus status) {
        switch (status) {
            case APPROVED:
                return "Your labour listing for '" + post.getName() + "' has been approved and is now visible to others.";
            case REJECTED:
                return "Your labour listing for '" + post.getName() + "' has been rejected by admin.";
            case HOLD:
                return "Your labour listing for '" + post.getName() + "' has been put on hold by admin.";
            case HIDDEN:
                return "Your labour listing for '" + post.getName() + "' has been hidden by admin.";
            case CORRECTION_REQUIRED:
                return "Your labour listing for '" + post.getName() + "' needs correction. Please update and resubmit.";
            case REMOVED:
                return "Your labour listing for '" + post.getName() + "' has been removed by admin.";
            default:
                return null;
        }
    }

    @Transactional
    public LabourPost markAsUnavailable(Long id, String username) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        if (!post.getSellerUserId().equals(user.getId())) {
            throw new RuntimeException("Only the poster can mark a listing as unavailable");
        }

        post.setStatus(PostStatus.SOLD);
        log.info("Labour post marked as unavailable: id={}", id);
        return labourPostRepository.save(post);
    }

    @Transactional
    public LabourPost markAsAvailable(Long id, String username) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        if (!post.getSellerUserId().equals(user.getId())) {
            throw new RuntimeException("Only the poster can mark a listing as available");
        }

        post.setStatus(PostStatus.APPROVED);
        log.info("Labour post marked as available: id={}", id);
        return labourPostRepository.save(post);
    }

    @Transactional
    public void deletePost(Long id, String username, boolean isAdmin) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        if (!isAdmin) {
            User user = userRepository.findByUsername(username)
                    .orElseThrow(() -> new RuntimeException("User not found"));
            if (!post.getSellerUserId().equals(user.getId())) {
                throw new RuntimeException("Only the poster or admin can delete a listing");
            }
        }

        // Delete image files before soft-deleting
        if (post.getImageUrls() != null && !post.getImageUrls().isEmpty()) {
            for (String url : post.getImageUrls().split(",")) {
                if (!url.trim().isEmpty()) {
                    fileUploadService.deleteFile(url.trim());
                }
            }
        }

        post.setStatus(PostStatus.DELETED);
        postSubscriptionService.cancelSubscriptionForPost(id);
        labourPostRepository.save(post);
        log.info("Labour post soft-deleted: id={}, validTo={}", id, post.getValidTo());
    }

    @Transactional(readOnly = true)
    public LabourPost getPostById(Long id) {
        return labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));
    }

    @Transactional
    public void reportPost(Long postId, String reason, String details, String username) {
        LabourPost post = labourPostRepository.findById(postId)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        int newCount = (post.getReportCount() != null ? post.getReportCount() : 0) + 1;
        post.setReportCount(newCount);

        int reportThreshold = Integer.parseInt(
                settingService.getSettingValue("labour.post.report_threshold", "3"));
        if (newCount >= reportThreshold && post.getStatus() == PostStatus.APPROVED) {
            post.setStatus(PostStatus.FLAGGED);
            log.warn("Labour post auto-flagged due to {} reports: id={}, name={}", newCount, postId, post.getName());
            notifyAdminsFlaggedPost(post, newCount);
        }

        labourPostRepository.save(post);
        log.info("Labour post reported: id={}, reason={}, reportCount={}", postId, reason, newCount);

        notifyOwnerPostReported(post, newCount);
    }

    @Transactional
    public LabourPost adminUpdatePost(Long id, Map<String, Object> updates) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        if (updates.containsKey("name")) post.setName((String) updates.get("name"));
        if (updates.containsKey("phone")) post.setPhone((String) updates.get("phone"));
        if (updates.containsKey("category")) {
            try {
                post.setCategory(LabourCategory.valueOf(((String) updates.get("category")).toUpperCase()));
            } catch (IllegalArgumentException e) {
                throw new RuntimeException("Invalid labour category: " + updates.get("category"));
            }
        }
        if (updates.containsKey("experience")) post.setExperience((String) updates.get("experience"));
        if (updates.containsKey("location")) post.setLocation((String) updates.get("location"));
        if (updates.containsKey("description")) post.setDescription((String) updates.get("description"));
        applyCustomCategoryAndRate(post, updates);

        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post admin-updated: id={}", id);
        return saved;
    }

    @Transactional
    public LabourPost adminUpdateImages(Long id, List<String> keepImageUrls, List<MultipartFile> newImages) throws IOException {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        List<String> finalUrls = postImageOrderService.resolveOrderedImages(
                post.getImageUrls(), keepImageUrls, newImages, "labours");

        post.setImageUrls(postImageOrderService.toCsv(finalUrls));
        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post images admin-updated: id={}, imageCount={}", id, finalUrls.size());
        return saved;
    }

    @Transactional
    public LabourPost userUpdateImages(Long id, List<String> keepImageUrls, List<MultipartFile> newImages, String username) throws IOException {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        if (!post.getSellerUserId().equals(user.getId())) {
            throw new RuntimeException("You can only edit your own posts");
        }

        if (post.getStatus() == PostStatus.DELETED || post.getStatus() == PostStatus.REJECTED) {
            throw new RuntimeException("Deleted or rejected posts cannot be edited");
        }

        List<String> finalUrls = postImageOrderService.resolveOrderedImages(
                post.getImageUrls(), keepImageUrls, newImages, "labours");
        post.setImageUrls(postImageOrderService.toCsv(finalUrls));

        post.setStatus(postModerationPolicy.editKeepsApproval("labour")
                ? PostStatus.APPROVED : PostStatus.PENDING_APPROVAL);

        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post images user-updated: id={}, userId={}, imageCount={}", id, user.getId(), finalUrls.size());
        return saved;
    }

    @Transactional
    public LabourPost userEditPost(Long id, Map<String, Object> updates, String username) {
        LabourPost post = labourPostRepository.findById(id)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        if (!post.getSellerUserId().equals(user.getId())) {
            throw new RuntimeException("You can only edit your own posts");
        }

        if (post.getStatus() == PostStatus.DELETED || post.getStatus() == PostStatus.REJECTED) {
            throw new RuntimeException("Deleted or rejected posts cannot be edited");
        }

        if (updates.containsKey("name")) post.setName((String) updates.get("name"));
        if (updates.containsKey("phone")) post.setPhone((String) updates.get("phone"));
        if (updates.containsKey("category")) {
            try {
                post.setCategory(LabourCategory.valueOf(((String) updates.get("category")).toUpperCase()));
            } catch (IllegalArgumentException e) {
                throw new RuntimeException("Invalid labour category: " + updates.get("category"));
            }
        }
        if (updates.containsKey("experience")) post.setExperience((String) updates.get("experience"));
        if (updates.containsKey("location")) post.setLocation((String) updates.get("location"));
        if (updates.containsKey("description")) post.setDescription((String) updates.get("description"));
        applyCustomCategoryAndRate(post, updates);

        post.setStatus(postModerationPolicy.editKeepsApproval("labour")
                ? PostStatus.APPROVED : PostStatus.PENDING_APPROVAL);

        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post user-edited: id={}, userId={}", id, user.getId());
        return saved;
    }

    @Transactional
    public LabourPost renewPost(Long postId, Long paidTokenId, String username) {
        LabourPost post = labourPostRepository.findById(postId)
                .orElseThrow(() -> new RuntimeException("Post not found"));

        User user = userRepository.findByUsername(username)
                .orElseThrow(() -> new RuntimeException("User not found"));

        if (!post.getSellerUserId().equals(user.getId())) {
            throw new RuntimeException("Only the seller can renew a post");
        }

        if (paidTokenId != null) {
            if (!postPaymentService.hasValidToken(paidTokenId, user.getId())) {
                throw new RuntimeException("Invalid or expired payment token");
            }
            postPaymentService.consumeToken(paidTokenId, user.getId(), post.getId());
        }

        postModerationPolicy.assertRenewable(post.getStatus());
        int durationDays = Integer.parseInt(
                settingService.getSettingValue("labour.post.duration_days", "30"));

        post.setValidFrom(LocalDateTime.now());
        post.setValidTo(durationDays > 0 ? LocalDateTime.now().plusDays(durationDays) : null);
        post.setExpiryReminderSent(false);
        post.setStatus(postModerationPolicy.renewToApproved(post.getStatus(), "labour")
                ? PostStatus.APPROVED : PostStatus.PENDING_APPROVAL);

        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post renewed: id={}, newValidTo={}", postId, saved.getValidTo());
        return saved;
    }

    // ---- Notification helpers ----

    private List<Long> getAdminUserIds() {
        List<Long> adminIds = new ArrayList<>();
        userRepository.findByRole(User.UserRole.ADMIN)
                .forEach(u -> adminIds.add(u.getId()));
        userRepository.findByRole(User.UserRole.SUPER_ADMIN)
                .forEach(u -> adminIds.add(u.getId()));
        return adminIds;
    }

    private void notifyAdminsNewPost(LabourPost post) {
        try {
            List<Long> adminIds = getAdminUserIds();
            if (adminIds.isEmpty()) return;

            NotificationRequest request = NotificationRequest.builder()
                    .title("New Labour Listing")
                    .message("'" + post.getName() + "' (" + post.getCategory() + ") by " + post.getSellerName() + " is pending approval.")
                    .type(Notification.NotificationType.ANNOUNCEMENT)
                    .priority(Notification.NotificationPriority.HIGH)
                    .recipientIds(adminIds)
                    .recipientType(Notification.RecipientType.ADMIN)
                    .referenceId(post.getId())
                    .referenceType("LABOUR_POST")
                    .actionUrl("/admin/labours")
                    .actionText("Review Listing")
                    .icon("construction")
                    .category("LABOURS")
                    .sendPush(true)
                    .build();

            notificationService.createNotification(request);
            log.info("Admin notification sent for new labour post: id={}", post.getId());
        } catch (Exception e) {
            log.error("Failed to send admin notification for labour post: {}", post.getId(), e);
        }
    }

    private void notifySellerPostStatus(LabourPost post, String message) {
        try {
            NotificationRequest request = NotificationRequest.builder()
                    .title("Labour Listing Update")
                    .message(message)
                    .type(Notification.NotificationType.INFO)
                    .priority(Notification.NotificationPriority.MEDIUM)
                    .recipientId(post.getSellerUserId())
                    .recipientType(Notification.RecipientType.USER)
                    .referenceId(post.getId())
                    .referenceType("LABOUR_POST")
                    .actionUrl("/labours/my-posts")
                    .actionText("View Listing")
                    .icon("construction")
                    .category("LABOURS")
                    .sendPush(true)
                    .build();

            notificationService.createNotification(request);
            log.info("Seller notification sent for labour post: id={}, seller={}", post.getId(), post.getSellerUserId());
        } catch (Exception e) {
            log.error("Failed to send seller notification for labour post: {}", post.getId(), e);
        }
    }

    private List<PostStatus> getVisibleStatuses() {
        String json = settingService.getSettingValue("labour.post.visible_statuses", "[\"APPROVED\"]");
        try {
            List<String> statusStrings = objectMapper.readValue(json, new TypeReference<List<String>>() {});
            return statusStrings.stream()
                    .map(s -> PostStatus.valueOf(s.toUpperCase()))
                    .collect(Collectors.toList());
        } catch (Exception e) {
            log.warn("Failed to parse labour visible_statuses setting, defaulting to APPROVED: {}", e.getMessage());
            return List.of(PostStatus.APPROVED);
        }
    }

    private LocalDateTime getCutoffDate() {
        int durationDays = Integer.parseInt(
                settingService.getSettingValue("labour.post.duration_days", "30"));
        if (durationDays <= 0) {
            return null;
        }
        return LocalDateTime.now().minusDays(durationDays);
    }

    private void notifyCustomersNewPost(LabourPost post) {
        try {
            Double lat = null, lng = null;
            if (post.getLatitude() != null && post.getLongitude() != null) {
                lat = post.getLatitude().doubleValue();
                lng = post.getLongitude().doubleValue();
            } else {
                User seller = userRepository.findById(post.getSellerUserId()).orElse(null);
                if (seller != null && seller.getCurrentLatitude() != null && seller.getCurrentLongitude() != null) {
                    lat = seller.getCurrentLatitude();
                    lng = seller.getCurrentLongitude();
                }
            }
            if (lat == null || lng == null) {
                log.info("Skipping location-based notification for labour post {}: no location", post.getId());
                return;
            }

            double radiusKm = Double.parseDouble(
                    settingService.getSettingValue("notification.radius_km", "50"));

            List<User> nearbyCustomers = userRepository.findNearbyCustomers(lat, lng, radiusKm);
            if (nearbyCustomers.isEmpty()) return;

            List<Long> recipientIds = nearbyCustomers.stream()
                    .map(User::getId).collect(Collectors.toList());

            NotificationRequest request = NotificationRequest.builder()
                    .title("New Labour Service Available!")
                    .message(post.getName() + " - Check it out on NammaOoru")
                    .type(Notification.NotificationType.PROMOTION)
                    .priority(Notification.NotificationPriority.MEDIUM)
                    .recipientType(Notification.RecipientType.ALL_CUSTOMERS)
                    .sendPush(true)
                    .sendEmail(false)
                    .build();

            notificationService.sendNotificationToUsers(request, recipientIds);
            log.info("New labour post notification sent to {} nearby customers", recipientIds.size());
        } catch (Exception e) {
            log.error("Failed to send new post notification for labour post: {}", post.getId(), e);
        }
    }

    private void notifyOwnerPostReported(LabourPost post, int reportCount) {
        try {
            NotificationRequest request = NotificationRequest.builder()
                    .title("Your post has been reported")
                    .message("Your listing \"" + post.getName() + "\" has received " + reportCount + " report(s). Please review it.")
                    .type(Notification.NotificationType.WARNING)
                    .priority(Notification.NotificationPriority.HIGH)
                    .recipientId(post.getSellerUserId())
                    .recipientType(Notification.RecipientType.USER)
                    .referenceId(post.getId())
                    .referenceType("POST_REPORT")
                    .sendPush(true)
                    .sendEmail(false)
                    .build();

            notificationService.createNotification(request);

            User owner = userRepository.findById(post.getSellerUserId()).orElse(null);
            if (owner != null && owner.getEmail() != null) {
                emailService.sendPostReportedEmail(owner.getEmail(), owner.getFullName(),
                        post.getName(), "Labour", reportCount);
            }
            log.info("Post owner notified about report for labour post: id={}", post.getId());
        } catch (Exception e) {
            log.error("Failed to notify post owner about report for labour post: {}", post.getId(), e);
        }
    }

    @Transactional
    public LabourPost toggleFeatured(Long postId) {
        LabourPost post = labourPostRepository.findById(postId)
                .orElseThrow(() -> new RuntimeException("Post not found"));
        post.setFeatured(!Boolean.TRUE.equals(post.getFeatured()));
        LabourPost saved = labourPostRepository.save(post);
        log.info("Labour post featured toggled: id={}, featured={}", postId, saved.getFeatured());
        return saved;
    }

    private void notifyAdminsFlaggedPost(LabourPost post, int reportCount) {
        try {
            List<Long> adminIds = getAdminUserIds();
            if (adminIds.isEmpty()) return;

            NotificationRequest request = NotificationRequest.builder()
                    .title("Labour Listing Flagged")
                    .message("'" + post.getName() + "' has been auto-flagged with " + reportCount + " reports. Please review.")
                    .type(Notification.NotificationType.WARNING)
                    .priority(Notification.NotificationPriority.URGENT)
                    .recipientIds(adminIds)
                    .recipientType(Notification.RecipientType.ADMIN)
                    .referenceId(post.getId())
                    .referenceType("LABOUR_POST")
                    .actionUrl("/admin/labours")
                    .actionText("Review Listing")
                    .icon("alert-triangle")
                    .category("LABOURS")
                    .sendPush(true)
                    .build();

            notificationService.createNotification(request);
            log.info("Admin notification sent for flagged labour post: id={}, reports={}", post.getId(), reportCount);
        } catch (Exception e) {
            log.error("Failed to send admin notification for flagged labour post: {}", post.getId(), e);
        }
    }
}
