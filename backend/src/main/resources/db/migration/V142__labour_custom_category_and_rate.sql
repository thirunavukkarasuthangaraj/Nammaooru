-- Labour posts: let workers describe a trade we don't list (free-text category,
-- used together with category = OTHER) and quote what they charge. Workers quote
-- per day, per hour, or both, so each is its own column; rate_info carries any
-- extra wording ("Negotiable", "₹2000 per job").
ALTER TABLE labour_posts ADD COLUMN IF NOT EXISTS custom_category VARCHAR(100);
ALTER TABLE labour_posts ADD COLUMN IF NOT EXISTS rate_per_day NUMERIC(10, 2);
ALTER TABLE labour_posts ADD COLUMN IF NOT EXISTS rate_per_hour NUMERIC(10, 2);
ALTER TABLE labour_posts ADD COLUMN IF NOT EXISTS rate_info VARCHAR(100);
