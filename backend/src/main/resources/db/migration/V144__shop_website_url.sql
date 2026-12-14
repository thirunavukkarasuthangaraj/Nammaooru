-- A shop that already runs its own website or web store can be listed in the app
-- as a link: tapping it opens that site inside the app instead of our product screens.
-- NULL (the default) means the shop sells through Nammaooru as before.
ALTER TABLE shops ADD COLUMN IF NOT EXISTS website_url VARCHAR(500);
