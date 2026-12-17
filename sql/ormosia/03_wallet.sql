-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_wallet CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_wallet;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE wallet (
  user_id BIGINT NOT NULL PRIMARY KEY COMMENT '钱包所属用户ID',
  available DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '可用红豆余额',
  frozen DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '提现等业务冻结的红豆余额',
  balance_version BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '连续余额版本，每次资金变动递增',
  auto_claim_targeted TINYINT NOT NULL DEFAULT 1 COMMENT '是否自动领取新专属红包',
  pin_failures INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '支付密码连续失败次数',
  pin_locked_until DATETIME(3) COMMENT '支付密码锁定截止时间',
  pin_hash VARCHAR(255) CHARACTER SET ascii COMMENT '支付密码独立加盐哈希',
  state VARCHAR(10) NOT NULL DEFAULT 'ACTIVE' COMMENT '钱包状态，正常、冻结或关闭',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '钱包开通时间',
  CHECK (available>=0 AND frozen>=0 AND auto_claim_targeted IN (0,1)),
  CHECK (state<>'CLOSED' OR (available=0 AND frozen=0)),
  CHECK (state IN ('ACTIVE','FROZEN','CLOSED'))
) ENGINE=InnoDB COMMENT='唯一红豆钱包，支付口令不得明文存储';

CREATE TABLE wallet_policy (
  id TINYINT PRIMARY KEY COMMENT '全局钱包配置，固定为1' CHECK (id=1),
  packet_fee_yuan DECIMAL(24,4) NOT NULL DEFAULT 0.0500 COMMENT '每单红包手续费，元，等额扣红豆，0免收' CHECK (packet_fee_yuan>=0),
  packet_days INT UNSIGNED NOT NULL DEFAULT 90 COMMENT '结清红包明细保留天数' CHECK (packet_days BETWEEN 1 AND 36500),
  bill_days INT UNSIGNED NOT NULL DEFAULT 365 COMMENT '钱包账单保留天数' CHECK (bill_days BETWEEN 1 AND 36500),
  pin_max_failures INT UNSIGNED NOT NULL DEFAULT 5 COMMENT '支付密码最大失败次数' CHECK (pin_max_failures>0),
  send_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '发红包总开关',
  direct_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '私聊红包开关',
  group_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '群红包开关',
  random_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '拼手气红包开关',
  claim_notify_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '红包领取提示开关',
  version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '钱包策略版本',
  updated_by BIGINT COMMENT '最后修改管理员ID',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '策略更新时间',
  CHECK (send_enabled IN (0,1) AND direct_enabled IN (0,1) AND group_enabled IN (0,1)
    AND random_enabled IN (0,1) AND claim_notify_enabled IN (0,1))
) ENGINE=InnoDB COMMENT='固定单笔费，1元对应1红豆，0免收。保留期不自动授权删除';
INSERT INTO wallet_policy(id) VALUES (1);
CREATE TRIGGER wallet_policy_version BEFORE UPDATE ON wallet_policy FOR EACH ROW
SET NEW.version=OLD.version+1;

CREATE TABLE cleanup_batch (
  id BIGINT PRIMARY KEY COMMENT '清理批次ID',
  scope VARCHAR(12) NOT NULL COMMENT '本批清理范围' CHECK (scope IN ('PACKET','BILL')),
  policy_version BIGINT UNSIGNED NOT NULL COMMENT '执行采用的保留策略版本',
  cutoff_at DATETIME(3) NOT NULL COMMENT '本批次清理截止时间',
  operator_id BIGINT NOT NULL COMMENT '清理操作人ID',
  state VARCHAR(10) NOT NULL DEFAULT 'PREVIEW' COMMENT '批次状态，预览、批准、运行、完成或失败',
  preview_count BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '预览命中数量',
  processed BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '累计处理行数',
  cursor_time DATETIME(3) COMMENT '断点游标的时间分量',
  cursor_id BIGINT COMMENT '断点游标的记录ID',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '批次创建时间',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '进度最后更新时间',
  KEY ix_state(state,updated_at),
  CHECK (state IN ('PREVIEW','APPROVED','RUNNING','FINISHED','FAILED')),
  CHECK ((cursor_time IS NULL)=(cursor_id IS NULL))
) ENGINE=InnoDB COMMENT='限定清理范围，试算审批与断点，建表不调度删除';

