-- On/off switch for opening a shop's own website in the app. The link alone is no
-- longer enough: the shop opens its website only when this is true AND website_url
-- is filled, so an admin can turn it off without losing the saved link.
ALTER TABLE shops ADD COLUMN IF NOT EXISTS website_enabled BOOLEAN NOT NULL DEFAULT FALSE;
