-- History of customers opening a shop in the app: one row per open, for every shop.
-- opened_website marks the opens that went to the shop's own (third-party) website,
-- which is otherwise traffic we send away and keep no record of.
CREATE TABLE IF NOT EXISTS shop_visits (
    id BIGSERIAL PRIMARY KEY,
    shop_id BIGINT NOT NULL,
    user_id BIGINT,
    visitor_name VARCHAR(255),
    visitor_phone VARCHAR(20),
    opened_website BOOLEAN NOT NULL DEFAULT FALSE,
    visited_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_shop_visits_shop_time ON shop_visits (shop_id, visited_at DESC);