CREATE TABLE wallet_lock_event (
  id BIGINT PRIMARY KEY COMMENT '资金锁操作ID',
  user_id BIGINT NOT NULL COMMENT '钱包用户ID',
  operator_id BIGINT NOT NULL COMMENT '操作管理员ID',
  locked TINYINT NOT NULL COMMENT '操作结果，1锁定，0解除' CHECK (locked IN (0,1)),
  reason VARCHAR(255) NOT NULL COMMENT '资金锁变更原因',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '资金锁变更时间',
  KEY ix_lock(user_id,created_at),
  FOREIGN KEY(user_id) REFERENCES wallet(user_id)
) ENGINE=InnoDB COMMENT='后台资金锁审计，与支付密码锁及单笔提现占款独立';

-- 用户只读账单直接查询此表。业务写入账号只追加，不修改历史流水。
CREATE TABLE wallet_flow (
  id BIGINT PRIMARY KEY COMMENT '资金流水ID',
  user_id BIGINT NOT NULL COMMENT '钱包用户ID',
  biz_type VARCHAR(12) NOT NULL COMMENT '业务类型，红包、充值或提现',
  biz_id BIGINT NOT NULL COMMENT '红包或充提订单 ID，独立留存，不级联',
  action_code VARCHAR(12) NOT NULL COMMENT '账务动作，用于区分扣款、领取、退款等',
  available_delta DECIMAL(24,4) NOT NULL COMMENT '可用红豆变动额，支出为负',
  frozen_delta DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '冻结红豆变动额，解冻为负',
  available_after DECIMAL(24,4) NOT NULL COMMENT '变动后可用红豆余额',
  frozen_after DECIMAL(24,4) NOT NULL COMMENT '变动后冻结红豆余额',
  fee_amount DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '已包含在变动额，不重复扣减',
  balance_version BIGINT UNSIGNED NOT NULL COMMENT '入账后钱包连续版本',
  posted_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '流水入账时间',
  withdrawal_terminal BIGINT GENERATED ALWAYS AS
    (IF(biz_type='WITHDRAW' AND action_code IN ('PAYOUT','RELEASE'),biz_id,NULL)) VIRTUAL COMMENT '提现出款或解冻时的订单ID，保证两个终态互斥',
  UNIQUE KEY uk_terminal(withdrawal_terminal),
  UNIQUE KEY uk_action(biz_type,biz_id,action_code,user_id),
  UNIQUE KEY uk_version(user_id,balance_version),
  KEY ix_statement(user_id,posted_at,id),
  KEY ix_retire(posted_at,id),
  FOREIGN KEY(user_id) REFERENCES wallet(user_id),
  CHECK (balance_version>0 AND fee_amount>=0 AND available_after>=0 AND frozen_after>=0),
  CHECK (available_after>=available_delta AND frozen_after>=frozen_delta),
  CHECK (available_delta<>0 OR frozen_delta<>0),
  CHECK ((biz_type='PACKET' AND frozen_delta=0 AND
           ((action_code='SEND' AND available_delta < -fee_amount)
           OR (action_code IN ('CLAIM','REFUND') AND available_delta>0 AND fee_amount=0)))
      OR (biz_type='DEPOSIT' AND action_code='CREDIT' AND available_delta>0 AND frozen_delta=0)
      OR (biz_type='WITHDRAW' AND
          ((action_code='FREEZE' AND available_delta<0 AND frozen_delta=-available_delta AND fee_amount=0)
          OR (action_code='RELEASE' AND available_delta>0 AND frozen_delta=-available_delta AND fee_amount=0)
          OR (action_code='PAYOUT' AND available_delta=0 AND frozen_delta < -fee_amount)))
      OR (biz_type='ADJUST' AND action_code IN ('OPENING','REVERSAL') AND fee_amount=0))
) ENGINE=InnoDB COMMENT='一人一业务动作一条，余额快照及账单共用';

