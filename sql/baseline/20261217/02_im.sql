-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_im CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_im;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE conversation (
  id BIGINT NOT NULL PRIMARY KEY,
  kind VARCHAR(12) NOT NULL,
  direct_low BIGINT,
  direct_high BIGINT,
  group_id BIGINT UNIQUE,
  last_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  UNIQUE KEY uk_direct (direct_low,direct_high),
  CHECK ((kind='DIRECT' AND direct_low IS NOT NULL AND direct_high IS NOT NULL
          AND direct_low<direct_high AND group_id IS NULL)
      OR (kind='GROUP' AND group_id IS NOT NULL AND direct_low IS NULL AND direct_high IS NULL))
) ENGINE=InnoDB COMMENT='私聊双方按 ID 升序唯一，群会话与群一一对应';

CREATE TABLE conversation_member (
  user_id BIGINT NOT NULL,
  conversation_id BIGINT NOT NULL,
  since_seq BIGINT UNSIGNED NOT NULL DEFAULT 1,
  read_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,
  clear_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,
  pinned TINYINT NOT NULL DEFAULT 0,
  muted TINYINT NOT NULL DEFAULT 0,
  active TINYINT NOT NULL DEFAULT 1,
  last_activity DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id,conversation_id),
  KEY ix_recent (user_id,active,pinned,last_activity,conversation_id),
  KEY ix_fanout (conversation_id,active,user_id),
  FOREIGN KEY (conversation_id) REFERENCES conversation(id),
  CHECK (pinned IN (0,1) AND muted IN (0,1) AND active IN (0,1))
) ENGINE=InnoDB COMMENT='会话投影，真实群权限由社交服务裁决';

CREATE TABLE message (
  id BIGINT NOT NULL PRIMARY KEY,
  conversation_id BIGINT NOT NULL,
  seq BIGINT UNSIGNED NOT NULL,
  sender_id BIGINT NOT NULL COMMENT '0 仅供系统消息',
  client_msg_id VARBINARY(80) NOT NULL,
  kind VARCHAR(16) NOT NULL,
  body JSON NOT NULL COMMENT '媒体对象键或卡片引用，无支付凭据',
  packet_id BIGINT UNIQUE,
  target_id BIGINT COMMENT '仅发送人及指定收件人可读',
  sent_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  recalled_at DATETIME(3),
  UNIQUE KEY uk_client (sender_id,client_msg_id),
  UNIQUE KEY uk_seq (conversation_id,seq),
  KEY ix_kind (conversation_id,kind,seq),
  FOREIGN KEY (conversation_id) REFERENCES conversation(id),
  CHECK (seq>0),
  CHECK (kind IN ('TEXT','IMAGE','VOICE','VIDEO','CARD','EMOJI','PACKET','SYSTEM')),
  CHECK ((kind='PACKET')=(packet_id IS NOT NULL))
) ENGINE=InnoDB COMMENT='会话内有序，撤回保留序号';

CREATE TABLE user_feed (
  user_id BIGINT NOT NULL,
  feed_seq BIGINT UNSIGNED NOT NULL,
  event_id BIGINT NOT NULL,
  event_kind VARCHAR(24) NOT NULL,
  conversation_id BIGINT NOT NULL,
  message_id BIGINT,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id,feed_seq),
  UNIQUE KEY uk_feed_event (user_id,event_id),
  FOREIGN KEY (conversation_id) REFERENCES conversation(id),
  FOREIGN KEY (message_id) REFERENCES message(id),
  CHECK (feed_seq>0)
) ENGINE=InnoDB COMMENT='按用户的可见变更流，含撤回、已读和会话设置变更';

CREATE TABLE feed_head (
  user_id BIGINT NOT NULL PRIMARY KEY,
  last_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,
  min_seq BIGINT UNSIGNED NOT NULL DEFAULT 1
) ENGINE=InnoDB COMMENT='行锁分配用户序号，早于最小序号时按快照恢复';

CREATE TABLE device_cursor (
  user_id BIGINT NOT NULL,
  device_id BIGINT NOT NULL,
  ack_seq BIGINT UNSIGNED NOT NULL DEFAULT 0,
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id,device_id)
) ENGINE=InnoDB COMMENT='每设备最后连续确认序号，与用户已读位置分离';

CREATE TABLE favorite (
  user_id BIGINT NOT NULL,
  message_id BIGINT NOT NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id,message_id),
  KEY ix_favorites (user_id,created_at),
  FOREIGN KEY (message_id) REFERENCES message(id)
) ENGINE=InnoDB COMMENT='仅保存引用，查询时重新校验可见性';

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
