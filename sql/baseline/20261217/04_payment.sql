-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_payment CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_payment;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE payment_channel (
  code VARCHAR(20) NOT NULL PRIMARY KEY,
  method VARCHAR(16) NOT NULL,
  deposit_enabled TINYINT NOT NULL DEFAULT 0,
  withdraw_enabled TINYINT NOT NULL DEFAULT 0,
  config_ref VARCHAR(160) COMMENT '仅保存外部密钥配置引用',
  UNIQUE KEY uk_channel_method (code,method),
  CHECK (method IN ('BANK','ALIPAY','TRC20')),
  CHECK (deposit_enabled IN (0,1) AND withdraw_enabled IN (0,1)),
  CHECK ((deposit_enabled=0 AND withdraw_enabled=0) OR NULLIF(TRIM(config_ref),'') IS NOT NULL)
) ENGINE=InnoDB COMMENT='防止环境误用，所有真实通道初始均关闭';

INSERT INTO payment_channel(code,method) VALUES
 ('TRON_USDT','TRC20'),('ALIPAY_DIRECT','ALIPAY'),
 ('XINSHENG','BANK'),('BAOFU','BANK'),('SAND','BANK');

CREATE TABLE payment_binding (
  id BIGINT NOT NULL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  channel_code VARCHAR(20) NOT NULL,
  token_cipher VARBINARY(2048) NOT NULL,
  fingerprint BINARY(32) NOT NULL,
  display_hint VARCHAR(64) NOT NULL COMMENT '脱敏信息',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  revoked_at DATETIME(3),
  UNIQUE KEY uk_binding (user_id,channel_code,fingerprint),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code)
) ENGINE=InnoDB COMMENT='渠道签约引用或地址，禁止存储私钥和银行卡验证码';

CREATE TABLE payment_order (
  id BIGINT NOT NULL PRIMARY KEY,
  wallet_order_id BIGINT NOT NULL UNIQUE,
  user_id BIGINT NOT NULL,
  direction VARCHAR(10) NOT NULL,
  channel_code VARCHAR(20) NOT NULL,
  merchant_reference VARBINARY(96) NOT NULL,
  provider_reference VARBINARY(160),
  target_cipher VARBINARY(2048),
  amount DECIMAL(30,8) NOT NULL,
  currency CHAR(4) NOT NULL,
  state VARCHAR(12) NOT NULL DEFAULT 'CREATED',
  next_query_at DATETIME(3),
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  UNIQUE KEY uk_payment_channel (id,channel_code),
  UNIQUE KEY uk_merchant (channel_code,merchant_reference),
  UNIQUE KEY uk_provider (channel_code,provider_reference),
  KEY ix_retry (state,next_query_at),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code),
  CHECK (direction IN ('DEPOSIT','WITHDRAW') AND amount>0),
  CHECK ((channel_code='TRON_USDT' AND currency='USDT') OR (channel_code<>'TRON_USDT' AND currency='CNY')),
  CHECK (state IN ('CREATED','SUBMITTED','UNKNOWN','SUCCEEDED','FAILED'))
) ENGINE=InnoDB COMMENT='固定业务单与渠道，未知结果查原单';

CREATE TABLE payment_receipt (
  channel_code VARCHAR(20) NOT NULL,
  source_event_key VARBINARY(192) NOT NULL,
  payment_id BIGINT NOT NULL,
  payload_digest BINARY(32) NOT NULL,
  result VARCHAR(16) NOT NULL,
  received_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (channel_code,source_event_key),
  KEY ix_receipt (payment_id,received_at),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code),
  FOREIGN KEY (payment_id,channel_code) REFERENCES payment_order(id,channel_code)
) ENGINE=InnoDB COMMENT='已验证的通知或查询结果，链上事件键含网络、交易及日志序号';

CREATE TABLE reconcile_issue (
  id BIGINT NOT NULL PRIMARY KEY,
  payment_id BIGINT NOT NULL,
  issue_type VARCHAR(32) NOT NULL,
  opened_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  resolved_at DATETIME(3),
  resolution VARCHAR(255),
  KEY ix_open (resolved_at,opened_at),
  FOREIGN KEY (payment_id) REFERENCES payment_order(id)
) ENGINE=InnoDB COMMENT='对账差异及处理结果';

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