CREATE TABLE wallet_opening (
  user_id BIGINT PRIMARY KEY COMMENT '钱包用户ID',
  through_version BIGINT UNSIGNED NOT NULL COMMENT '已结转的最后连续余额版本',
  available DECIMAL(24,4) NOT NULL COMMENT '结转可用红豆余额',
  frozen DECIMAL(24,4) NOT NULL COMMENT '结转冻结红豆余额',
  total_fees DECIMAL(28,4) NOT NULL COMMENT '截至结转版本的累计手续费，红豆',
  closed_at DATETIME(3) NOT NULL COMMENT '结转完成时间',
  batch_id BIGINT NOT NULL COMMENT '关联的账单清理批次ID',
  FOREIGN KEY(user_id) REFERENCES wallet(user_id),
  CHECK (available>=0 AND frozen>=0 AND total_fees>=0)
) ENGINE=InnoDB COMMENT='核对通过后按连续版本结转，保留最后期初余额、防重水位';
CREATE TABLE retired_action (
  action_digest BINARY(32) PRIMARY KEY COMMENT '已清理业务动作的防重摘要',
  retired_at DATETIME(3) NOT NULL COMMENT '业务流水退出在线账单时间',
  retain_until DATETIME(3) NOT NULL COMMENT '防重摘要保留截止时间',
  KEY ix_retire(retain_until),
  CHECK (retain_until>retired_at)
) ENGINE=InnoDB COMMENT='物理清理前登记幂等摘要，覆盖允许重放窗口，无账单正文';

-- 仅一条当前配置；锁行切换版本。初始不提供虚构市场汇率。
CREATE TABLE usdt_pricing (
  version BIGINT UNSIGNED PRIMARY KEY COMMENT '汇率和充提费率版本',
  is_current TINYINT NOT NULL DEFAULT 1 COMMENT '是否当前生效版本' CHECK (is_current IN (0,1)),
  current_slot TINYINT GENERATED ALWAYS AS (IF(is_current=1,1,NULL)) STORED UNIQUE COMMENT '当前版本为1，限制最多一条生效记录',
  mode VARCHAR(8) NOT NULL DEFAULT 'MANUAL' COMMENT '报价模式，手动或自动' CHECK (mode IN ('MANUAL','AUTO')),
  rate DECIMAL(24,8) CHECK (rate>0) COMMENT '双向共用，红豆/USDT，未配置不可接单',
  source VARCHAR(80) COMMENT '行情来源或手动标识',
  updated_by BIGINT COMMENT '发布管理员ID',
  published_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '本版本发布时间',
  refresh_seconds INT GENERATED ALWAYS AS (IF(mode='AUTO',3600,NULL)) STORED COMMENT '自动更新间隔秒数，手动模式为空',
  deposit_fixed DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '充值固定手续费，红豆',
  deposit_ratio DECIMAL(10,8) NOT NULL DEFAULT 0 COMMENT '充值手续费比例，0.01为百分之一',
  withdraw_fixed DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '提现固定手续费，红豆',
  withdraw_ratio DECIMAL(10,8) NOT NULL DEFAULT 0 COMMENT '提现手续费比例，0.01为百分之一',
  UNIQUE KEY uk_rate_version(version,rate),
  CHECK (deposit_fixed>=0 AND withdraw_fixed>=0 AND deposit_ratio>=0 AND deposit_ratio<1
         AND withdraw_ratio>=0 AND withdraw_ratio<1)
) ENGINE=InnoDB COMMENT='手动价无到期时间，比例0.01代表百分之一';
INSERT INTO usdt_pricing(version) VALUES(1);

