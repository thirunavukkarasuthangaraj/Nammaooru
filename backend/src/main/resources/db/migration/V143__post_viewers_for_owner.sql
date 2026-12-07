-- "Who viewed my post": let a post owner see who opened their post and who tapped Call.
--
-- contact_views already records every Call tap. Two additions:
--   view_type     CONTACT = tapped Call (existing rows), VIEW = opened the post
--   owner_user_id the post's owner, so an owner can only ever read their own rows

ALTER TABLE contact_views ADD COLUMN IF NOT EXISTS view_type VARCHAR(20) NOT NULL DEFAULT 'CONTACT';
ALTER TABLE contact_views ADD COLUMN IF NOT EXISTS owner_user_id BIGINT;

-- Backfill the owner of every Call already logged, from the post it points at.
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM marketplace_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type = 'MARKETPLACE' AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM farmer_products p
 WHERE cv.owner_user_id IS NULL AND cv.post_type IN ('FARMER', 'FARM_PRODUCTS', 'FARMER_PRODUCTS') AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM labour_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type IN ('LABOUR', 'LABOURS') AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM travel_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type IN ('TRAVEL', 'TRAVELS') AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM parcel_service_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type IN ('PARCEL', 'PARCELS', 'PARCEL_SERVICE') AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM rental_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type = 'RENTAL' AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.owner_user_id FROM real_estate_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type = 'REAL_ESTATE' AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM womens_corner_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type = 'WOMENS_CORNER' AND cv.post_id = p.id;
UPDATE contact_views cv SET owner_user_id = p.seller_user_id FROM local_shop_posts p
 WHERE cv.owner_user_id IS NULL AND cv.post_type IN ('LOCAL_SHOP', 'LOCAL_SHOPS') AND cv.post_id = p.id;
-- jobs was created with user_id (V73) but the entity maps seller_user_id; use whichever exists.
DO $$
DECLARE owner_col TEXT;
BEGIN
    SELECT column_name INTO owner_col FROM information_schema.columns
     WHERE table_schema = current_schema() AND table_name = 'jobs'
       AND column_name IN ('seller_user_id', 'user_id')
     ORDER BY CASE column_name WHEN 'seller_user_id' THEN 0 ELSE 1 END
     LIMIT 1;
    IF owner_col IS NOT NULL THEN
        EXECUTE format(
            'UPDATE contact_views cv SET owner_user_id = p.%I FROM jobs p '
            || 'WHERE cv.owner_user_id IS NULL AND cv.post_type = ''JOBS'' AND cv.post_id = p.id', owner_col);
    END IF;
END $$;

-- Older app builds sent a couple of spellings; store one code per post type.
UPDATE contact_views SET post_type = 'FARMER'     WHERE post_type IN ('FARM_PRODUCTS', 'FARMER_PRODUCTS');
UPDATE contact_views SET post_type = 'LABOUR'     WHERE post_type = 'LABOURS';
UPDATE contact_views SET post_type = 'TRAVEL'     WHERE post_type = 'TRAVELS';
UPDATE contact_views SET post_type = 'PARCEL'     WHERE post_type IN ('PARCELS', 'PARCEL_SERVICE');
UPDATE contact_views SET post_type = 'LOCAL_SHOP' WHERE post_type = 'LOCAL_SHOPS';

CREATE INDEX IF NOT EXISTS idx_contact_views_owner ON contact_views(owner_user_id, post_type, post_id);
