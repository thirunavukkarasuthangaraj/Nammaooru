package com.shopmanagement.service;

import com.shopmanagement.dto.food.FoodDtos.ItemInput;
import com.shopmanagement.dto.food.FoodDtos.Menu;
import com.shopmanagement.dto.food.FoodDtos.OrderLine;
import com.shopmanagement.dto.food.FoodDtos.OrderView;
import com.shopmanagement.dto.food.FoodDtos.Pack;
import com.shopmanagement.dto.food.FoodDtos.PackLine;
import com.shopmanagement.dto.food.FoodDtos.PerHeadItem;
import com.shopmanagement.dto.food.FoodDtos.PlaceOrderRequest;
import com.shopmanagement.dto.food.FoodDtos.Plan;
import com.shopmanagement.dto.food.FoodDtos.SaveMenuRequest;
import com.shopmanagement.dto.food.FoodDtos.StatusUpdate;
import com.shopmanagement.dto.food.FoodDtos.Tier;
import com.shopmanagement.entity.Customer;
import com.shopmanagement.entity.FoodMenuItem;
import com.shopmanagement.entity.FoodMenuItem.Kind;
import com.shopmanagement.entity.FoodMenuSettings;
import com.shopmanagement.entity.FoodOrder;
import com.shopmanagement.entity.FoodOrderLine;
import com.shopmanagement.entity.FoodPriceTier;
import com.shopmanagement.entity.User;
import com.shopmanagement.entity.UserFcmToken;
import com.shopmanagement.repository.CustomerRepository;
import com.shopmanagement.repository.FoodMenuItemRepository;
import com.shopmanagement.repository.FoodMenuSettingsRepository;
import com.shopmanagement.repository.FoodOrderRepository;
import com.shopmanagement.repository.FoodPriceTierRepository;
import com.shopmanagement.repository.UserFcmTokenRepository;
import com.shopmanagement.repository.UserRepository;
import com.shopmanagement.shop.entity.Shop;
import com.shopmanagement.shop.repository.ShopRepository;
import com.shopmanagement.shop.service.ShopService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.authentication.AnonymousAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Bulk food ordering: a shop's menu of packs and function meals, and the orders placed
 * against it.
 *
 * Every price is worked out here from the saved menu. The total the app sends is only
 * compared and logged: a customer's phone must never be the thing that sets the price.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class FoodOrderingService {

    /** A request the caller can fix. The message is shown to them as written. */
    public static class Rejected extends RuntimeException {
        public Rejected(String message) {
            super(message);
        }
    }

    /** The caller is not allowed to do this. */
    public static class Forbidden extends RuntimeException {
        public Forbidden(String message) {
            super(message);
        }
    }

    private static final Set<String> DELIVERY_TYPES = Set.of("HOME_DELIVERY", "SELF_PICKUP");
    private static final int MAX_GUESTS = 5000;
    private static final int MAX_PACKS_PER_LINE = 99;
    private static final BigDecimal HUNDRED = BigDecimal.valueOf(100);
    private static final DateTimeFormatter WHEN = DateTimeFormatter.ofPattern("d MMM, h:mm a");

    private final FoodMenuSettingsRepository settingsRepository;
    private final FoodMenuItemRepository itemRepository;
    private final FoodPriceTierRepository tierRepository;
    private final FoodOrderRepository orderRepository;
    private final ShopRepository shopRepository;
    private final ShopService shopService;
    private final UserRepository userRepository;
    private final CustomerRepository customerRepository;
    private final UserFcmTokenRepository userFcmTokenRepository;
    private final FirebaseNotificationService firebaseNotificationService;

    // =========================================================================== menu

    /**
     * The menu a customer sees. A shop that has not switched food ordering on returns an
     * empty, disabled menu rather than an error, so the app can simply hide the entry.
     */
    @Transactional(readOnly = true)
    public Menu getCustomerMenu(Long shopId) {
        Optional<FoodMenuSettings> settings = settingsRepository.findById(shopId);
        if (settings.isEmpty() || !Boolean.TRUE.equals(settings.get().getEnabled())) {
            return emptyMenu(settings.orElse(null));
        }
        return buildMenu(shopId, settings.get());
    }

    /** The menu as the shop edits it: returned even while food ordering is switched off. */
    @Transactional(readOnly = true)
    public Menu getMenuForManagement(Long shopId, Authentication auth) {
        assertCanManage(shopId, auth);
        Optional<FoodMenuSettings> settings = settingsRepository.findById(shopId);
        return settings.map(s -> buildMenu(shopId, s)).orElseGet(() -> emptyMenu(null));
    }

    private Menu emptyMenu(FoodMenuSettings s) {
        FoodMenuSettings d = s != null ? s : new FoodMenuSettings();
        return new Menu(false, List.of(), List.of(), List.of(), List.of(), List.of(),
                d.getPackNoticeHours(), d.getFunctionNoticeHours(),
                d.getMinFunctionGuests(), d.getMaxDaysAhead());
    }

    private Menu buildMenu(Long shopId, FoodMenuSettings s) {
        List<FoodMenuItem> items =
                itemRepository.findByShopIdAndIsActiveTrueOrderByDisplayOrderAscIdAsc(shopId);

        List<Pack> packs = new ArrayList<>();
        List<Plan> plans = new ArrayList<>();
        List<PerHeadItem> dishes = new ArrayList<>();
        List<PerHeadItem> addOns = new ArrayList<>();

        for (FoodMenuItem i : items) {
            switch (i.getKind()) {
                case PACK -> packs.add(new Pack(i.getId(), i.getName(), i.getNameTamil(),
                        i.getDescription(), i.getCategory(), i.getServes(), i.getPrice(),
                        i.getEmoji(), i.getImageUrl(), splitLines(i.getIncludedItems())));
                case PLAN -> plans.add(new Plan(i.getId(), i.getName(), i.getNameTamil(),
                        i.getDescription(), i.getPrice(), splitLines(i.getIncludedItems()),
                        Boolean.TRUE.equals(i.getPopular()), i.getEmoji(), i.getImageUrl()));
                case DISH -> dishes.add(perHead(i));
                case ADDON -> addOns.add(perHead(i));
            }
        }

        List<Tier> tiers = tierRepository.findByShopIdOrderByMinGuestsAsc(shopId).stream()
                .map(t -> new Tier(t.getMinGuests(), t.getPercentOff()))
                .toList();

        return new Menu(Boolean.TRUE.equals(s.getEnabled()), packs, plans, dishes, addOns,
                tiers, s.getPackNoticeHours(), s.getFunctionNoticeHours(),
                s.getMinFunctionGuests(), s.getMaxDaysAhead());
    }

    private PerHeadItem perHead(FoodMenuItem i) {
        return new PerHeadItem(i.getId(), i.getName(), i.getNameTamil(), i.getPrice(),
                i.getEmoji(), i.getImageUrl());
    }

    private static List<String> splitLines(String text) {
        if (text == null || text.isBlank()) return List.of();
        return Arrays.stream(text.split("\n"))
                .map(String::trim)
                .filter(s -> !s.isEmpty())
                .toList();
    }

    /**
     * Save the whole menu at once. A line with an id is changed, a line without one is
     * added, and any existing line left out is switched off. Nothing is deleted, so
     * orders already placed keep pointing at something real.
     */
    @Transactional
    public Menu saveMenu(Long shopId, SaveMenuRequest request, Authentication auth) {
        assertCanManage(shopId, auth);
        if (!shopRepository.existsById(shopId)) throw new Rejected("Shop not found");
        if (request == null) throw new Rejected("Nothing to save");

        FoodMenuSettings settings = settingsRepository.findById(shopId)
                .orElseGet(() -> FoodMenuSettings.builder().shopId(shopId).build());
        if (request.enabled() != null) settings.setEnabled(request.enabled());
        if (request.packNoticeHours() != null) {
            settings.setPackNoticeHours(inRange(request.packNoticeHours(), 0, 720, "Pack notice hours"));
        }
        if (request.functionNoticeHours() != null) {
            settings.setFunctionNoticeHours(
                    inRange(request.functionNoticeHours(), 0, 2160, "Function notice hours"));
        }
        if (request.minFunctionGuests() != null) {
            settings.setMinFunctionGuests(
                    inRange(request.minFunctionGuests(), 1, MAX_GUESTS, "Minimum guests"));
        }
        if (request.maxDaysAhead() != null) {
            settings.setMaxDaysAhead(inRange(request.maxDaysAhead(), 1, 365, "Days ahead"));
        }
        settings.setUpdatedBy(auth.getName());
        settings.setUpdatedAt(LocalDateTime.now());
        settingsRepository.save(settings);

        if (request.items() != null) saveItems(shopId, request.items());
        if (request.priceTiers() != null) saveTiers(shopId, request.priceTiers());

        log.info("Food menu saved for shop {} by {}", shopId, auth.getName());
        return buildMenu(shopId, settings);
    }

    private void saveItems(Long shopId, List<ItemInput> inputs) {
        Map<Long, FoodMenuItem> existing = itemRepository.findByShopId(shopId).stream()
                .collect(Collectors.toMap(FoodMenuItem::getId, i -> i));
        Set<Long> kept = new HashSet<>();
        int position = 0;

        for (ItemInput in : inputs) {
            position++;
            Kind kind = parseKind(in.kind());
            String name = in.name() == null ? "" : in.name().trim();
            if (name.isEmpty()) throw new Rejected("Every menu item needs a name");
            if (in.price() == null || in.price().signum() < 0) {
                throw new Rejected("'" + name + "' needs a price");
            }
            if (kind == Kind.PACK && (in.serves() == null || in.serves() < 1)) {
                throw new Rejected("'" + name + "' must say how many people it serves");
            }

            FoodMenuItem item;
            if (in.id() != null) {
                item = existing.get(in.id());
                // An id from another shop's menu is refused, not quietly adopted.
                if (item == null) throw new Rejected("'" + name + "' is not on this shop's menu");
            } else {
                item = FoodMenuItem.builder().shopId(shopId).build();
            }

            item.setKind(kind);
            item.setName(name);
            item.setNameTamil(blankToNull(in.nameTamil()));
            item.setDescription(blankToNull(in.description()));
            item.setCategory(kind == Kind.PACK ? blankToNull(in.category()) : null);
            item.setServes(kind == Kind.PACK ? in.serves() : null);
            item.setPrice(in.price().setScale(2, RoundingMode.HALF_UP));
            item.setEmoji(blankToNull(in.emoji()));
            item.setImageUrl(blankToNull(in.imageUrl()));
            item.setIncludedItems(in.items() == null || in.items().isEmpty()
                    ? null
                    : in.items().stream().map(String::trim).filter(s -> !s.isEmpty())
                            .collect(Collectors.joining("\n")));
            item.setPopular(Boolean.TRUE.equals(in.popular()));
            item.setDisplayOrder(in.displayOrder() != null ? in.displayOrder() : position);
            item.setIsActive(true);
            item.setUpdatedAt(LocalDateTime.now());
            kept.add(itemRepository.save(item).getId());
        }

        for (FoodMenuItem old : existing.values()) {
            if (!kept.contains(old.getId()) && Boolean.TRUE.equals(old.getIsActive())) {
                old.setIsActive(false);
                old.setUpdatedAt(LocalDateTime.now());
                itemRepository.save(old);
            }
        }
    }

    private void saveTiers(Long shopId, List<Tier> tiers) {
        Set<Integer> seen = new HashSet<>();
        for (Tier t : tiers) {
            if (t.minGuests() == null || t.minGuests() < 1) {
                throw new Rejected("A discount step needs a head count");
            }
            if (t.percentOff() == null || t.percentOff().signum() < 0
                    || t.percentOff().compareTo(BigDecimal.valueOf(90)) > 0) {
                throw new Rejected("A discount must be between 0 and 90 percent");
            }
            if (!seen.add(t.minGuests())) {
                throw new Rejected("Two discount steps start at " + t.minGuests() + " guests");
            }
        }
        tierRepository.deleteByShopId(shopId);
        // The old rows must be gone before the new ones go in, or the unique
        // (shop, head count) rule rejects a step that was merely kept.
        tierRepository.flush();
        for (Tier t : tiers) {
            tierRepository.save(FoodPriceTier.builder()
                    .shopId(shopId)
                    .minGuests(t.minGuests())
                    .percentOff(t.percentOff().setScale(2, RoundingMode.HALF_UP))
                    .build());
        }
    }

    // ========================================================================== orders

    @Transactional
    public OrderView placeOrder(PlaceOrderRequest request, Authentication auth) {
        if (isAnonymous(auth)) throw new Forbidden("Please log in to place an order");
        if (request == null || request.shopId() == null) throw new Rejected("Shop is missing");

        Long shopId = request.shopId();
        FoodMenuSettings settings = settingsRepository.findById(shopId)
                .filter(s -> Boolean.TRUE.equals(s.getEnabled()))
                .orElseThrow(() -> new Rejected("This shop is not taking food orders right now"));
        Shop shop = shopRepository.findById(shopId)
                .orElseThrow(() -> new Rejected("Shop not found"));

        FoodOrder.Mode mode;
        try {
            mode = FoodOrder.Mode.valueOf(String.valueOf(request.mode()).toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new Rejected("Choose a food pack or a function order");
        }

        validateWhenAndWhere(request, settings, mode);

        Map<Long, FoodMenuItem> menu =
                itemRepository.findByShopIdAndIsActiveTrueOrderByDisplayOrderAscIdAsc(shopId)
                        .stream().collect(Collectors.toMap(FoodMenuItem::getId, i -> i));

        FoodOrder order = FoodOrder.builder()
                .shopId(shopId)
                .username(auth.getName())
                .mode(mode)
                .eventType(mode == FoodOrder.Mode.FUNCTION ? trim(request.eventType(), 50) : null)
                .neededAt(request.neededAt())
                .deliveryType(request.deliveryType())
                .address("HOME_DELIVERY".equals(request.deliveryType())
                        ? trim(request.address(), 500) : null)
                .notes(trim(request.notes(), 500))
                .build();
        fillCustomer(order, auth.getName());

        if (mode == FoodOrder.Mode.PACK) {
            pricePacks(order, request, menu);
        } else {
            priceFunction(order, request, menu, settings, shopId);
        }

        FoodOrder saved = orderRepository.save(order);
        saved.setReference("FO" + saved.getCreatedAt().format(DateTimeFormatter.ofPattern("yyMMdd"))
                + "-" + saved.getId());
        saved = orderRepository.save(saved);

        if (request.estimatedTotal() != null
                && request.estimatedTotal().subtract(saved.getTotal()).abs()
                        .compareTo(BigDecimal.ONE) > 0) {
            log.warn("Food order {}: app showed {} but the menu prices it at {}",
                    saved.getReference(), request.estimatedTotal(), saved.getTotal());
        }
        log.info("Food order {} placed for shop {} by {}: {} for {} people, total {}",
                saved.getReference(), shopId, auth.getName(), mode, saved.getGuests(),
                saved.getTotal());
        return toView(saved, shop.getName());
    }

    private void validateWhenAndWhere(PlaceOrderRequest request, FoodMenuSettings settings,
                                      FoodOrder.Mode mode) {
        LocalDateTime neededAt = request.neededAt();
        if (neededAt == null) throw new Rejected("Choose the date and time");

        int notice = mode == FoodOrder.Mode.PACK
                ? settings.getPackNoticeHours() : settings.getFunctionNoticeHours();
        LocalDateTime now = LocalDateTime.now();
        // A few minutes of grace: the customer picked a valid time, then read the summary.
        if (neededAt.isBefore(now.plusHours(notice).minusMinutes(10))) {
            throw new Rejected(notice >= 48 && notice % 24 == 0
                    ? "Please order at least " + (notice / 24) + " days before"
                    : "Please order at least " + notice + " hours before");
        }
        if (neededAt.isAfter(now.plusDays(settings.getMaxDaysAhead() + 1L))) {
            throw new Rejected("Orders can be placed up to " + settings.getMaxDaysAhead()
                    + " days ahead");
        }

        if (request.deliveryType() == null || !DELIVERY_TYPES.contains(request.deliveryType())) {
            throw new Rejected("Choose delivery or pickup");
        }
        if ("HOME_DELIVERY".equals(request.deliveryType())
                && (request.address() == null || request.address().trim().length() < 8)) {
            throw new Rejected("Enter the delivery address");
        }
    }

    private void pricePacks(FoodOrder order, PlaceOrderRequest request,
                            Map<Long, FoodMenuItem> menu) {
        if (request.packs() == null || request.packs().isEmpty()) {
            throw new Rejected("Add at least one pack");
        }
        // The same pack sent twice is one line, not two.
        Map<Long, Integer> wanted = new LinkedHashMap<>();
        for (PackLine line : request.packs()) {
            if (line.packId() == null || line.quantity() == null || line.quantity() < 1) continue;
            wanted.merge(line.packId(), line.quantity(), Integer::sum);
        }
        if (wanted.isEmpty()) throw new Rejected("Add at least one pack");

        BigDecimal subtotal = BigDecimal.ZERO;
        int people = 0;
        for (Map.Entry<Long, Integer> e : wanted.entrySet()) {
            FoodMenuItem pack = require(menu, e.getKey(), Kind.PACK);
            int qty = e.getValue();
            if (qty > MAX_PACKS_PER_LINE) {
                throw new Rejected("For more than " + MAX_PACKS_PER_LINE + " packs of '"
                        + pack.getName() + "', please place a function order");
            }
            BigDecimal lineTotal = pack.getPrice().multiply(BigDecimal.valueOf(qty));
            addLine(order, pack, qty, lineTotal);
            subtotal = subtotal.add(lineTotal);
            people += (pack.getServes() != null ? pack.getServes() : 0) * qty;
        }
        order.setGuests(people);
        order.setSubtotal(subtotal);
        order.setTotal(subtotal);
    }

    private void priceFunction(FoodOrder order, PlaceOrderRequest request,
                               Map<Long, FoodMenuItem> menu, FoodMenuSettings settings,
                               Long shopId) {
        Integer guests = request.guests();
        if (guests == null || guests < settings.getMinFunctionGuests()) {
            throw new Rejected("A function order needs at least "
                    + settings.getMinFunctionGuests() + " guests");
        }
        if (guests > MAX_GUESTS) {
            throw new Rejected("For more than " + MAX_GUESTS + " guests, please call the shop");
        }

        List<FoodMenuItem> chosen = new ArrayList<>();
        if (request.planId() != null) {
            chosen.add(require(menu, request.planId(), Kind.PLAN));
        } else {
            Set<Long> dishIds = request.dishIds() == null
                    ? Set.of() : new LinkedHashSet<>(request.dishIds());
            if (dishIds.isEmpty()) throw new Rejected("Choose a menu or at least one dish");
            for (Long id : dishIds) chosen.add(require(menu, id, Kind.DISH));
        }
        if (request.addOnIds() != null) {
            for (Long id : new LinkedHashSet<>(request.addOnIds())) {
                chosen.add(require(menu, id, Kind.ADDON));
            }
        }

        BigDecimal subtotal = BigDecimal.ZERO;
        for (FoodMenuItem item : chosen) {
            BigDecimal lineTotal = item.getPrice().multiply(BigDecimal.valueOf(guests));
            addLine(order, item, guests, lineTotal);
            subtotal = subtotal.add(lineTotal);
        }

        BigDecimal percentOff = percentOffFor(shopId, guests);
        BigDecimal discount = subtotal.multiply(percentOff)
                .divide(HUNDRED, 2, RoundingMode.HALF_UP);

        order.setGuests(guests);
        order.setSubtotal(subtotal);
        order.setPercentOff(percentOff);
        order.setDiscount(discount);
        order.setTotal(subtotal.subtract(discount));
    }

    /** The discount of the highest head-count step this many guests reaches. */
    private BigDecimal percentOffFor(Long shopId, int guests) {
        BigDecimal best = BigDecimal.ZERO;
        // Ascending by head count, so the last step reached is the highest one.
        for (FoodPriceTier t : tierRepository.findByShopIdOrderByMinGuestsAsc(shopId)) {
            if (guests >= t.getMinGuests()) best = t.getPercentOff();
        }
        return best;
    }

    private FoodMenuItem require(Map<Long, FoodMenuItem> menu, Long id, Kind kind) {
        FoodMenuItem item = menu.get(id);
        if (item == null || item.getKind() != kind) {
            throw new Rejected("The menu has changed. Please go back and choose again.");
        }
        return item;
    }

    private void addLine(FoodOrder order, FoodMenuItem item, int quantity, BigDecimal lineTotal) {
        order.getLines().add(FoodOrderLine.builder()
                .foodOrder(order)
                .menuItemId(item.getId())
                .kind(item.getKind())
                .name(item.getName())
                .unitPrice(item.getPrice())
                .quantity(quantity)
                .lineTotal(lineTotal)
                .build());
    }

    /** Copies in who to call. Left blank when the login maps to no profile. */
    private void fillCustomer(FoodOrder order, String username) {
        Optional<Customer> customer = customerRepository.findByEmail(username);
        if (customer.isEmpty()) {
            customer = customerRepository.findFirstByMobileNumberOrderByIdAsc(username);
        }
        if (customer.isPresent()) {
            order.setCustomerName(trim(customer.get().getFullName(), 150));
            order.setCustomerPhone(trim(customer.get().getMobileNumber(), 20));
        }
        if (order.getCustomerPhone() == null) {
            findUser(username).ifPresent(u -> {
                if (order.getCustomerName() == null) {
                    order.setCustomerName(trim(u.getFullName(), 150));
                }
                order.setCustomerPhone(trim(u.getMobileNumber(), 20));
            });
        }
    }

    private Optional<User> findUser(String username) {
        Optional<User> user = userRepository.findByUsername(username);
        return user.isPresent() ? user : userRepository.findByMobileNumber(username);
    }

    @Transactional(readOnly = true)
    public List<OrderView> getMyOrders(Authentication auth) {
        if (isAnonymous(auth)) throw new Forbidden("Please log in");
        Map<Long, String> shopNames = new HashMap<>();
        return orderRepository.findByUsernameOrderByCreatedAtDesc(auth.getName()).stream()
                .map(o -> toView(o, shopNames.computeIfAbsent(o.getShopId(), this::shopName)))
                .toList();
    }

    @Transactional(readOnly = true)
    public List<OrderView> getShopOrders(Long shopId, Authentication auth) {
        assertCanManage(shopId, auth);
        String name = shopName(shopId);
        return orderRepository.findByShopIdOrderByNeededAtAsc(shopId).stream()
                .map(o -> toView(o, name))
                .toList();
    }

    /** The customer withdraws an order the shop has not yet answered. */
    @Transactional
    public OrderView cancelMyOrder(Long orderId, Authentication auth) {
        if (isAnonymous(auth)) throw new Forbidden("Please log in");
        FoodOrder order = orderRepository.findById(orderId)
                .filter(o -> o.getUsername().equals(auth.getName()))
                .orElseThrow(() -> new Rejected("Order not found"));
        if (order.getStatus() != FoodOrder.Status.REQUESTED) {
            throw new Rejected("This order is already " + order.getStatus().name().toLowerCase()
                    + ". Please call the shop to change it.");
        }
        order.setStatus(FoodOrder.Status.CANCELLED);
        order.setUpdatedAt(LocalDateTime.now());
        return toView(orderRepository.save(order), shopName(order.getShopId()));
    }

    /** The shop answers or closes an order. */
    @Transactional
    public OrderView updateStatus(Long orderId, StatusUpdate update, Authentication auth) {
        FoodOrder order = orderRepository.findById(orderId)
                .orElseThrow(() -> new Rejected("Order not found"));
        assertCanManage(order.getShopId(), auth);

        FoodOrder.Status next;
        try {
            next = FoodOrder.Status.valueOf(String.valueOf(update == null ? null : update.status())
                    .toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new Rejected("Unknown status");
        }

        FoodOrder.Status now = order.getStatus();
        boolean allowed = switch (now) {
            case REQUESTED -> next == FoodOrder.Status.CONFIRMED
                    || next == FoodOrder.Status.REJECTED;
            case CONFIRMED -> next == FoodOrder.Status.COMPLETED
                    || next == FoodOrder.Status.CANCELLED;
            // Rejected, cancelled and completed orders are finished.
            default -> false;
        };
        if (!allowed) {
            throw new Rejected("An order that is " + now.name().toLowerCase()
                    + " cannot be marked " + next.name().toLowerCase());
        }

        order.setStatus(next);
        if (update.shopNote() != null) order.setShopNote(trim(update.shopNote(), 500));
        order.setUpdatedAt(LocalDateTime.now());
        return toView(orderRepository.save(order), shopName(order.getShopId()));
    }

    private String shopName(Long shopId) {
        return shopRepository.findById(shopId).map(Shop::getName).orElse("Shop");
    }

    private OrderView toView(FoodOrder o, String shopName) {
        List<OrderLine> lines = o.getLines().stream()
                .map(l -> new OrderLine(l.getKind().name(), l.getName(), l.getUnitPrice(),
                        l.getQuantity(), l.getLineTotal()))
                .toList();
        return new OrderView(o.getId(), o.getReference(), o.getShopId(), shopName,
                o.getCustomerName(), o.getCustomerPhone(), o.getMode().name(), o.getGuests(),
                o.getEventType(), o.getNeededAt(), o.getDeliveryType(), o.getAddress(),
                o.getNotes(), o.getSubtotal(), o.getPercentOff(), o.getDiscount(),
                o.getTotal(), o.getStatus().name(), o.getShopNote(), o.getCreatedAt(), lines);
    }

    // =================================================================== notifications

    /**
     * Tells the shop a food order came in. Called after the order is committed, and never
     * allowed to fail it: an order that is saved but silent can still be found in the
     * list, one that is lost cannot.
     */
    public void notifyShopOfNewOrder(OrderView order) {
        try {
            Shop shop = shopRepository.findById(order.shopId()).orElse(null);
            if (shop == null || shop.getOwnerEmail() == null) return;
            Optional<User> owner = userRepository.findByEmail(shop.getOwnerEmail());
            if (owner.isEmpty()) {
                log.warn("Food order {}: no login found for the owner of shop {}",
                        order.reference(), order.shopId());
                return;
            }
            String title = "New food order for " + order.guests() + " people";
            String body = (order.customerName() != null ? order.customerName() : "A customer")
                    + " needs it on " + order.neededAt().format(WHEN)
                    + ". Total Rs " + order.total().setScale(0, RoundingMode.HALF_UP);
            push(owner.get().getId(), title, body, order);
        } catch (Exception e) {
            log.error("Food order {} saved but the shop was not notified", order.reference(), e);
        }
    }

    /** Tells the customer what the shop decided. Same rule: never fails the update. */
    public void notifyCustomerOfStatus(OrderView order, String username) {
        try {
            Optional<User> user = findUser(username);
            if (user.isEmpty()) return;
            String title = switch (order.status()) {
                case "CONFIRMED" -> "Your food order is confirmed";
                case "REJECTED" -> "Your food order could not be accepted";
                case "CANCELLED" -> "Your food order was cancelled";
                case "COMPLETED" -> "Your food order is complete";
                default -> null;
            };
            if (title == null) return;
            String body = order.shopName() + " · " + order.reference()
                    + (order.shopNote() != null && !order.shopNote().isBlank()
                            ? " · " + order.shopNote() : "");
            push(user.get().getId(), title, body, order);
        } catch (Exception e) {
            log.error("Food order {} updated but the customer was not notified",
                    order.reference(), e);
        }
    }

    private void push(Long userId, String title, String body, OrderView order) {
        Map<String, String> data = new HashMap<>();
        data.put("type", "FOOD_ORDER");
        data.put("foodOrderId", String.valueOf(order.id()));
        data.put("reference", String.valueOf(order.reference()));
        data.put("status", order.status());
        for (UserFcmToken token : userFcmTokenRepository.findActiveTokensByUserId(userId)) {
            try {
                firebaseNotificationService.sendNotificationWithData(
                        title, body, token.getFcmToken(), data);
            } catch (Exception e) {
                log.warn("Food order {}: push to one device failed: {}",
                        order.reference(), e.getMessage());
            }
        }
    }

    public String usernameOf(Long orderId) {
        return orderRepository.findById(orderId).map(FoodOrder::getUsername).orElse(null);
    }

    // ========================================================================= helpers

    /**
     * Admins may manage any shop's menu; anyone else only the shop they own. Ownership is
     * resolved from the shop record, not from the role name, because some shop-owner
     * logins do not carry the SHOP_OWNER role at all.
     */
    private void assertCanManage(Long shopId, Authentication auth) {
        if (isAnonymous(auth)) throw new Forbidden("Please log in");

        boolean admin = auth.getAuthorities().stream()
                .map(a -> a.getAuthority())
                .anyMatch(a -> a.equals("ROLE_ADMIN") || a.equals("ROLE_SUPER_ADMIN"));
        if (admin) return;

        Shop owned = shopService.getShopByOwner(auth.getName());
        if (owned == null || !owned.getId().equals(shopId)) {
            throw new Forbidden("You can only manage your own shop's food menu");
        }
    }

    private static boolean isAnonymous(Authentication auth) {
        return auth == null || !auth.isAuthenticated()
                || auth instanceof AnonymousAuthenticationToken;
    }

    private static Kind parseKind(String kind) {
        try {
            return Kind.valueOf(String.valueOf(kind).toUpperCase());
        } catch (IllegalArgumentException e) {
            throw new Rejected("Item kind must be PACK, PLAN, DISH or ADDON");
        }
    }

    private static int inRange(int value, int min, int max, String label) {
        if (value < min || value > max) {
            throw new Rejected(label + " must be between " + min + " and " + max);
        }
        return value;
    }

    private static String blankToNull(String s) {
        return s == null || s.isBlank() ? null : s.trim();
    }

    private static String trim(String s, int max) {
        if (s == null) return null;
        String t = s.trim();
        if (t.isEmpty()) return null;
        return t.length() > max ? t.substring(0, max) : t;
    }
}