CREATE TABLE cash_order (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '充提订单ID',
  user_id BIGINT NOT NULL COMMENT '钱包用户ID',
  request_key VARBINARY(80) NOT NULL COMMENT '同一用户的下单幂等键',
  direction VARCHAR(10) NOT NULL COMMENT '资金方向，充值或提现',
  method VARCHAR(16) NOT NULL COMMENT '充提方式，TRC20、银行卡或支付宝',
  currency CHAR(4) NOT NULL COMMENT '外部币种，USDT或人民币',
  minimum_amount DECIMAL(30,8) NOT NULL COMMENT '下单最低额快照，充值按外部支付原额，提现按含费红豆总额',
  external_amount DECIMAL(30,8) NOT NULL COMMENT '外部充值或出款金额，单位见币种',
  bean_amount DECIMAL(24,4) NOT NULL COMMENT '实际入账或冻结的红豆总额',
  bean_fee DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '本单手续费，红豆',
  rate_version BIGINT UNSIGNED COMMENT '报价使用的汇率版本',
  bean_per_usdt DECIMAL(24,8) COMMENT '锁定汇率，每USDT对应红豆数',
  quoted_at DATETIME(3) COMMENT '服务端报价生成时间',
  quote_expires_at DATETIME(3) GENERATED ALWAYS AS (quoted_at + INTERVAL 10 MINUTE) STORED COMMENT 'USDT报价截止时间，生成后10分钟',
  locked_at DATETIME(3) COMMENT '提现确认冻结时间或充值有效入块时间，不以审核完成时间定价',
  pricing_snapshot JSON NOT NULL COMMENT '计价版本、费率、舍入及最低额配置键',
  state VARCHAR(16) NOT NULL DEFAULT 'NEW' COMMENT '充提订单处理状态',
  version BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '订单乐观锁版本',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '下单时间',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '订单最后更新时间',
  UNIQUE KEY uk_request (user_id,request_key),
  KEY ix_quote(state,quote_expires_at,id),
  FOREIGN KEY(rate_version,bean_per_usdt) REFERENCES usdt_pricing(version,rate),
  KEY ix_user_orders (user_id,created_at,id),
  KEY ix_reconcile (state,updated_at),
  FOREIGN KEY (user_id) REFERENCES wallet(user_id),
  CHECK (direction IN ('DEPOSIT','WITHDRAW')),
  CHECK ((method='TRC20' AND currency='USDT') OR (method IN ('BANK','ALIPAY') AND currency='CNY')),
  CONSTRAINT ck_cash_minimum CHECK (minimum_amount>=0 AND
    CASE WHEN direction='WITHDRAW' THEN bean_amount>=minimum_amount AND minimum_amount=TRUNCATE(minimum_amount,4)
         WHEN method='TRC20' THEN external_amount>=minimum_amount AND minimum_amount=TRUNCATE(minimum_amount,6)
         ELSE external_amount>=minimum_amount AND minimum_amount=TRUNCATE(minimum_amount,2) END),
  CHECK (external_amount>0 AND bean_amount>0 AND bean_fee>=0 AND
         (direction<>'WITHDRAW' OR bean_amount>bean_fee)),
  CHECK ((method='TRC20' AND quoted_at IS NOT NULL AND rate_version IS NOT NULL AND bean_per_usdt IS NOT NULL)
      OR (method<>'TRC20' AND quoted_at IS NULL AND rate_version IS NULL AND bean_per_usdt IS NULL)),
  CHECK (method<>'TRC20' OR locked_at IS NULL OR (locked_at>=quoted_at AND locked_at<quote_expires_at)),
  CHECK ((method<>'TRC20' AND direction='DEPOSIT') OR state NOT IN ('REVIEW','PROCESSING','UNKNOWN','SUCCEEDED') OR locked_at IS NOT NULL),
  CHECK (direction<>'WITHDRAW' OR state NOT IN ('REJECTED') OR locked_at IS NOT NULL),
  CHECK (state IN ('NEW','REVIEW','PROCESSING','UNKNOWN','SUCCEEDED','FAILED','REJECTED','CANCELED'))
) ENGINE=InnoDB COMMENT='充提业务单，外部金额为订单快照，不是第二余额';

