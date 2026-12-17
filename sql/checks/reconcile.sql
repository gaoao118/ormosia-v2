-- 只读检查，正常返回空结果。以冻结变动和余额版本核对每笔用户流水。
USE ormosia_wallet;
START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY;

WITH chain AS (
  SELECT f.*,
    LAG(f.balance_version) OVER w AS prev_version,
    LAG(f.available_after) OVER w AS prev_available,
    LAG(f.frozen_after) OVER w AS prev_frozen
  FROM wallet_flow f WINDOW w AS (PARTITION BY f.user_id ORDER BY f.balance_version)
)
SELECT 'FLOW_CHAIN',f.user_id,f.id FROM chain f LEFT JOIN wallet_opening o USING(user_id)
WHERE f.balance_version<>COALESCE(f.prev_version,o.through_version,0)+1
   OR f.available_after<>COALESCE(f.prev_available,o.available,0)+f.available_delta
   OR f.frozen_after<>COALESCE(f.prev_frozen,o.frozen,0)+f.frozen_delta;

SELECT 'BALANCE',w.user_id FROM wallet w
LEFT JOIN wallet_opening o ON o.user_id=w.user_id
LEFT JOIN (SELECT user_id,SUM(available_delta) a,SUM(frozen_delta) f,MAX(balance_version) v
           FROM wallet_flow GROUP BY user_id) s ON s.user_id=w.user_id
WHERE w.available<>COALESCE(o.available,0)+COALESCE(s.a,0)
   OR w.frozen<>COALESCE(o.frozen,0)+COALESCE(s.f,0)
   OR w.balance_version<>COALESCE(s.v,o.through_version,0);

SELECT 'PACKET_TOTAL',p.id FROM red_packet p
LEFT JOIN (SELECT packet_id,COUNT(*) n,SUM(amount) claimed FROM packet_claim GROUP BY packet_id) c
ON c.packet_id=p.id
WHERE p.total_amount<>p.left_amount+p.refunded_amount+COALESCE(c.claimed,0)
   OR COALESCE(c.n,0)>p.total_count
   OR (p.state<>'REFUNDED' AND p.left_count+COALESCE(c.n,0)<>p.total_count);

-- 仅在业务记录留存期间比对，流水先到期时须先核对并结转。
WITH expected AS (
  SELECT 'PACKET' typ,id biz,'SEND' act,sender_id uid,-total_amount-fee_amount a,0 f,fee_amount fee,created_at ts
  FROM red_packet
  UNION ALL SELECT 'PACKET',id,'REFUND',sender_id,refunded_amount,0,0,settled_at
    FROM red_packet WHERE state='REFUNDED'
  UNION ALL SELECT 'PACKET',packet_id,'CLAIM',user_id,amount,0,0,claimed_at FROM packet_claim
  UNION ALL SELECT 'DEPOSIT',id,'CREDIT',user_id,bean_amount,0,bean_fee,updated_at
    FROM cash_order WHERE direction='DEPOSIT' AND state='SUCCEEDED'
  UNION ALL SELECT 'WITHDRAW',id,'FREEZE',user_id,-bean_amount,bean_amount,0,locked_at
    FROM cash_order WHERE direction='WITHDRAW' AND locked_at IS NOT NULL
  UNION ALL SELECT 'WITHDRAW',id,'PAYOUT',user_id,0,-bean_amount,bean_fee,updated_at
    FROM cash_order WHERE direction='WITHDRAW' AND state='SUCCEEDED'
  UNION ALL SELECT 'WITHDRAW',id,'RELEASE',user_id,bean_amount,-bean_amount,0,updated_at
    FROM cash_order WHERE direction='WITHDRAW' AND locked_at IS NOT NULL AND state IN ('FAILED','REJECTED','CANCELED')
)
SELECT 'BUSINESS_FLOW',e.typ,e.biz,e.act,e.uid
FROM expected e LEFT JOIN wallet_flow f ON f.biz_type=e.typ AND f.biz_id=e.biz AND f.action_code=e.act AND f.user_id=e.uid
LEFT JOIN wallet_opening o ON o.user_id=e.uid
WHERE (f.id IS NULL AND (o.user_id IS NULL OR e.ts>o.closed_at))
   OR f.available_delta<>e.a OR f.frozen_delta<>e.f OR f.fee_amount<>e.fee
UNION ALL
SELECT 'UNEXPECTED_FLOW',f.biz_type,f.biz_id,f.action_code,f.user_id
FROM wallet_flow f
LEFT JOIN expected e ON f.biz_type=e.typ AND f.biz_id=e.biz AND f.action_code=e.act AND f.user_id=e.uid
WHERE e.uid IS NULL AND
 ((f.biz_type='PACKET' AND EXISTS (SELECT 1 FROM red_packet p WHERE p.id=f.biz_id))
  OR (f.biz_type IN ('DEPOSIT','WITHDRAW') AND EXISTS (SELECT 1 FROM cash_order c WHERE c.id=f.biz_id)));

SELECT 'FROZEN',w.user_id FROM wallet w
LEFT JOIN (SELECT user_id,SUM(bean_amount) pending FROM cash_order
           WHERE direction='WITHDRAW' AND locked_at IS NOT NULL AND state IN ('REVIEW','PROCESSING','UNKNOWN')
           GROUP BY user_id) c ON c.user_id=w.user_id
WHERE w.frozen<>COALESCE(c.pending,0);
COMMIT;
