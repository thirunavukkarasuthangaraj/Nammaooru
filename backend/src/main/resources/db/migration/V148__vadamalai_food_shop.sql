-- Creates the "Vadamalai Food" shop, a login for its owner, and a starting food menu.
--
-- Written as a script because the owner's real mobile number and email are not known
-- yet. The contact details below are PLACEHOLDERS and must be replaced in the admin
-- screen before the shop is approved:
--   owner phone  0000000148   (starts with 0 on purpose: not a real mobile, so no SMS
--                             or call can reach a stranger)
--   owner email  vadamalai.food@nammaoorudelivary.in
--
-- The shop is PENDING, so customers do not see it until an admin approves it. Approval
-- finds the login created here (same email, role SHOP_OWNER) and leaves its password
-- alone.
--
-- The location is not known either. It is copied from the first approved shop that has
-- one, so the new shop shows up in the same area; correct it in the admin screen.
--
-- Every statement checks before it inserts, so running this where the shop or login
-- already exists changes nothing.

-- The owner's login. The password is a one-time random value, stored only as a hash,
-- and must be changed on first login.
INSERT INTO users (username, email, password, first_name, mobile_number, role, status,
                   is_active, is_temporary_password, password_change_required,
                   email_verified, mobile_verified, two_factor_enabled,
                   failed_login_attempts, is_online, is_available,
                   created_at, updated_at, created_by, updated_by)
SELECT 'vadamalai', 'vadamalai.food@nammaoorudelivary.in', '$2a$10$saSTwDxdvstqr7jkVdP6xua/d5CXJGbCvkHne9pP7LLPUn3.CXghi', 'Vadamalai Food', '0000000148', 'SHOP_OWNER', 'ACTIVE',
       TRUE, TRUE, TRUE,
       FALSE, FALSE, FALSE,
       0, FALSE, FALSE,
       NOW(), NOW(), 'system', 'system'
WHERE NOT EXISTS (
    SELECT 1 FROM users
    WHERE username = 'vadamalai' OR email = 'vadamalai.food@nammaoorudelivary.in' OR mobile_number = '0000000148'
);

-- The shop. created_by is the login above: that is how the website finds "my shop".
INSERT INTO shops (name, name_tamil, description, shop_id, slug,
                   owner_name, owner_email, owner_phone, business_name, business_type,
                   address_line1, city, state, postal_code, country, latitude, longitude,
                   min_order_amount, delivery_radius, preparation_time_minutes,
                   max_orders_per_slot, self_delivery_enabled, online_payment_enabled,
                   commission_rate, website_enabled, status, is_active, payment_blocked,
                   mobile_app_enabled, is_verified, is_featured, is_available,
                   is_manual_override, rating, total_orders, total_revenue, product_count,
                   created_by, updated_by, created_at, updated_at)
SELECT 'Vadamalai Food', 'வடமலை உணவகம்',
       'Pure veg food packs and function orders', 'SHVDML0001', 'vadamalai-food',
       'Vadamalai Food', 'vadamalai.food@nammaoorudelivary.in', '0000000148', 'Vadamalai Food', 'RESTAURANT',
       'Vadamalai', COALESCE(near.city, 'Vadamalai'), COALESCE(near.state, 'Tamil Nadu'),
       COALESCE(near.postal_code, '000000'), 'India', near.latitude, near.longitude,
       0, 10, 20,
       10, FALSE, TRUE,
       15, FALSE, 'PENDING', TRUE, FALSE,
       TRUE, FALSE, FALSE, TRUE,
       FALSE, 0, 0, 0, 0,
       'vadamalai', 'vadamalai', NOW(), NOW()
FROM (SELECT 1) AS one
LEFT JOIN LATERAL (
    SELECT city, state, postal_code, latitude, longitude
    FROM shops
    WHERE status = 'APPROVED' AND latitude IS NOT NULL AND longitude IS NOT NULL
    ORDER BY id
    LIMIT 1
) AS near ON TRUE
WHERE EXISTS (SELECT 1 FROM users WHERE username = 'vadamalai' AND email = 'vadamalai.food@nammaoorudelivary.in')
  AND NOT EXISTS (
    SELECT 1 FROM shops
    WHERE slug = 'vadamalai-food' OR shop_id = 'SHVDML0001'
       OR owner_email = 'vadamalai.food@nammaoorudelivary.in' OR owner_phone = '0000000148'
);

-- Food ordering rules. Switched OFF: the prices below are placeholders, so the owner
-- sets the real ones on the website (Food Menu & Orders) and switches it on.
INSERT INTO food_menu_settings (shop_id, enabled, pack_notice_hours, function_notice_hours,
                                min_function_guests, max_days_ahead, updated_by, updated_at)
SELECT id, FALSE, 6, 72, 50, 60, 'system', NOW()
FROM shops
WHERE slug = 'vadamalai-food'
ON CONFLICT (shop_id) DO NOTHING;

-- The starting menu, all veg. Only "Sambar Sadam, serves 10, Rs 1000" is the shop's own
-- price; every other price is a placeholder to be corrected on the website.
INSERT INTO food_menu_items (shop_id, kind, name, name_tamil, description, category, serves,
                             price, emoji, included_items, popular, display_order)
SELECT s.id, v.kind, v.name, v.name_tamil, v.description, v.category, v.serves::int,
       v.price::numeric, v.emoji, v.included_items, v.popular, v.display_order