-- 后台调整最低额仅影响新报价，处理存量订单时禁止改写校验口径。
DELIMITER //
CREATE TRIGGER cash_minimum_guard BEFORE UPDATE ON cash_order FOR EACH ROW
BEGIN
  IF NEW.minimum_amount<>OLD.minimum_amount OR NEW.direction<>OLD.direction
     OR NEW.method<>OLD.method OR NEW.currency<>OLD.currency THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Cash order minimum and payment method are immutable';
  END IF;
END//
DELIMITER ;

CREATE TABLE withdrawal_review (
  order_id BIGINT NOT NULL PRIMARY KEY COMMENT '提现订单ID',
  reviewer_id BIGINT NOT NULL COMMENT '审核管理员ID',
  decision VARCHAR(10) NOT NULL COMMENT '审核结论，通过或拒绝',
  reason VARCHAR(255) COMMENT '审核意见或拒绝理由',
  reviewed_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '审核完成时间',
  FOREIGN KEY (order_id) REFERENCES cash_order(id),
  CHECK (decision IN ('APPROVED','REJECTED'))
) ENGINE=InnoDB COMMENT='提现审核，后台管理员标识';

-- 预单的手续费和版本由数据库锁定。确认时在同一事务校验归属、有效期和余额。
CREATE TABLE packet_quote (
  id BIGINT PRIMARY KEY COMMENT '红包预单ID',
  sender_id BIGINT NOT NULL COMMENT '发包人用户ID',
  request_key VARBINARY(80) NOT NULL COMMENT '预单请求幂等键',
  payload_digest BINARY(32) NOT NULL COMMENT '请求参数摘要，防止确认时篡改',
  total_amount DECIMAL(24,4) NOT NULL COMMENT '预单红包本金，红豆' CHECK (total_amount>0),
  fee_amount DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '预单锁定的单笔手续费，红豆' CHECK (fee_amount>=0),
  policy_version BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '报价时钱包策略版本',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '预单创建时间',
  expires_at DATETIME(3) GENERATED ALWAYS AS (created_at + INTERVAL 5 MINUTE) STORED COMMENT '预单确认截止时间，创建后5分钟',
  consumed_at DATETIME(3) COMMENT '预单已使用时间',
  UNIQUE KEY uk_quote_request(sender_id,request_key),
  KEY ix_quote_expiry(expires_at,id),
  FOREIGN KEY(sender_id) REFERENCES wallet(user_id),
  CHECK (consumed_at IS NULL OR (consumed_at>=created_at AND consumed_at<expires_at))
) ENGINE=InnoDB COMMENT='五分钟报价，与 USDT 十分钟报价分开';
CREATE TRIGGER packet_quote_fee BEFORE INSERT ON packet_quote FOR EACH ROW
SET NEW.fee_amount=(SELECT packet_fee_yuan FROM wallet_policy WHERE id=1),
    NEW.policy_version=(SELECT version FROM wallet_policy WHERE id=1);

