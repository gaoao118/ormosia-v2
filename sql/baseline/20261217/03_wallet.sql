-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_wallet CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_wallet;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE wallet (
  user_id BIGINT NOT NULL PRIMARY KEY,
  pin_hash VARCHAR(255) CHARACTER SET ascii,
  state VARCHAR(10) NOT NULL DEFAULT 'ACTIVE',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  CHECK (state IN ('ACTIVE','FROZEN','CLOSED'))
) ENGINE=InnoDB COMMENT='唯一红豆钱包，支付口令不得明文存储';

CREATE TABLE ledger_account (
  id BIGINT NOT NULL PRIMARY KEY,
  owner_id BIGINT,
  bucket VARCHAR(16) NOT NULL,
  balance DECIMAL(24,4) NOT NULL DEFAULT 0,
  version BIGINT UNSIGNED NOT NULL DEFAULT 0,
  UNIQUE KEY uk_bucket (owner_id,bucket),
  FOREIGN KEY (owner_id) REFERENCES wallet(user_id),
  CHECK ((owner_id IS NOT NULL AND bucket IN ('AVAILABLE','FROZEN'))
      OR (owner_id IS NULL AND bucket IN ('ESCROW','CLEARING','FEE'))),
  CHECK (balance>=0 OR bucket='CLEARING')
) ENGINE=InnoDB COMMENT='红豆账本，清算科目可为负，用户和托管不可透支';

CREATE TABLE journal (
  id BIGINT NOT NULL PRIMARY KEY,
  biz_type VARCHAR(24) NOT NULL,
  biz_id BIGINT NOT NULL,
  action_code VARCHAR(24) NOT NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY uk_posting (biz_type,biz_id,action_code)
) ENGINE=InnoDB COMMENT='每个业务动作仅记一次，纠错追加冲正';

CREATE TABLE ledger_entry (
  journal_id BIGINT NOT NULL,
  line_no SMALLINT UNSIGNED NOT NULL,
  account_id BIGINT NOT NULL,
  delta DECIMAL(24,4) NOT NULL,
  balance_after DECIMAL(24,4) NOT NULL,
  account_version BIGINT UNSIGNED NOT NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (journal_id,line_no),
  UNIQUE KEY uk_account_version (account_id,account_version),
  KEY ix_history (account_id,created_at,journal_id),
  FOREIGN KEY (journal_id) REFERENCES journal(id),
  FOREIGN KEY (account_id) REFERENCES ledger_account(id),
  CHECK (delta<>0 AND line_no>0 AND account_version>0)
) ENGINE=InnoDB COMMENT='同一 journal 的 delta 之和必须为零，由记账事务校验';

CREATE TABLE cash_order (
  id BIGINT NOT NULL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  request_key VARBINARY(80) NOT NULL,
  direction VARCHAR(10) NOT NULL,
  method VARCHAR(16) NOT NULL,
  currency CHAR(4) NOT NULL,
  external_amount DECIMAL(30,8) NOT NULL,
  bean_amount DECIMAL(24,4) NOT NULL COMMENT '实际入账或冻结的红豆总额',
  bean_fee DECIMAL(24,4) NOT NULL DEFAULT 0,
  pricing_snapshot JSON NOT NULL COMMENT '计价版本、费率、舍入及限额',
  state VARCHAR(16) NOT NULL DEFAULT 'NEW',
  version BIGINT UNSIGNED NOT NULL DEFAULT 0,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  UNIQUE KEY uk_request (user_id,request_key),
  KEY ix_user_orders (user_id,created_at,id),
  KEY ix_reconcile (state,updated_at),
  FOREIGN KEY (user_id) REFERENCES wallet(user_id),
  CHECK (direction IN ('DEPOSIT','WITHDRAW')),
  CHECK ((method='TRC20' AND currency='USDT') OR (method IN ('BANK','ALIPAY') AND currency='CNY')),
  CHECK (external_amount>0 AND bean_amount>0 AND bean_fee>=0),
  CHECK (state IN ('NEW','REVIEW','PROCESSING','UNKNOWN','SUCCEEDED','FAILED','REJECTED','CANCELED'))
) ENGINE=InnoDB COMMENT='充提业务单，外部金额为订单快照，不是第二余额';