FROM shops s
CROSS JOIN (
    VALUES
        ('PACK', 'Sambar Sadam', 'சாம்பார் சாதம்', 'Rice cooked with dal and vegetables, with appalam', 'rice', 10, 1000, '🍛', NULL, FALSE, 1),
        ('PACK', 'Curd Rice', 'தயிர் சாதம்', 'Cool curd rice with pickle', 'rice', 10, 800, '🍚', NULL, FALSE, 2),
        ('PACK', 'Lemon Rice', 'எலுமிச்சை சாதம்', 'Tangy lemon rice with peanuts', 'rice', 10, 800, '🍋', NULL, FALSE, 3),
        ('PACK', 'Mushroom Rice', 'காளான் சாதம்', 'Spiced mushroom rice with raita', 'rice', 10, 1200, '🍄', NULL, FALSE, 4),
        ('PACK', 'Veg Biryani', 'வெஜ் பிரியாணி', 'With onion raita and brinjal gravy', 'rice', 10, 1400, '🥗', NULL, FALSE, 5),
        ('PACK', 'Variety Rice Mix', 'கலவை சாதம் மிக்ஸ்', 'Three rices in one pack', 'mix', 10, 1100, '🍱', 'Sambar Sadam
Lemon Rice
Curd Rice
Appalam
Pickle', FALSE, 6),
        ('PACK', 'Idli with Sambar', 'இட்லி சாம்பார்', '40 idlis with sambar and two chutneys', 'tiffin', 10, 600, '🫓', NULL, FALSE, 7),
        ('PACK', 'Rava Kesari', 'ரவா கேசரி', 'Ghee kesari with cashew', 'sweet', 10, 400, '🍮', NULL, FALSE, 8),
        ('PLAN', 'Morning Tiffin', 'காலை டிபன்', 'For a morning function', NULL, NULL, 80, '🌅', 'Idli
Pongal
Vadai
Kesari
Sambar
Chutney
Coffee', FALSE, 9),
        ('PLAN', 'Mini Meals', 'மினி மீல்ஸ்', 'Simple and filling', NULL, NULL, 100, '🍛', 'Rice
Sambar
Rasam
Poriyal
Appalam
Buttermilk
Pickle', FALSE, 10),
        ('PLAN', 'Full Leaf Meals', 'வாழை இலை சாப்பாடு', 'Traditional banana-leaf lunch', NULL, NULL, 140, '🍃', 'Rice
Sambar
Rasam
Kootu
2 Poriyal
Vadai
Payasam
Appalam
Curd
Pickle
Banana', TRUE, 11),
        ('PLAN', 'Special Feast', 'சிறப்பு விருந்து', 'For weddings and big days', NULL, NULL, 190, '🎉', 'Veg Biryani
Rice
Sambar
Mor Kuzhambu
Rasam
Kootu
2 Poriyal
Vadai
Sweet
Payasam
Appalam
Curd
Beeda', FALSE, 12),
        ('DISH', 'White Rice', 'சாதம்', NULL, NULL, NULL, 20, '🍚', NULL, FALSE, 13),
        ('DISH', 'Mushroom Rice', 'காளான் சாதம்', NULL, NULL, NULL, 45, '🍄', NULL, FALSE, 14),
        ('DISH', 'Veg Biryani', 'வெஜ் பிரியாணி', NULL, NULL, NULL, 50, '🥗', NULL, FALSE, 15),
        ('DISH', 'Sambar', 'சாம்பார்', NULL, NULL, NULL, 15, '🍲', NULL, FALSE, 16),
        ('DISH', 'Rasam', 'ரசம்', NULL, NULL, NULL, 10, '🥣', NULL, FALSE, 17),
        ('DISH', 'Curd', 'தயிர்', NULL, NULL, NULL, 10, '🥛', NULL, FALSE, 18),
        ('DISH', 'Pickle', 'ஊறுகாய்', NULL, NULL, NULL, 3, '🥒', NULL, FALSE, 19),
        ('DISH', 'Poriyal', 'பொரியல்', NULL, NULL, NULL, 12, '🥬', NULL, FALSE, 20),
        ('DISH', 'Kootu', 'கூட்டு', NULL, NULL, NULL, 12, '🫛', NULL, FALSE, 21),
        ('DISH', 'Appalam', 'அப்பளம்', NULL, NULL, NULL, 4, '🫓', NULL, FALSE, 22),
        ('DISH', 'Vadai', 'வடை', NULL, NULL, NULL, 10, '🍩', NULL, FALSE, 23),
        ('DISH', 'Payasam', 'பாயசம்', NULL, NULL, NULL, 12, '🍮', NULL, FALSE, 24),
        ('ADDON', 'Extra sweet', 'கூடுதல் இனிப்பு', NULL, NULL, NULL, 15, '🍬', NULL, FALSE, 25),
        ('ADDON', 'Ice cream', 'ஐஸ்கிரீம்', NULL, NULL, NULL, 20, '🍨', NULL, FALSE, 26),
        ('ADDON', 'Water bottle', 'தண்ணீர் பாட்டில்', NULL, NULL, NULL, 10, '💧', NULL, FALSE, 27),
        ('ADDON', 'Serving staff', 'பரிமாறும் ஆட்கள்', NULL, NULL, NULL, 12, '🧑‍🍳', NULL, FALSE, 28)
) AS v(kind, name, name_tamil, description, category, serves, price, emoji, included_items,
       popular, display_order)
WHERE s.slug = 'vadamalai-food'
  AND NOT EXISTS (SELECT 1 FROM food_menu_items i WHERE i.shop_id = s.id);

-- Head-count discount for function orders.
INSERT INTO food_price_tiers (shop_id, min_guests, percent_off)
SELECT s.id, v.min_guests, v.percent_off
FROM shops s
CROSS JOIN (
    VALUES
        (100, 5),
        (200, 10),
        (500, 15)
) AS v(min_guests, percent_off)
WHERE s.slug = 'vadamalai-food'
ON CONFLICT (shop_id, min_guests) DO NOTHING;
