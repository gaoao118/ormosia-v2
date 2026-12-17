-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_payment CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_payment;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE payment_channel (
  code VARCHAR(20) NOT NULL PRIMARY KEY COMMENT '支付渠道代码',
  method VARCHAR(16) NOT NULL COMMENT '渠道支持的充提方式',
  deposit_enabled TINYINT NOT NULL DEFAULT 0 COMMENT '充值业务启用开关',
  withdraw_enabled TINYINT NOT NULL DEFAULT 0 COMMENT '提现业务启用开关',
  config_ref VARCHAR(160) COMMENT '仅保存外部密钥配置引用',
  UNIQUE KEY uk_channel_method (code,method),
  CHECK ((code='TRON_USDT' AND method='TRC20') OR (code='ALIPAY_DIRECT' AND method='ALIPAY')
     OR (code IN ('XINSHENG','BAOFU','SAND') AND method='BANK')),
  CHECK (deposit_enabled IN (0,1) AND withdraw_enabled IN (0,1)),
  CHECK ((deposit_enabled=0 AND withdraw_enabled=0) OR NULLIF(TRIM(config_ref),'') IS NOT NULL)
) ENGINE=InnoDB COMMENT='防止环境误用，所有真实通道初始均关闭';

INSERT INTO payment_channel(code,method) VALUES
 ('TRON_USDT','TRC20'),('ALIPAY_DIRECT','ALIPAY'),
 ('XINSHENG','BANK'),('BAOFU','BANK'),('SAND','BANK');

CREATE TABLE payment_binding (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '支付绑定记录ID',
  user_id BIGINT NOT NULL COMMENT '绑定用户ID',
  channel_code VARCHAR(20) NOT NULL COMMENT '所属支付渠道代码',
  token_cipher VARBINARY(2048) NOT NULL COMMENT '签约令牌或收款地址密文',
  fingerprint BINARY(32) NOT NULL COMMENT '支付绑定去重指纹',
  display_hint VARCHAR(64) NOT NULL COMMENT '脱敏信息',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '绑定时间',
  revoked_at DATETIME(3) COMMENT '解绑时间',
  UNIQUE KEY uk_binding (user_id,channel_code,fingerprint),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code)
) ENGINE=InnoDB COMMENT='渠道签约引用或地址，禁止存储私钥和银行卡验证码';

CREATE TABLE deposit_address (
  id BIGINT PRIMARY KEY COMMENT '充值地址分配ID',
  user_id BIGINT NOT NULL COMMENT '地址归属用户ID',
  network VARCHAR(12) NOT NULL COMMENT '充值网络，固定TRC20' CHECK (network='TRC20'),
  address VARBINARY(128) NOT NULL COMMENT '链上充值地址',
  valid_from DATETIME(3) NOT NULL COMMENT '地址归属开始时间',
  valid_to DATETIME(3) COMMENT '地址归属结束时间',
  active_slot TINYINT GENERATED ALWAYS AS (IF(valid_to IS NULL,1,NULL)) STORED COMMENT '当前归属为1，限制同地址重复分配',
  UNIQUE KEY uk_address(network,address,active_slot),
  KEY ix_ownership(network,address,valid_from),
  CHECK (valid_to IS NULL OR valid_to>valid_from)
) ENGINE=InnoDB COMMENT='地址归属有效期，按入块时间归属，不存私钥';

CREATE TABLE chain_cursor (
  network VARCHAR(12) PRIMARY KEY COMMENT '扫描网络，固定TRC20' CHECK (network='TRC20'),
  last_height BIGINT UNSIGNED NOT NULL COMMENT '最近已处理区块高度',
  block_hash VARBINARY(64) NOT NULL COMMENT '游标所在区块哈希',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '扫描游标更新时间'
) ENGINE=InnoDB COMMENT='按确认区块推进，失败重扫使用同一事件键';

