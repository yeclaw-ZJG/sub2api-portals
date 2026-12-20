-- Read-only reconciliation for a main-site operator. No member, code, key or request data.
-- By default, include the full ledger. For shorter reports replace both period bounds
-- in a private copy with ISO 8601 timestamps including offsets. Start inclusive, end exclusive.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL statement_timeout = '60s';
SET LOCAL lock_timeout = '3s';
WITH period AS (
    SELECT '-infinity'::timestamptz AS start_at, 'infinity'::timestamptz AS end_at
), transfers AS (
    SELECT t.site_id,
        count(*) FILTER (WHERE t.kind='credit') AS manual_count,
        sum(t.amount) FILTER (WHERE t.kind='credit') AS manual_face,
        sum(t.debit) FILTER (WHERE t.kind='credit') AS manual_debit,
        count(*) FILTER (WHERE t.kind='redeem') AS voucher_count,
        sum(t.amount) FILTER (WHERE t.kind='redeem') AS voucher_face,
        sum(t.principal) AS voucher_principal, sum(t.cashback) AS voucher_cashback,
        sum(t.debit) FILTER (WHERE t.kind='reprice') AS reprice_debit,
        sum(t.removed) AS retired_principal,
        sum(t.owner_after-t.owner_before) AS owner_net,
        sum(t.owner_after-t.owner_before+t.debit-t.cashback) AS owner_difference,
        count(*) FILTER (WHERE
            (t.kind='redeem' AND (t.amount<>t.principal+t.cashback OR t.debit<>0 OR t.redeem_id IS NULL))
            OR (t.kind IN ('credit','redeem') AND t.member_after-t.member_before<>t.amount)
            OR (t.kind='reprice' AND t.debit>t.max_debit)
            OR (t.owner_after-t.owner_before<>t.cashback-t.debit)
        ) AS exceptions
    FROM partner_site_transfers t CROSS JOIN period p
    WHERE t.created_at>=p.start_at AND t.created_at<p.end_at
    GROUP BY t.site_id
), receipts AS (
    SELECT c.site_id, count(*) AS charge_count, sum(c.base_cost) AS base_cost, sum(c.face_cost) AS retail_cost
    FROM partner_site_charges c CROSS JOIN period p
    WHERE c.created_at>=p.start_at AND c.created_at<p.end_at
    GROUP BY c.site_id
), changes AS (
    SELECT r.site_id, sum(r.new_principal-r.old_principal) AS principal_delta
    FROM partner_site_revaluations r CROSS JOIN period p
    WHERE r.created_at>=p.start_at AND r.created_at<p.end_at
    GROUP BY r.site_id
)
SELECT s.id AS site_id, coalesce(t.manual_count,0) AS manual_count,
       coalesce(t.manual_face,0) AS manual_face, coalesce(t.manual_debit,0) AS manual_debit,
       coalesce(t.voucher_count,0) AS voucher_count, coalesce(t.voucher_face,0) AS voucher_face,
       coalesce(t.voucher_principal,0) AS voucher_principal, coalesce(t.voucher_cashback,0) AS voucher_cashback,
       coalesce(t.reprice_debit,0) AS reprice_debit, coalesce(t.retired_principal,0) AS retired_principal,
       coalesce(t.owner_net,0) AS owner_net, coalesce(c.charge_count,0) AS charge_count,
       coalesce(c.base_cost,0) AS base_cost, coalesce(c.retail_cost,0) AS retail_cost,
       coalesce(t.voucher_face,0)-coalesce(t.voucher_principal,0)-coalesce(t.voucher_cashback,0) AS voucher_difference,
       coalesce(t.owner_difference,0) AS owner_difference,
       coalesce(r.principal_delta,0)-coalesce(t.reprice_debit,0)+coalesce(t.retired_principal,0) AS reprice_difference,
       coalesce(t.exceptions,0) AS exception_count
FROM partner_sites s LEFT JOIN transfers t ON t.site_id=s.id
LEFT JOIN receipts c ON c.site_id=s.id LEFT JOIN changes r ON r.site_id=s.id
ORDER BY s.id;
ROLLBACK;