CREATE TABLE red_packet (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '红包订单ID',
  request_key VARBINARY(80) NOT NULL COMMENT '发包请求幂等键',
  sender_id BIGINT NOT NULL COMMENT '发包人用户ID',
  conversation_id BIGINT NOT NULL COMMENT '发送红包的会话ID',
  group_id BIGINT COMMENT '群红包所在群ID',
  recipient_id BIGINT COMMENT '私聊或专属红包指定收件人ID',
  kind VARCHAR(12) NOT NULL COMMENT '红包类型，私聊、等额、拼手气或专属',
  note VARCHAR(32) COMMENT '红包祝福语',
  quote_id BIGINT NOT NULL UNIQUE COMMENT '预单短期留存，不做级联',
  fee_amount DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '本单实收手续费，红豆' CHECK (fee_amount>=0),
  policy_version BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '扣款采用的钱包策略版本',
  auto_claim_requested TINYINT NOT NULL DEFAULT 0 COMMENT '发包时目标用户是否开启专属自动领',
  CHECK (auto_claim_requested IN (0,1) AND (auto_claim_requested=0 OR kind='TARGETED')),
  total_amount DECIMAL(24,4) NOT NULL COMMENT '红包本金总额，红豆',
  total_count INT UNSIGNED NOT NULL COMMENT '红包总份数',
  left_amount DECIMAL(24,4) NOT NULL COMMENT '尚未领取或退回的本金，红豆',
  left_count INT UNSIGNED NOT NULL COMMENT '待领取份数',
  refunded_amount DECIMAL(24,4) NOT NULL DEFAULT 0 COMMENT '累计退还的本金，红豆',
  state VARCHAR(12) NOT NULL DEFAULT 'OPEN' COMMENT '红包状态，待领、领完或已退回',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '发包时间',
  expires_at DATETIME(3) GENERATED ALWAYS AS (created_at + INTERVAL 24 HOUR) STORED COMMENT '领取截止时间，发包后24小时',
  settled_at DATETIME(3) COMMENT '领完或退款完成时间',
  version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '红包并发更新版本',
  KEY ix_settled(settled_at,id),
  KEY ix_unclaimed(group_id,state,created_at,id),
  UNIQUE KEY uk_request (sender_id,request_key),
  KEY ix_expire (state,expires_at,id),
  KEY ix_group_stats (group_id,created_at,sender_id),
  KEY ix_sent (sender_id,created_at),
  FOREIGN KEY (sender_id) REFERENCES wallet(user_id),
  CHECK (kind IN ('DIRECT','EQUAL','RANDOM','TARGETED')),
  CHECK ((kind='DIRECT' AND group_id IS NULL) OR (kind<>'DIRECT' AND group_id IS NOT NULL)),
  CHECK ((kind IN ('DIRECT','TARGETED') AND recipient_id IS NOT NULL AND total_count=1)
      OR (kind IN ('EQUAL','RANDOM') AND recipient_id IS NULL)),
  CHECK (total_count>0 AND total_amount>0 AND left_count<=total_count AND left_amount>=0),
  CHECK (refunded_amount>=0 AND left_amount+refunded_amount<=total_amount),
  CHECK (kind<>'DIRECT' OR sender_id<>recipient_id),
  CHECK ((state='OPEN')=(settled_at IS NULL)),
  CHECK (settled_at IS NULL OR settled_at>=created_at),
  CHECK (state<>'REFUNDED' OR settled_at>=expires_at),
  CHECK ((state='OPEN' AND left_count>0 AND left_amount>0 AND refunded_amount=0)
      OR (state='EMPTY' AND left_count=0 AND left_amount=0 AND refunded_amount=0)
      OR (state='REFUNDED' AND left_count=0 AND left_amount=0 AND refunded_amount>0))
) ENGINE=InnoDB COMMENT='本金、实际手续费与结清时间，余额扣款同事务';

CREATE TRIGGER packet_order_fee BEFORE INSERT ON red_packet FOR EACH ROW
SET NEW.fee_amount=(SELECT q.fee_amount FROM packet_quote q WHERE q.id=NEW.quote_id
    AND q.sender_id=NEW.sender_id AND q.request_key=NEW.request_key
    AND q.total_amount=NEW.total_amount AND q.consumed_at IS NOT NULL),
    NEW.policy_version=(SELECT policy_version FROM packet_quote WHERE id=NEW.quote_id),
    NEW.auto_claim_requested=IF(NEW.kind='TARGETED',
       (SELECT auto_claim_targeted FROM wallet WHERE user_id=NEW.recipient_id),0);

