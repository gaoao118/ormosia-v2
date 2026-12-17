-- Read-only. Each result set should be empty. Run with a read-only reconciliation account.
USE ormosia_wallet;
START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY;

-- Invalid or unbalanced postings.
SELECT j.id, COUNT(e.line_no) AS line_count, SUM(e.delta) AS imbalance
FROM journal j LEFT JOIN ledger_entry e ON e.journal_id = j.id
GROUP BY j.id
HAVING COUNT(e.line_no) < 2 OR SUM(e.delta) <> 0;

-- Opening balances must be journaled too. Versions start at one.
SELECT a.id, a.balance, a.version, COALESCE(SUM(e.delta),0) AS posted
FROM ledger_account a LEFT JOIN ledger_entry e ON e.account_id = a.id
GROUP BY a.id,a.balance,a.version
HAVING a.balance <> COALESCE(SUM(e.delta),0)
    OR a.version <> COUNT(e.line_no)
    OR a.version <> COALESCE(MAX(e.account_version),0);

WITH running AS (
  SELECT account_id,account_version,balance_after,
         SUM(delta) OVER (PARTITION BY account_id ORDER BY account_version) AS computed_balance
  FROM ledger_entry
)
SELECT * FROM running WHERE balance_after <> computed_balance;

SELECT r.id,r.total_amount,r.left_amount,r.refunded_amount,
       COALESCE(SUM(c.amount),0) AS claimed, COUNT(c.id) AS claim_count
FROM red_packet r LEFT JOIN packet_claim c ON c.packet_id = r.id
GROUP BY r.id,r.total_amount,r.left_amount,r.refunded_amount,r.state,r.left_count,r.total_count
HAVING r.total_amount <> r.left_amount + r.refunded_amount + COALESCE(SUM(c.amount),0)
   OR COUNT(c.id)>r.total_count
   OR (r.state<>'REFUNDED' AND r.total_count<>r.left_count+COUNT(c.id));

SELECT a.id FROM ledger_account a
WHERE a.owner_id IS NOT NULL AND a.balance<0;
COMMIT;
