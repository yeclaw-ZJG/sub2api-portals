-- Use psql -X -v ON_ERROR_STOP=1 -f preflight.sql against the intended DB.
-- Never prints member names, credentials, balances, or request contents.
BEGIN TRANSACTION READ ONLY;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';

DO $check$
DECLARE
    migration constant text := '254_partner_sites.sql';
    expected constant text := '77582cdbc0957957533f4d5ee62ed05723f50f5568424fc340daf79ffded1549';
    notices constant text := '255_partner_notices.sql';
    retirement constant text := '256_partner_retirement.sql';
    notice_digest constant text := '451982691a10aaf9aa43ab4e09b163f2687108c415f7aae81b3c114493d55d66';
    close_digest constant text := '404c2b83e7314ee91178f4f0e6ec6521947c6fab59396a3894a061465d6009e2';
    got_notices text;
    got_retirement text;
    installed text;
    objects text[] := ARRAY[
        'partner_sites', 'partner_site_charges', 'partner_site_catalog',
        'partner_site_events', 'partner_site_wallets', 'partner_site_transfers',
        'partner_site_revaluations', 'partner_order_code_lookup'
    ];
    obj text;
    present boolean;
BEGIN
    IF current_setting('server_version_num')::integer<140000 THEN
        RAISE EXCEPTION 'This release requires PostgreSQL 14 or newer';
    END IF;
    IF to_regclass('announcements') IS NULL OR to_regclass('api_keys') IS NULL
       OR to_regclass('user_allowed_groups') IS NULL OR to_regclass('user_group_rate_multipliers') IS NULL THEN
        RAISE EXCEPTION 'Missing upstream tables in current search path';
    END IF;
    IF to_regclass('schema_migrations') IS NULL OR to_regclass('users') IS NULL
       OR to_regclass('payment_orders') IS NULL OR to_regclass('redeem_codes') IS NULL OR to_regclass('groups') IS NULL OR to_regclass('usage_logs') IS NULL THEN
        RAISE EXCEPTION 'Use the existing Sub2API database and its original search_path';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM schema_migrations
        WHERE filename='252_channel_pricing_ultrafast_multiplier.sql'
          AND checksum='458752b3523254ee60ab4a821261ab64df9216a6f208c1960e7b816f8c7cfd1d'
    ) THEN
        RAISE EXCEPTION 'Expected official v0.2.30–v0.2.34 migration 252 and its exact checksum';
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE filename='253_group_image_price_8k.sql') THEN
        IF NOT EXISTS (
            SELECT 1 FROM schema_migrations WHERE filename='253_group_image_price_8k.sql'
              AND checksum='374502b6fb23349053fa71cb9ee73f51c6ea3f9d1544df1344cf5e374398579c'
        ) OR NOT EXISTS (
            SELECT 1 FROM pg_attribute
            WHERE attrelid='groups'::regclass AND attname='image_price_8k'
              AND NOT attisdropped AND NOT attnotnull AND attnum > 0
              AND format_type(atttypid, atttypmod) = 'numeric(20,8)'
        ) THEN
            RAISE EXCEPTION 'Official 8K price migration checksum or column mismatch';
        END IF;
    ELSIF EXISTS (
        SELECT 1 FROM pg_attribute WHERE attrelid='groups'::regclass
        AND attname='image_price_8k' AND NOT attisdropped
    ) THEN
        RAISE EXCEPTION 'Unexpected image_price_8k column before official migration';
    ELSE
        RAISE NOTICE 'Official 8K price migration introduced in v0.2.31 is pending';
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE filename='254_allow_8k_image_usage.sql') THEN
        IF NOT EXISTS (
            SELECT 1 FROM schema_migrations
             WHERE filename='254_allow_8k_image_usage.sql' AND checksum='aa4288638694b879398387c617dda47ef85def759a94a867ef1f720a23c2d479'
        ) OR NOT EXISTS (
            SELECT 1 FROM schema_migrations WHERE filename='253_group_image_price_8k.sql'
        ) THEN
            RAISE EXCEPTION 'Official 8K usage migration checksum or prerequisite mismatch';
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_constraint
             WHERE conrelid='usage_logs'::regclass AND contype='c'
               AND conname='usage_logs_image_billing_size_check'
               AND pg_get_constraintdef(oid) LIKE '%''8K''%'
               AND pg_get_constraintdef(oid) LIKE '%video_count%'
               AND pg_get_constraintdef(oid) LIKE '%billing_mode%'
        ) THEN
            RAISE EXCEPTION 'Official 8K usage constraint is missing or incomplete';
        END IF;
    ELSE
        RAISE NOTICE 'Official 8K usage migration introduced in v0.2.33 is pending';
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE filename='255_recreate_ops_alert_silences.sql') THEN
        IF NOT EXISTS (
            SELECT 1 FROM schema_migrations WHERE filename='255_recreate_ops_alert_silences.sql' AND checksum='e92f244ced97af590d110f01e118431499dec6e1e0fc8334991b21fb64b2d6c7'
        ) OR NOT EXISTS (
            SELECT 1 FROM schema_migrations WHERE filename='254_allow_8k_image_usage.sql'
        ) THEN
            RAISE EXCEPTION 'Official alert silence migration checksum or prerequisite mismatch';
        END IF;
    ELSE
        RAISE NOTICE 'Official alert silence migration introduced in v0.2.34 is pending';
    END IF;
    -- Existing sites may already have the table. IF NOT EXISTS does not
    -- repair an incompatible table or a conflicting index.
    IF to_regclass('ops_alert_silences') IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_class WHERE oid=to_regclass('ops_alert_silences') AND relkind IN ('r','p')
        ) OR (SELECT count(*) FROM (VALUES
              ('id','bigint',true),('rule_id','bigint',true),('platform','character varying(64)',true),
              ('group_id','bigint',false),('region','character varying(64)',false),
              ('until','timestamp with time zone',true),('reason','text',false),
              ('created_by','bigint',false),('created_at','timestamp with time zone',true)
            ) AS x(col,typ,nn) JOIN pg_attribute a ON a.attrelid=to_regclass('ops_alert_silences')
              AND a.attname=x.col AND NOT a.attisdropped AND a.attnum>0
              AND format_type(a.atttypid,a.atttypmod)=x.typ AND a.attnotnull=x.nn)<>9 THEN
            RAISE EXCEPTION 'Alert silence table is incompatible with official migration 255';
        END IF;
    ELSIF EXISTS (SELECT 1 FROM schema_migrations WHERE filename='255_recreate_ops_alert_silences.sql') THEN
        RAISE EXCEPTION 'Alert silence table missing after official migration 255';
    END IF;
    IF to_regclass('idx_ops_alert_silences_lookup') IS NOT NULL OR
       EXISTS (SELECT 1 FROM schema_migrations WHERE filename='255_recreate_ops_alert_silences.sql') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid=i.indexrelid JOIN pg_am am ON am.oid=c.relam
            WHERE i.indexrelid=to_regclass('idx_ops_alert_silences_lookup')
              AND i.indrelid=to_regclass('ops_alert_silences') AND i.indisvalid AND i.indisready
              AND am.amname='btree' AND NOT i.indisunique AND i.indpred IS NULL
              AND i.indnkeyatts=5 AND i.indexprs IS NULL AND (
                SELECT array_agg(a.attname::text ORDER BY k.pos)
                FROM unnest(i.indkey) WITH ORDINALITY AS k(num,pos)
                JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=k.num
                WHERE k.pos<=i.indnkeyatts
              )=ARRAY['rule_id','platform','group_id','region','until']
        ) THEN
            RAISE EXCEPTION 'Official alert silence lookup index is missing or incompatible';
        END IF;
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE filename ~ '^0*254[_.-]' AND filename NOT IN (migration, '254_allow_8k_image_usage.sql')) THEN
        RAISE EXCEPTION 'Another migration owns number 254';
    END IF;
    SELECT checksum INTO installed FROM schema_migrations WHERE filename=migration;
    IF installed IS NOT NULL AND installed <> expected THEN
        RAISE EXCEPTION 'The recorded partner migration differs from this package';
    END IF;
    IF EXISTS (SELECT 1 FROM schema_migrations WHERE
        (filename ~ '^0*255[_.-]' AND filename NOT IN (notices, '255_recreate_ops_alert_silences.sql')) OR
        (filename ~ '^0*256[_.-]' AND filename<>retirement)) THEN
        RAISE EXCEPTION 'Migration number 255 or 256 is occupied';
    END IF;
    SELECT checksum INTO got_notices FROM schema_migrations WHERE filename=notices;
    SELECT checksum INTO got_retirement FROM schema_migrations WHERE filename=retirement;
    IF got_notices IS NOT NULL AND (installed IS NULL OR got_notices<>notice_digest) THEN
        RAISE EXCEPTION 'Notice migration checksum or predecessor mismatch';
    END IF;
    IF got_retirement IS NOT NULL AND (got_notices IS NULL OR got_retirement<>close_digest) THEN
        RAISE EXCEPTION 'Retirement migration checksum or predecessor mismatch';
    END IF;
    FOREACH obj IN ARRAY ARRAY['partner_notices','partner_notice_reads','partner_notices_recent','partner_notice_reads_member'] LOOP
        IF (to_regclass(obj) IS NOT NULL) IS DISTINCT FROM (got_notices IS NOT NULL) THEN
            RAISE EXCEPTION 'Notice migration name conflict or missing object %',obj;
        END IF;
    END LOOP;
    FOREACH obj IN ARRAY ARRAY['partner_site_memberships','partner_site_key_history','partner_keys_by_member','partner_keys_retired'] LOOP
        IF (to_regclass(obj) IS NOT NULL) IS DISTINCT FROM (got_retirement IS NOT NULL) THEN
            RAISE EXCEPTION 'Retirement migration name conflict or missing object %',obj;
        END IF;
    END LOOP;
    FOREACH obj IN ARRAY ARRAY['closed_at','released_at'] LOOP
        IF EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=to_regclass('partner_sites') AND attname=obj AND NOT attisdropped)
           IS DISTINCT FROM (got_retirement IS NOT NULL) THEN
            RAISE EXCEPTION 'Retirement column mismatch %', obj;
        END IF;
    END LOOP;
    IF (to_regprocedure('partner_membership_guard()') IS NOT NULL) IS DISTINCT FROM (got_retirement IS NOT NULL)
       OR (to_regprocedure('partner_key_guard()') IS NOT NULL) IS DISTINCT FROM (got_retirement IS NOT NULL)
       OR EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='users'::regclass AND attname='portal_session_version' AND NOT attisdropped)
            IS DISTINCT FROM (got_retirement IS NOT NULL) THEN
        RAISE EXCEPTION 'Session or migration guard mismatch';
    END IF;
    IF pg_get_serial_sequence('announcements','id') IS NULL THEN
        RAISE EXCEPTION 'Upstream announcement ID sequence not found';
    END IF;
    IF EXISTS(SELECT 1 FROM pg_trigger WHERE (tgrelid='users'::regclass AND tgname='partner_membership_link')
         OR (tgrelid='api_keys'::regclass AND tgname='partner_key_link'))
       AND got_retirement IS NULL THEN
        RAISE EXCEPTION 'A site guard trigger name is already in use';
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
    IF current_setting('partner.require_v1_compat', true)='on' AND installed IS NULL THEN
        RAISE EXCEPTION 'This database does not contain the required partner schema';
    END IF;
    IF installed IS NULL THEN
        RAISE NOTICE 'Ready for an initial installation. Make a verified backup first.';
    ELSE
        IF EXISTS (SELECT 1 FROM users u LEFT JOIN partner_sites p ON p.id=u.registration_portal
                   WHERE u.registration_portal<>'' AND p.id IS NULL) THEN
            RAISE EXCEPTION 'Missing parent site for at least one account';
        END IF;
        IF got_retirement IS NULL THEN
            RAISE NOTICE 'Existing partner schema verified. Complete all migrations before new features are exposed.';
        ELSE
            IF (SELECT count(*) FROM pg_trigger WHERE tgenabled IN ('O','A') AND
                  ((tgrelid='users'::regclass AND tgname='partner_membership_link') OR
                   (tgrelid='api_keys'::regclass AND tgname='partner_key_link')))<>2 THEN
                RAISE EXCEPTION 'Missing or inactive partner guard trigger';
            END IF;
            IF EXISTS(SELECT 1 FROM users u LEFT JOIN partner_site_memberships m ON m.member_id=u.id
                      LEFT JOIN partner_sites p ON p.id=u.registration_portal
                      WHERE u.registration_portal<>'' AND (m.site_id IS DISTINCT FROM u.registration_portal OR m.closed_at IS NOT NULL OR p.closed_at IS NOT NULL))
                OR EXISTS(SELECT 1 FROM partner_site_memberships m JOIN users u ON m.member_id=u.id
                      JOIN partner_sites p ON m.site_id=p.id WHERE
                      (m.closed_at IS NULL AND (p.closed_at IS NOT NULL OR u.registration_portal<>m.site_id)) OR
                      (m.closed_at IS NOT NULL AND (p.closed_at IS NULL OR u.registration_portal<>'' OR u.portal_session_version<1)))
                OR EXISTS(SELECT 1 FROM api_keys k JOIN users u ON u.id=k.user_id
                      LEFT JOIN partner_site_key_history h ON h.api_key_id=k.id
                      WHERE u.registration_portal<>'' AND (h.member_id IS DISTINCT FROM u.id OR h.site_id IS DISTINCT FROM u.registration_portal))
                OR EXISTS(SELECT 1 FROM partner_site_key_history h JOIN partner_sites p ON p.id=h.site_id JOIN api_keys k ON h.api_key_id=k.id
                      WHERE p.closed_at IS NOT NULL AND k.deleted_at IS NULL) THEN
                RAISE EXCEPTION 'Membership or key history failed validation';
            END IF;
            IF EXISTS (SELECT 1 FROM partner_notices) OR EXISTS (SELECT 1 FROM partner_sites WHERE closed_at IS NOT NULL)
               OR EXISTS (SELECT 1 FROM users WHERE portal_session_version<>0)
               OR EXISTS (SELECT 1 FROM partner_site_memberships WHERE closed_at IS NOT NULL) THEN
                IF current_setting('partner.require_v1_compat', true)='on' THEN
                    RAISE EXCEPTION 'New partner state requires v0.2.0 or later. A return to v0.1.0 is unsafe.';
                END IF;
                RAISE WARNING 'New data is present. Never route traffic to an older core. Roll forward.';
            ELSE
                RAISE NOTICE 'Migrations 254, 255 and 256 match. No closure or partner notices found.';
            END IF;
        END IF;
    END IF;
END
$check$;
SELECT count(*) AS available_standard_groups FROM groups
 WHERE status='active' AND deleted_at IS NULL AND subscription_type='standard' AND NOT is_exclusive;
ROLLBACK;
