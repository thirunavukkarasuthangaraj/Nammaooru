package com.shopmanagement.shop.service;

import com.shopmanagement.entity.User;
import com.shopmanagement.repository.UserRepository;
import com.shopmanagement.shop.entity.ShopVisit;
import com.shopmanagement.shop.repository.ShopVisitRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;

@Service
@RequiredArgsConstructor
@Slf4j
public class ShopVisitService {

    private final ShopVisitRepository shopVisitRepository;
    private final UserRepository userRepository;

    /** Records that the current customer (or a guest) opened this shop. */
    public void recordVisit(Long shopId, boolean openedWebsite) {
        ShopVisit visit = ShopVisit.builder()
                .shopId(shopId)
                .openedWebsite(openedWebsite)
                .build();

        currentUser().ifPresent(user -> {
            visit.setUserId(user.getId());
            visit.setVisitorPhone(user.getMobileNumber());
            String name = ((user.getFirstName() != null ? user.getFirstName() : "") + " "
                    + (user.getLastName() != null ? user.getLastName() : "")).trim();
            visit.setVisitorName(name.isEmpty() ? user.getUsername() : name);
        });

        shopVisitRepository.save(visit);
    }

    /** Totals plus one page of the newest visits, for the admin's shop screen. */
    public Map<String, Object> getHistory(Long shopId, int page, int size) {
        Page<ShopVisit> visits = shopVisitRepository.findByShopIdOrderByVisitedAtDesc(
                shopId, PageRequest.of(page, Math.min(Math.max(size, 1), 200)));

        Map<String, Object> result = new LinkedHashMap<>();
        result.put("total", shopVisitRepository.countByShopId(shopId));
        result.put("websiteOpens", shopVisitRepository.countByShopIdAndOpenedWebsiteTrue(shopId));
        result.put("today", shopVisitRepository.countByShopIdAndVisitedAtGreaterThanEqual(
                shopId, LocalDate.now().atStartOfDay()));
        result.put("last7Days", shopVisitRepository.countByShopIdAndVisitedAtGreaterThanEqual(
                shopId, LocalDate.now().minusDays(6).atStartOfDay()));
        result.put("uniqueVisitors", shopVisitRepository.countDistinctVisitors(shopId));
        result.put("visits", visits.getContent());
        result.put("page", visits.getNumber());
        result.put("hasMore", visits.hasNext());
        return result;
    }

    private Optional<User> currentUser() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication == null || !authentication.isAuthenticated()
                || "anonymousUser".equals(authentication.getName())) {
            return Optional.empty();
        }
        String name = authentication.getName();
        Optional<User> user = userRepository.findByUsername(name);
        if (user.isEmpty()) user = userRepository.findByEmail(name);
        if (user.isEmpty()) user = userRepository.findByMobileNumber(name);
        return user;
    }
}