CREATE TABLE payment_order (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '渠道支付订单ID',
  wallet_order_id BIGINT NOT NULL UNIQUE COMMENT '对应钱包充提订单ID',
  user_id BIGINT NOT NULL COMMENT '业务用户ID',
  direction VARCHAR(10) NOT NULL COMMENT '交易方向，充值或提现',
  channel_code VARCHAR(20) NOT NULL COMMENT '执行渠道代码',
  merchant_reference VARBINARY(96) NOT NULL COMMENT '提交给渠道的商户单号',
  provider_reference VARBINARY(160) COMMENT '渠道返回的交易流水号',
  target_cipher VARBINARY(2048) COMMENT '收付款目标密文',
  amount DECIMAL(30,8) NOT NULL COMMENT '外部渠道交易金额，单位见币种',
  currency CHAR(4) NOT NULL COMMENT '外部币种，USDT或人民币',
  state VARCHAR(12) NOT NULL DEFAULT 'CREATED' COMMENT '支付状态，创建、已提交、未知、成功或失败',
  next_query_at DATETIME(3) COMMENT '下次主动查单时间',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '渠道单创建时间',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '渠道单最后更新时间',
  UNIQUE KEY uk_payment_channel (id,channel_code),
  UNIQUE KEY uk_merchant (channel_code,merchant_reference),
  UNIQUE KEY uk_provider (channel_code,provider_reference),
  KEY ix_retry (state,next_query_at),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code),
  CHECK (direction IN ('DEPOSIT','WITHDRAW') AND amount>0),
  CHECK ((channel_code='TRON_USDT' AND currency='USDT') OR (channel_code<>'TRON_USDT' AND currency='CNY')),
  CHECK (state IN ('CREATED','SUBMITTED','UNKNOWN','SUCCEEDED','FAILED'))
) ENGINE=InnoDB COMMENT='固定业务单与渠道，未知结果查原单';

CREATE TABLE chain_transfer (
  network VARCHAR(12) NOT NULL COMMENT '转账网络，固定TRC20' CHECK (network='TRC20'),
  tx_hash VARBINARY(64) NOT NULL COMMENT '链上交易哈希',
  log_index INT UNSIGNED NOT NULL COMMENT '交易内转账日志序号',
  token_contract VARBINARY(128) NOT NULL COMMENT '代币合约地址',
  to_address VARBINARY(128) NOT NULL COMMENT '链上收款地址',
  block_height BIGINT UNSIGNED NOT NULL COMMENT '交易所在区块高度',
  block_time DATETIME(3) NOT NULL COMMENT '交易有效入块时间',
  amount DECIMAL(30,8) NOT NULL COMMENT '链上实际转账数量，USDT' CHECK (amount>0),
  confirmations INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当前区块确认数',
  state VARCHAR(12) NOT NULL DEFAULT 'OBSERVED' COMMENT '扫描状态，观察、确认、已匹配、异常或回滚',
  payment_id BIGINT COMMENT '匹配的渠道支付订单ID',
  PRIMARY KEY(network,tx_hash,log_index),
  KEY ix_pending(state,block_height),
  FOREIGN KEY(payment_id) REFERENCES payment_order(id),
  CHECK (state IN ('OBSERVED','CONFIRMED','MATCHED','EXCEPTION','REVERSED')),
  CHECK (state<>'MATCHED' OR payment_id IS NOT NULL)
) ENGINE=InnoDB COMMENT='原始实收去重，超时报价或金额不符可暂未匹配订单';

CREATE TABLE payment_receipt (
  channel_code VARCHAR(20) NOT NULL COMMENT '来源渠道代码',
  source_event_key VARBINARY(192) NOT NULL COMMENT '原始通知或查单事件防重键',
  payment_id BIGINT NOT NULL COMMENT '对应渠道支付订单ID',
  payload_digest BINARY(32) NOT NULL COMMENT '已验签报文摘要',
  result VARCHAR(16) NOT NULL COMMENT '渠道返回的处理结果',
  received_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '通知或查单结果接收时间',
  PRIMARY KEY (channel_code,source_event_key),
  KEY ix_receipt (payment_id,received_at),
  FOREIGN KEY (channel_code) REFERENCES payment_channel(code),
  FOREIGN KEY (payment_id,channel_code) REFERENCES payment_order(id,channel_code)
) ENGINE=InnoDB COMMENT='已验证的通知或查询结果，链上事件键含网络、交易及日志序号';

CREATE TABLE reconcile_issue (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '对账差异ID',
  payment_id BIGINT NOT NULL COMMENT '涉及的渠道支付订单ID',
  issue_type VARCHAR(32) NOT NULL COMMENT '差异类型',
  opened_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '发现差异时间',
  resolved_at DATETIME(3) COMMENT '差异关闭时间',
  resolution VARCHAR(255) COMMENT '处理结果及说明',
  KEY ix_open (resolved_at,opened_at),
  FOREIGN KEY (payment_id) REFERENCES payment_order(id)
) ENGINE=InnoDB COMMENT='对账差异及处理结果';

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
