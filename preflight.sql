-- Use psql -X -v ON_ERROR_STOP=1 -f preflight.sql against the intended DB.
-- Never prints member names, credentials, balances, or request contents.
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $check$
DECLARE
    migration constant text := '254_partner_sites.sql';
    expected constant text := '77582cdbc0957957533f4d5ee62ed05723f50f5568424fc340daf79ffded1549';
    installed text;
    objects text[] := ARRAY[
        'partner_sites', 'partner_site_charges', 'partner_site_catalog',
        'partner_site_events', 'partner_site_wallets', 'partner_site_transfers',
        'partner_site_revaluations', 'partner_order_code_lookup'
    ];
    obj text;
    present boolean;
BEGIN
    IF to_regclass('schema_migrations') IS NULL OR to_regclass('users') IS NULL
       OR to_regclass('payment_orders') IS NULL OR to_regclass('redeem_codes') IS NULL OR to_regclass('groups') IS NULL OR to_regclass('usage_logs') IS NULL THEN
        RAISE EXCEPTION 'Use the existing Sub2API database and its original search_path';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM schema_migrations WHERE filename='252_channel_pricing_ultrafast_multiplier.sql') THEN
        RAISE EXCEPTION 'First establish a clean v0.2.30 database';
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE filename ~ '^0*254[_.-]' AND filename <> migration) THEN
        RAISE EXCEPTION 'Another migration owns number 254';
    END IF;
    SELECT checksum INTO installed FROM schema_migrations WHERE filename=migration;
    IF installed IS NOT NULL AND installed <> expected THEN
        RAISE EXCEPTION 'The recorded partner migration differs from this package';
    END IF;
    FOREACH obj IN ARRAY objects LOOP
        IF (to_regclass(obj) IS NOT NULL) IS DISTINCT FROM (installed IS NOT NULL) THEN
            RAISE EXCEPTION 'Name collision or incomplete migration for %', obj;
        END IF;
    END LOOP;
    SELECT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='users'::regclass
      AND attname='registration_portal' AND NOT attisdropped) INTO present;
    IF present IS DISTINCT FROM (installed IS NOT NULL)
       OR (to_regprocedure('partner_site_face(numeric,numeric,numeric,integer)') IS NOT NULL)
          IS DISTINCT FROM (installed IS NOT NULL) THEN
        RAISE EXCEPTION 'Conflicting or incomplete partner account objects';
    END IF;
    IF installed IS NOT NULL AND (
        NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('partner_sites') AND attname='purchase_url' AND NOT attisdropped)
        OR NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('partner_sites') AND attname='doc_url' AND NOT attisdropped)
        OR NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('partner_site_charges') AND attname='group_label' AND NOT attisdropped)
        OR NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('partner_site_transfers') AND attname='redeem_id' AND NOT attisdropped)
    ) THEN
        RAISE EXCEPTION 'Missing native site or redemption columns';
    END IF;
    IF installed IS NULL THEN
        RAISE NOTICE 'Ready for an initial installation. Make a verified backup first.';
    ELSE
        IF EXISTS (SELECT 1 FROM users u LEFT JOIN partner_sites p ON p.id=u.registration_portal
                   WHERE u.registration_portal<>'' AND p.id IS NULL) THEN
            RAISE EXCEPTION 'Missing parent site for at least one account';
        END IF;
        RAISE NOTICE 'Matching migration detected. Keep ownership checks and ledgers during rollback.';
    END IF;
END
$check$;
SELECT count(*) AS available_standard_groups FROM groups
 WHERE status='active' AND deleted_at IS NULL AND subscription_type='standard' AND NOT is_exclusive;
ROLLBACK;
