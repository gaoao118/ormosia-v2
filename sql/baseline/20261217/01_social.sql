-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_social CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_social;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE app_user (
  id BIGINT NOT NULL PRIMARY KEY,
  bean_no BIGINT NOT NULL UNIQUE COMMENT '红豆号，兼容旧 beanId',
  mobile_lookup BINARY(32) UNIQUE COMMENT '规范化手机号的带密钥摘要',
  mobile_cipher VARBINARY(512),
  password_hash VARCHAR(255) CHARACTER SET ascii,
  nickname VARCHAR(64) NOT NULL,
  avatar_key VARCHAR(255),
  state VARCHAR(12) NOT NULL DEFAULT 'ACTIVE',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  CHECK (state IN ('ACTIVE','SUSPENDED','CLOSED')),
  CHECK ((mobile_lookup IS NULL) = (mobile_cipher IS NULL))
) ENGINE=InnoDB COMMENT='App 账户，独立于后台 sys_user';

CREATE TABLE user_device (
  id BIGINT NOT NULL PRIMARY KEY,
  user_id BIGINT NOT NULL,
  installation_id VARBINARY(128) NOT NULL,
  platform VARCHAR(12) NOT NULL,
  push_token_cipher VARBINARY(2048),
  last_seen_at DATETIME(3),
  revoked_at DATETIME(3),
  UNIQUE KEY uk_install (user_id,installation_id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  CHECK (platform IN ('ANDROID','IOS','WEB'))
) ENGINE=InnoDB COMMENT='设备注册与推送目标，退出清除绑定';

CREATE TABLE contact_request (
  id BIGINT NOT NULL PRIMARY KEY,
  requester_id BIGINT NOT NULL,
  target_id BIGINT NOT NULL,
  note VARCHAR(255),
  state VARCHAR(12) NOT NULL DEFAULT 'PENDING',
  pending TINYINT GENERATED ALWAYS AS (IF(state='PENDING',1,NULL)) STORED,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  resolved_at DATETIME(3),
  FOREIGN KEY (requester_id) REFERENCES app_user(id),
  FOREIGN KEY (target_id) REFERENCES app_user(id),
  UNIQUE KEY uk_pending (requester_id,target_id,pending),
  KEY ix_requests (target_id,state,created_at),
  CHECK (requester_id<>target_id),
  CHECK (state IN ('PENDING','ACCEPTED','REJECTED','CANCELED'))
) ENGINE=InnoDB COMMENT='好友申请';

CREATE TABLE contact (
  user_id BIGINT NOT NULL,
  peer_id BIGINT NOT NULL,
  is_friend TINYINT NOT NULL DEFAULT 0,
  is_blocked TINYINT NOT NULL DEFAULT 0,
  alias_name VARCHAR(64),
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id,peer_id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  FOREIGN KEY (peer_id) REFERENCES app_user(id),
  CHECK (user_id<>peer_id AND is_friend IN (0,1) AND is_blocked IN (0,1))
) ENGINE=InnoDB COMMENT='有向关系，双方好友同事务写两行，拉黑单向生效';

CREATE TABLE chat_group (
  id BIGINT NOT NULL PRIMARY KEY,
  legacy_tid BIGINT UNIQUE,
  name VARCHAR(80) NOT NULL,
  avatar_key VARCHAR(255),
  owner_id BIGINT NOT NULL,
  join_policy VARCHAR(12) NOT NULL DEFAULT 'APPROVAL',
  protect_members TINYINT NOT NULL DEFAULT 1,
  mute_all TINYINT NOT NULL DEFAULT 0,
  helper_enabled TINYINT NOT NULL DEFAULT 0,
  show_amount TINYINT NOT NULL DEFAULT 0,
  show_targeted TINYINT NOT NULL DEFAULT 0,
  block_claims TINYINT NOT NULL DEFAULT 0,
  claim_interval_seconds INT UNSIGNED NOT NULL DEFAULT 0,
  version BIGINT NOT NULL DEFAULT 0,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  dissolved_at DATETIME(3),
  FOREIGN KEY (owner_id) REFERENCES app_user(id),
  CHECK (join_policy IN ('OPEN','APPROVAL','INVITE')),
  CHECK (protect_members IN (0,1) AND mute_all IN (0,1) AND helper_enabled IN (0,1)
    AND show_amount IN (0,1) AND show_targeted IN (0,1) AND block_claims IN (0,1))
) ENGINE=InnoDB COMMENT='群主以 owner_id 为准';

CREATE TABLE group_enrollment (
  id BIGINT NOT NULL PRIMARY KEY,
  group_id BIGINT NOT NULL,
  user_id BIGINT NOT NULL,
  inviter_id BIGINT,
  state VARCHAR(12) NOT NULL DEFAULT 'PENDING',
  active_slot TINYINT GENERATED ALWAYS AS (IF(state IN ('PENDING','JOINED'),1,NULL)) STORED,
  requested_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  joined_at DATETIME(3),
  left_at DATETIME(3),
  UNIQUE KEY uk_active (group_id,user_id,active_slot),
  UNIQUE KEY uk_enrollment (group_id,user_id,id),
  KEY ix_contribution (group_id,inviter_id,joined_at,user_id),
  KEY ix_review (group_id,state,requested_at),
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  FOREIGN KEY (inviter_id) REFERENCES app_user(id),
  CHECK (inviter_id IS NULL OR inviter_id<>user_id),
  CHECK (state IN ('PENDING','JOINED','LEFT','REJECTED','CANCELED')),
  CHECK ((state IN ('JOINED','LEFT')) = (joined_at IS NOT NULL)),
  CHECK ((state='LEFT') = (left_at IS NOT NULL)),
  CHECK (left_at IS NULL OR left_at>=joined_at)
) ENGINE=InnoDB COMMENT='每次申请一行，邀请统计与群贡献的事实记录';

CREATE TABLE group_member (
  group_id BIGINT NOT NULL,
  user_id BIGINT NOT NULL,
  enrollment_id BIGINT NOT NULL,
  is_admin TINYINT NOT NULL DEFAULT 0,
  group_alias VARCHAR(64),
  muted_until DATETIME(3),
  claim_blocked TINYINT NOT NULL DEFAULT 0,
  PRIMARY KEY (group_id,user_id),
  KEY ix_groups (user_id,group_id),
  FOREIGN KEY (group_id,user_id,enrollment_id) REFERENCES group_enrollment(group_id,user_id,id),
  CHECK (is_admin IN (0,1) AND claim_blocked IN (0,1))
) ENGINE=InnoDB COMMENT='仅当前成员，退群时结束 enrollment 并移除此行';

CREATE TABLE group_notice (
  id BIGINT NOT NULL PRIMARY KEY,
  group_id BIGINT NOT NULL,
  author_id BIGINT NOT NULL,
  content TEXT NOT NULL,
  pinned TINYINT NOT NULL DEFAULT 0,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  removed_at DATETIME(3),
  KEY ix_notices (group_id,pinned,created_at),
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (author_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='群公告';

CREATE TABLE group_helper (
  group_id BIGINT NOT NULL PRIMARY KEY,
  actor_id BIGINT NOT NULL,
  token_hash BINARY(32) NOT NULL UNIQUE,
  expires_at DATETIME(3) NOT NULL,
  revoked_at DATETIME(3),
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (actor_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='仅授权群消息发送，不能动用钱包';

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
