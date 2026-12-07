package com.shopmanagement.service;

import com.shopmanagement.dto.ContactViewRequest;
import com.shopmanagement.entity.ContactView;
import com.shopmanagement.entity.User;
import com.shopmanagement.entity.UserFcmToken;
import com.shopmanagement.repository.ContactViewRepository;
import com.shopmanagement.repository.UserFcmTokenRepository;
import com.shopmanagement.repository.UserRepository;
import jakarta.persistence.EntityManager;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Service
@RequiredArgsConstructor
@Slf4j
public class ContactViewService {

    private final ContactViewRepository contactViewRepository;
    private final UserRepository userRepository;
    private final UserFcmTokenRepository userFcmTokenRepository;
    private final FirebaseNotificationService firebaseNotificationService;
    private final EntityManager entityManager;

    public static final String TYPE_CONTACT = "CONTACT";
    public static final String TYPE_VIEW = "VIEW";

    /** The app's different spellings of a post type -> the one code stored in contact_views. */
    private static final Map<String, String> TYPE_ALIASES = Map.ofEntries(
            Map.entry("FARM_PRODUCTS", "FARMER"),
            Map.entry("FARMER_PRODUCTS", "FARMER"),
            Map.entry("LABOURS", "LABOUR"),
            Map.entry("TRAVELS", "TRAVEL"),
            Map.entry("PARCELS", "PARCEL"),
            Map.entry("PARCEL_SERVICE", "PARCEL"),
            Map.entry("LOCAL_SHOPS", "LOCAL_SHOP"),
            Map.entry("JOB", "JOBS"));

    /** Stored post type -> JPQL that returns the post owner's user id. */
    private static final Map<String, String> OWNER_QUERIES = Map.ofEntries(
            Map.entry("MARKETPLACE", "SELECT p.sellerUserId FROM MarketplacePost p WHERE p.id = :id"),
            Map.entry("FARMER", "SELECT p.sellerUserId FROM FarmerProduct p WHERE p.id = :id"),
            Map.entry("LABOUR", "SELECT p.sellerUserId FROM LabourPost p WHERE p.id = :id"),
            Map.entry("TRAVEL", "SELECT p.sellerUserId FROM TravelPost p WHERE p.id = :id"),
            Map.entry("PARCEL", "SELECT p.sellerUserId FROM ParcelServicePost p WHERE p.id = :id"),
            Map.entry("RENTAL", "SELECT p.sellerUserId FROM RentalPost p WHERE p.id = :id"),
            Map.entry("REAL_ESTATE", "SELECT p.ownerUserId FROM RealEstatePost p WHERE p.id = :id"),
            Map.entry("WOMENS_CORNER", "SELECT p.sellerUserId FROM WomensCornerPost p WHERE p.id = :id"),
            Map.entry("LOCAL_SHOP", "SELECT p.sellerUserId FROM LocalShopPost p WHERE p.id = :id"),
            Map.entry("JOBS", "SELECT p.sellerUserId FROM JobPost p WHERE p.id = :id"));

    public static String normalizePostType(String postType) {
        if (postType == null) return "";
        String upper = postType.trim().toUpperCase();
        return TYPE_ALIASES.getOrDefault(upper, upper);
    }

    /** Who owns this post, read from the post itself rather than trusted from the client. */
    private Long resolveOwner(String postType, Long postId) {
        String jpql = OWNER_QUERIES.get(postType);
        if (jpql == null || postId == null) return null;
        try {
            List<Long> owners = entityManager.createQuery(jpql, Long.class)
                    .setParameter("id", postId).setMaxResults(1).getResultList();
            return owners.isEmpty() ? null : owners.get(0);
        } catch (Exception e) {
            log.warn("Could not resolve owner of {} post {}: {}", postType, postId, e.getMessage());
            return null;
        }
    }

