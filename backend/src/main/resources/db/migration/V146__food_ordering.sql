-- Bulk food ordering for a shop: ready packs for a small group ("Sambar Sadam, serves
-- 10, Rs 1000") and per-guest menus for a function, with a price that drops as the head
-- count rises. Kept apart from products and orders on purpose: these are booked days
-- ahead and confirmed by the shop, so they must not touch stock, delivery slots or the
-- driver search that an ordinary order sets off.

-- One row per shop that offers it. No row means the shop does not.
CREATE TABLE IF NOT EXISTS food_menu_settings (
    shop_id               BIGINT PRIMARY KEY,
    enabled               BOOLEAN NOT NULL DEFAULT FALSE,
    -- Smallest gap between placing the order and needing the food.
    pack_notice_hours     INT NOT NULL DEFAULT 6,
    function_notice_hours INT NOT NULL DEFAULT 72,
    min_function_guests   INT NOT NULL DEFAULT 50,
    max_days_ahead        INT NOT NULL DEFAULT 60,
    updated_by            VARCHAR(150),
    updated_at            TIMESTAMP NOT NULL DEFAULT NOW()
);

-- Everything on the menu, told apart by kind:
--   PACK  - price is for the whole pack, which feeds `serves` people
--   PLAN  - a ready function menu; price is per guest
--   DISH  - one dish for a build-your-own function menu; price is per guest
--   ADDON - an extra on top of a function menu; price is per guest
CREATE TABLE IF NOT EXISTS food_menu_items (
    id             BIGSERIAL PRIMARY KEY,
    shop_id        BIGINT NOT NULL,
    kind           VARCHAR(20) NOT NULL,
    name           VARCHAR(150) NOT NULL,
    name_tamil     VARCHAR(150),
    description    VARCHAR(500),
    -- PACK only: rice, mix, tiffin, sweet. Drives the filter chips in the app.
    category       VARCHAR(30),
    serves         INT,
    price          NUMERIC(10, 2) NOT NULL,
    emoji          VARCHAR(16),
    image_url      VARCHAR(500),
    -- What a mix pack or a plan includes, one dish per line.
    included_items TEXT,
    popular        BOOLEAN NOT NULL DEFAULT FALSE,
    display_order  INT NOT NULL DEFAULT 0,
    -- Removed items are switched off, never deleted, so an old order still resolves.
    is_active      BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMP NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_food_menu_items_shop ON food_menu_items (shop_id, is_active, kind);

-- Head-count discount for function orders: from min_guests, percent_off per guest.
CREATE TABLE IF NOT EXISTS food_price_tiers (
    id          BIGSERIAL PRIMARY KEY,
    shop_id     BIGINT NOT NULL,
    min_guests  INT NOT NULL,
    percent_off NUMERIC(5, 2) NOT NULL,
    CONSTRAINT uq_food_price_tier UNIQUE (shop_id, min_guests)
);

CREATE TABLE IF NOT EXISTS food_orders (
    id             BIGSERIAL PRIMARY KEY,
    reference      VARCHAR(30) UNIQUE,
    shop_id        BIGINT NOT NULL,
    -- The login that placed it, plus a snapshot of who to call.
    username       VARCHAR(150) NOT NULL,
    customer_name  VARCHAR(150),
    customer_phone VARCHAR(20),
    mode           VARCHAR(20) NOT NULL,            -- PACK or FUNCTION
    guests         INT,                             -- people the order feeds
    event_type     VARCHAR(50),
    needed_at      TIMESTAMP NOT NULL,
    delivery_type  VARCHAR(20) NOT NULL,            -- HOME_DELIVERY or SELF_PICKUP
    address        VARCHAR(500),
    notes          VARCHAR(500),
    subtotal       NUMERIC(12, 2) NOT NULL,
    percent_off    NUMERIC(5, 2) NOT NULL DEFAULT 0,
    discount       NUMERIC(12, 2) NOT NULL DEFAULT 0,
    total          NUMERIC(12, 2) NOT NULL,
    status         VARCHAR(20) NOT NULL DEFAULT 'REQUESTED',
    shop_note      VARCHAR(500),
    created_at     TIMESTAMP NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMP NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_food_orders_shop ON food_orders (shop_id, needed_at);
CREATE INDEX IF NOT EXISTS idx_food_orders_username ON food_orders (username, created_at);

-- Name and price are copied in, so changing the menu later never rewrites an old order.
CREATE TABLE IF NOT EXISTS food_order_lines (
    id            BIGSERIAL PRIMARY KEY,
    food_order_id BIGINT NOT NULL REFERENCES food_orders (id) ON DELETE CASCADE,
    menu_item_id  BIGINT,
    kind          VARCHAR(20) NOT NULL,
    name          VARCHAR(150) NOT NULL,
    unit_price    NUMERIC(10, 2) NOT NULL,
    quantity      INT NOT NULL,                     -- packs, or guests for per-guest lines
    line_total    NUMERIC(12, 2) NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_food_order_lines_order ON food_order_lines (food_order_id);