CREATE TABLE withdrawal_review (
  order_id BIGINT NOT NULL PRIMARY KEY,
  reviewer_id BIGINT NOT NULL,
  decision VARCHAR(10) NOT NULL,
  reason VARCHAR(255),
  reviewed_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  FOREIGN KEY (order_id) REFERENCES cash_order(id),
  CHECK (decision IN ('APPROVED','REJECTED'))
) ENGINE=InnoDB COMMENT='提现审核，后台管理员标识';

CREATE TABLE red_packet (
  id BIGINT NOT NULL PRIMARY KEY,
  request_key VARBINARY(80) NOT NULL,
  sender_id BIGINT NOT NULL,
  conversation_id BIGINT NOT NULL,
  group_id BIGINT,
  recipient_id BIGINT,
  kind VARCHAR(12) NOT NULL,
  note VARCHAR(120),
  total_amount DECIMAL(24,4) NOT NULL,
  total_count INT UNSIGNED NOT NULL,
  left_amount DECIMAL(24,4) NOT NULL,
  left_count INT UNSIGNED NOT NULL,
  refunded_amount DECIMAL(24,4) NOT NULL DEFAULT 0,
  state VARCHAR(12) NOT NULL DEFAULT 'OPEN',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  expires_at DATETIME(3) NOT NULL,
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
  CHECK (expires_at>created_at),
  CHECK ((state='OPEN' AND left_count>0 AND left_amount>0 AND refunded_amount=0)
      OR (state='EMPTY' AND left_count=0 AND left_amount=0 AND refunded_amount=0)
      OR (state='REFUNDED' AND left_count=0 AND left_amount=0 AND refunded_amount>0))
) ENGINE=InnoDB COMMENT='单次发包，余额划入托管后才产生红包卡片事件';

CREATE TABLE packet_claim (
  id BIGINT NOT NULL PRIMARY KEY,
  packet_id BIGINT NOT NULL,
  user_id BIGINT NOT NULL,
  amount DECIMAL(24,4) NOT NULL,
  claimed_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  UNIQUE KEY uk_claim (packet_id,user_id),
  KEY ix_received (user_id,claimed_at),
  FOREIGN KEY (packet_id) REFERENCES red_packet(id),
  FOREIGN KEY (user_id) REFERENCES wallet(user_id),
  CHECK (amount>0)
) ENGINE=InnoDB COMMENT='每人每包最多领取一次';

-- Insert with the domain write. A lease allows a crashed publisher to recover.
CREATE TABLE event_outbox (
  event_id BIGINT NOT NULL PRIMARY KEY,
  aggregate_key VARCHAR(128) COLLATE utf8mb4_bin NOT NULL,
  aggregate_version BIGINT NOT NULL,
  event_type VARCHAR(64) NOT NULL,
  payload JSON NOT NULL,
  state VARCHAR(10) NOT NULL DEFAULT 'READY',
  attempts INT UNSIGNED NOT NULL DEFAULT 0,
  due_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  lease_token CHAR(36) CHARACTER SET ascii COLLATE ascii_bin,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  sent_at DATETIME(3),
  UNIQUE KEY uk_domain_event (aggregate_key,aggregate_version,event_type),
  KEY ix_publish (state,due_at,event_id),
  CHECK (state IN ('READY','LEASED','SENT','DEAD')),
  CHECK ((state='LEASED') = (lease_token IS NOT NULL))
) ENGINE=InnoDB COMMENT='本地事务事件，租约到期可重试';

CREATE TABLE event_inbox (
  consumer VARCHAR(64) NOT NULL,
  event_id BIGINT NOT NULL,
  received_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (consumer,event_id),
  KEY ix_received (received_at)
) ENGINE=InnoDB COMMENT='与消费结果在同一事务写入';