CREATE TABLE packet_claim (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '领取明细ID',
  packet_id BIGINT NOT NULL COMMENT '对应红包订单ID',
  user_id BIGINT NOT NULL COMMENT '领取用户ID',
  amount DECIMAL(24,4) NOT NULL COMMENT '实际领取红豆数',
  claim_method VARCHAR(12) NOT NULL DEFAULT 'MANUAL' COMMENT '领取方式，手动、专属自动或批量' CHECK (claim_method IN ('MANUAL','AUTO','BATCH')),
  claimed_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '领取入账时间',
  UNIQUE KEY uk_claim (packet_id,user_id),
  KEY ix_received (user_id,claimed_at),
  FOREIGN KEY (packet_id) REFERENCES red_packet(id),
  FOREIGN KEY (user_id) REFERENCES wallet(user_id),
  CHECK (amount>0)
) ENGINE=InnoDB COMMENT='每人每包最多领取一次';

-- 领取事务须先锁红包和相关用户，再插入明细，最后变更剩余本金与状态。
-- 群成员身份、角色及禁抢策略仍由服务判断，不能仅凭此触发器放行。
DELIMITER //
CREATE TRIGGER claim_guard BEFORE INSERT ON packet_claim FOR EACH ROW
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM red_packet p JOIN wallet w ON w.user_id=NEW.user_id
    WHERE p.id=NEW.packet_id AND w.state='ACTIVE' AND p.state='OPEN'
      AND NEW.claimed_at>=p.created_at AND NEW.claimed_at<p.expires_at
      AND NEW.amount<=p.left_amount
      AND (p.recipient_id IS NULL OR p.recipient_id=NEW.user_id)
      AND (NEW.claim_method='MANUAL'
        OR (NEW.claim_method='AUTO' AND p.kind='TARGETED'
            AND p.auto_claim_requested=1 AND w.auto_claim_targeted=1)
        OR (NEW.claim_method='BATCH' AND p.kind IN ('EQUAL','RANDOM')
            AND NEW.claimed_at>p.created_at+INTERVAL 10 MINUTE))
  ) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid packet, amount, time, recipient or claim method';
  END IF;
END//
DELIMITER ;

-- 仅是候选集。服务层另验群角色、入群时间、禁抢、未领、频控和账户状态。
CREATE VIEW overdue_group_packet AS
SELECT * FROM red_packet
WHERE state='OPEN' AND kind IN ('EQUAL','RANDOM') AND left_count>0
  AND created_at<UTC_TIMESTAMP(3)-INTERVAL 10 MINUTE AND expires_at>UTC_TIMESTAMP(3);

-- Insert with the domain write. A lease allows a crashed publisher to recover.
CREATE TABLE event_outbox (
  event_id BIGINT NOT NULL PRIMARY KEY COMMENT '本地事件唯一ID',
  aggregate_key VARCHAR(128) COLLATE utf8mb4_bin NOT NULL COMMENT '业务对象标识',
  aggregate_version BIGINT NOT NULL COMMENT '业务对象事件版本',
  event_type VARCHAR(64) NOT NULL COMMENT '领域事件类型',
  payload JSON NOT NULL COMMENT '待投递事件数据',
  state VARCHAR(10) NOT NULL DEFAULT 'READY' COMMENT '投递状态，待发、租用、已发或死信',
  attempts INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '累计投递尝试次数',
  due_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '下次可投递或租约到期时间',
  lease_token CHAR(36) CHARACTER SET ascii COLLATE ascii_bin COMMENT '当前投递租约标识',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '事件写入时间',
  sent_at DATETIME(3) COMMENT '投递成功时间',
  UNIQUE KEY uk_domain_event (aggregate_key,aggregate_version,event_type),
  KEY ix_publish (state,due_at,event_id),
  CHECK (state IN ('READY','LEASED','SENT','DEAD')),
  CHECK ((state='LEASED') = (lease_token IS NOT NULL))
) ENGINE=InnoDB COMMENT='本地事务事件，租约到期可重试';

CREATE TABLE event_inbox (
  consumer VARCHAR(64) NOT NULL COMMENT '消费方标识',
  event_id BIGINT NOT NULL COMMENT '已消费的事件ID，与消费方联合防重',
  received_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '事件接收时间',
  PRIMARY KEY (consumer,event_id),
  KEY ix_received (received_at)
) ENGINE=InnoDB COMMENT='与消费结果在同一事务写入';