    /**
     * Logs a Call tap (CONTACT) or a post open (VIEW). Returns null when a VIEW is not worth
     * recording: the owner looking at their own post, or the same person again within a day.
     */
    @Transactional
    public ContactView logView(Long viewerUserId, ContactViewRequest req) {
        String postType = normalizePostType(req.getPostType());
        String viewType = TYPE_VIEW.equalsIgnoreCase(req.getViewType()) ? TYPE_VIEW : TYPE_CONTACT;
        Long ownerUserId = resolveOwner(postType, req.getPostId());
        if (ownerUserId == null) ownerUserId = req.getOwnerUserId();

        if (TYPE_VIEW.equals(viewType)) {
            if (req.getPostId() == null || ownerUserId == null || ownerUserId.equals(viewerUserId)) return null;
            if (contactViewRepository.existsByViewerUserIdAndPostTypeAndPostIdAndViewTypeAndViewedAtAfter(
                    viewerUserId, postType, req.getPostId(), TYPE_VIEW, LocalDateTime.now().minusHours(24))) {
                return null;
            }
        }

        String viewerName = null;
        String viewerPhone = null;

        try {
            User viewer = userRepository.findById(viewerUserId).orElse(null);
            if (viewer != null) {
                String firstName = viewer.getFirstName() != null ? viewer.getFirstName() : "";
                String lastName = viewer.getLastName() != null ? viewer.getLastName() : "";
                viewerName = (firstName + " " + lastName).trim();
                if (viewerName.isEmpty()) {
                    viewerName = viewer.getUsername();
                }
                viewerPhone = viewer.getMobileNumber();
            }
        } catch (Exception e) {
            log.warn("Could not fetch viewer details for userId {}: {}", viewerUserId, e.getMessage());
        }

        ContactView contactView = ContactView.builder()
                .viewerUserId(viewerUserId)
                .viewerName(viewerName)
                .viewerPhone(viewerPhone)
                .postType(postType)
                .postId(req.getPostId())
                .viewType(viewType)
                .ownerUserId(ownerUserId)
                .postTitle(req.getPostTitle())
                .sellerPhone(req.getSellerPhone())
                .build();

        ContactView saved = contactViewRepository.save(contactView);

        // Push the owner only for a Call tap; a plain post open stays silent.
        if (TYPE_CONTACT.equals(viewType) && ownerUserId != null && !ownerUserId.equals(viewerUserId)) {
            try {
                List<UserFcmToken> tokens = userFcmTokenRepository.findActiveTokensByUserId(ownerUserId);
                String title = "உங்கள் தொலைபேசி எண் பார்க்கப்பட்டது";
                String body = (viewerName != null ? viewerName : "ஒருவர்") + " உங்கள் தொலைபேசி எண்ணை பார்த்தார்";
                Map<String, String> data = Map.of(
                    "type", "CONTACT_VIEWED",
                    "postType", postType,
                    "postId", req.getPostId() != null ? req.getPostId().toString() : ""
                );
                for (UserFcmToken token : tokens) {
                    firebaseNotificationService.sendNotificationWithData(title, body, token.getFcmToken(), data);
                }
            } catch (Exception e) {
                log.warn("Failed to send contact view notification to owner {}: {}", ownerUserId, e.getMessage());
            }
        }

        return saved;
    }

    /** Admin "Contact Views" page: Call taps only. */
    public Page<ContactView> getAll(Pageable pageable) {
        return contactViewRepository.findByViewTypeOrderByViewedAtDesc(TYPE_CONTACT, pageable);
    }

    public List<ContactView> getByPost(String postType, Long postId) {
        return contactViewRepository.findByPostTypeAndPostIdAndViewTypeOrderByViewedAtDesc(
                normalizePostType(postType), postId, TYPE_CONTACT);
    }

    /** One row per post of this owner that anyone has viewed: how many people viewed, how many called. */
    public List<Map<String, Object>> getOwnerSummary(Long ownerUserId) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (Object[] row : contactViewRepository.summarizeByOwner(ownerUserId)) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("postType", row[0]);
            m.put("postId", row[1]);
            m.put("viewers", ((Number) row[2]).longValue());
            m.put("callers", ((Number) row[3]).longValue());
            out.add(m);
        }
        return out;
    }

    /**
     * Who viewed one post, for its owner. Filtering on owner_user_id is the ownership check:
     * asking about a post that belongs to someone else returns nobody.
     * One entry per person, newest first. The phone number is included only for people who
     * tapped Call; someone who merely opened the post has not offered their number.
     */
    public Map<String, Object> getOwnerPostViewers(Long ownerUserId, String postType, Long postId) {
        List<ContactView> rows = contactViewRepository
                .findByOwnerUserIdAndPostTypeAndPostIdOrderByViewedAtDesc(ownerUserId, normalizePostType(postType), postId);

        Map<Long, Map<String, Object>> byViewer = new LinkedHashMap<>();
        for (ContactView row : rows) {
            if (ownerUserId.equals(row.getViewerUserId())) continue;
            Map<String, Object> v = byViewer.get(row.getViewerUserId());
            if (v == null) {
                v = new LinkedHashMap<>();
                v.put("viewerUserId", row.getViewerUserId());
                v.put("viewerName", row.getViewerName());
                v.put("viewerPhone", null);
                v.put("called", false);
                v.put("lastViewedAt", row.getViewedAt()); // rows are newest first
                byViewer.put(row.getViewerUserId(), v);
            }
            if (TYPE_CONTACT.equals(row.getViewType())) {
                v.put("called", true);
                if (v.get("viewerPhone") == null) v.put("viewerPhone", row.getViewerPhone());
            }
        }

        long callers = byViewer.values().stream().filter(v -> Boolean.TRUE.equals(v.get("called"))).count();
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("viewers", byViewer.size());
        result.put("callers", callers);
        result.put("people", new ArrayList<>(byViewer.values()));
        return result;
    }

    @Transactional
    public void blockUser(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new RuntimeException("User not found with id: " + userId));
        user.setStatus(User.UserStatus.SUSPENDED);
        user.setIsActive(false);
        userRepository.save(user);
        log.info("User {} blocked (status=SUSPENDED, isActive=false)", userId);
    }
}
