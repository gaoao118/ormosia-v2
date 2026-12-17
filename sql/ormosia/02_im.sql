-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_im CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_im;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE retention_policy (
  id TINYINT PRIMARY KEY COMMENT '全平台消息策略，固定为1' CHECK (id=1),
  max_days INT UNSIGNED NOT NULL DEFAULT 90 COMMENT '平台消息最长保留天数' CHECK (max_days BETWEEN 1 AND 36500),
  claim_notice_days INT UNSIGNED NOT NULL DEFAULT 1 COMMENT '领取提示跨业务日保留天数' CHECK (claim_notice_days BETWEEN 1 AND 36500),
  business_tz VARCHAR(64) NOT NULL DEFAULT 'Asia/Shanghai' COMMENT '领取提示清理使用的业务时区',
  expired_through DATETIME(3) NOT NULL DEFAULT '1000-01-01 00:00:00' COMMENT '已过期消息截止水位，延长保留期不恢复',
  version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '留存策略版本',
  updated_by BIGINT COMMENT '最后修改管理员ID',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '策略更新时间'
) ENGINE=InnoDB COMMENT='平台上限覆盖存量，领取提示按业务日零点';
INSERT INTO retention_policy(id) VALUES (1);

CREATE TRIGGER retention_watermark BEFORE UPDATE ON retention_policy FOR EACH ROW
SET NEW.expired_through=GREATEST(OLD.expired_through,NEW.expired_through,
    TIMESTAMPADD(DAY,-CAST(OLD.max_days AS SIGNED),UTC_TIMESTAMP(3)),
    TIMESTAMPADD(DAY,-CAST(NEW.max_days AS SIGNED),UTC_TIMESTAMP(3))),
    NEW.version=OLD.version+1;

CREATE TABLE cleanup_batch (
  id BIGINT PRIMARY KEY COMMENT '清理批次ID',
  scope VARCHAR(12) NOT NULL COMMENT '本批清理范围' CHECK (scope IN ('PLATFORM','EXPIRY')),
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

CREATE TABLE conversation (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '会话ID',
  kind VARCHAR(12) NOT NULL COMMENT '会话类型，私聊、群聊或支付助手',
  direct_low BIGINT COMMENT '私聊双方较小用户ID',
  direct_high BIGINT COMMENT '私聊双方较大用户ID',
  group_id BIGINT UNIQUE COMMENT '群聊关联群ID',
  assistant_user_id BIGINT UNIQUE COMMENT '每人一个支付助手会话',
  auto_delete_days TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '会话自动销毁天数，0关闭',
  policy_version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '会话销毁策略版本',
  policy_changed_by BIGINT COMMENT '最后设置销毁策略的用户ID',
  policy_since_seq BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '策略生效的消息起始序号',
  last_change_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '已分配的最大群变更序号',
  min_change_seq BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '可补拉的最早群变更序号',
  last_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '会话最后分配的消息序号',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '会话更新时间',
  UNIQUE KEY uk_direct (direct_low,direct_high),
  UNIQUE KEY uk_conversation_kind(id,kind),
  CHECK (auto_delete_days IN (0,1,3,7,30)),
  CHECK ((kind='ASSISTANT')=(assistant_user_id IS NOT NULL)),
  CHECK ((kind='DIRECT' AND direct_low IS NOT NULL AND direct_high IS NOT NULL
          AND direct_low<direct_high AND group_id IS NULL)
      OR (kind='GROUP' AND group_id IS NOT NULL AND direct_low IS NULL AND direct_high IS NULL)
      OR (kind='ASSISTANT' AND group_id IS NULL AND direct_low IS NULL AND direct_high IS NULL
          AND auto_delete_days=0))
) ENGINE=InnoDB COMMENT='私聊双方按 ID 升序唯一，群会话与群一一对应';

CREATE TABLE conversation_member (
  user_id BIGINT NOT NULL COMMENT '成员用户ID',
  conversation_id BIGINT NOT NULL COMMENT '会话ID',
  conversation_kind VARCHAR(12) NOT NULL COMMENT '所属会话类型',
  enrollment_id BIGINT COMMENT '本次群成员版本',
  since_seq BIGINT UNSIGNED NOT NULL COMMENT '本次入群生效时 last_seq + 1；私聊为 1',
  read_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '本人已读至消息序号',
  clear_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '本人已清空至消息序号',
  pinned TINYINT NOT NULL DEFAULT 0 COMMENT '会话置顶标志',
  muted TINYINT NOT NULL DEFAULT 0 COMMENT '消息免打扰标志',
  active TINYINT NOT NULL DEFAULT 1 COMMENT '会话成员是否有效',
  last_activity DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '会话最近活动时间',
  PRIMARY KEY (user_id,conversation_id),
  KEY ix_recent (user_id,active,pinned,last_activity,conversation_id),
  KEY ix_fanout (conversation_id,active,user_id),
  FOREIGN KEY (conversation_id,conversation_kind) REFERENCES conversation(id,kind),
  CHECK (since_seq>0 AND ((conversation_kind='GROUP')=(enrollment_id IS NOT NULL))),
  CHECK (pinned IN (0,1) AND muted IN (0,1) AND active IN (0,1))
) ENGINE=InnoDB COMMENT='会话投影，真实群权限由社交服务裁决';

CREATE TABLE message (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '消息ID',
  conversation_id BIGINT NOT NULL COMMENT '所属会话ID',
  seq BIGINT UNSIGNED NOT NULL COMMENT '会话内递增消息序号',
  sender_id BIGINT NOT NULL COMMENT '0 仅供系统消息',
  client_msg_id VARBINARY(80) NOT NULL COMMENT '发送端生成的消息幂等标识',
  kind VARCHAR(16) NOT NULL COMMENT '消息类型，含媒体、红包卡片和系统消息',
  body JSON NOT NULL COMMENT '媒体对象键或卡片引用，无支付凭据',
  packet_id BIGINT UNIQUE COMMENT '红包卡片关联的唯一订单ID',
  target_id BIGINT COMMENT '仅发送人及指定收件人可读',
  system_subtype VARCHAR(16) COMMENT '系统消息子类型，普通、领取或退款',
  related_packet_id BIGINT COMMENT '多条提示可关联同一红包，不占卡片唯一键',
  sent_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '服务端发送时间',
  conversation_expires_at DATETIME(3) COMMENT '首次发送时按会话设置快照，关闭为 NULL',
  notice_expires_at DATETIME(3) COMMENT '领取提示次日零点由服务按时区转 UTC',
  packet_settled_at DATETIME(3) COMMENT '仅领完或退回完成，由钱包事件更新',
  purge_due_at DATETIME(3) GENERATED ALWAYS AS (
    CASE WHEN kind='PACKET' THEN GREATEST(conversation_expires_at,packet_settled_at)
         WHEN conversation_expires_at IS NULL THEN notice_expires_at
         WHEN notice_expires_at IS NULL THEN conversation_expires_at
         ELSE LEAST(conversation_expires_at,notice_expires_at) END
  ) STORED COMMENT '会话或通知到期清理时间，未结清红包受保护',
  deleted_for_all_at DATETIME(3) COMMENT '双向删除生效时间',
  recalled_at DATETIME(3) COMMENT '消息撤回时间',
  UNIQUE KEY uk_client (sender_id,client_msg_id),
  UNIQUE KEY uk_seq (conversation_id,seq),
  KEY ix_due (purge_due_at,id),
  KEY ix_platform (sent_at,id),
  KEY ix_kind (conversation_id,kind,seq),
  FOREIGN KEY (conversation_id) REFERENCES conversation(id),
  CHECK (seq>0),
  CHECK (kind IN ('TEXT','IMAGE','VOICE','VIDEO','CARD','EMOJI','FILE','PACKET','SYSTEM')),
  CHECK ((kind='SYSTEM')=(system_subtype IS NOT NULL)),
  CHECK (system_subtype IN ('GENERAL','CLAIM','REFUND')),
  CHECK ((COALESCE(system_subtype,'') IN ('CLAIM','REFUND'))=(related_packet_id IS NOT NULL)),
  CHECK ((COALESCE(system_subtype,'')='CLAIM')=(notice_expires_at IS NOT NULL)),
  CHECK (notice_expires_at IS NULL OR notice_expires_at>sent_at),
  CHECK (conversation_expires_at IS NULL OR
    TIMESTAMPDIFF(MICROSECOND,sent_at,conversation_expires_at) IN
    (86400000000,259200000000,604800000000,2592000000000)),
  CHECK (COALESCE(system_subtype,'')<>'REFUND' OR
         (sender_id=0 AND target_id IS NOT NULL AND conversation_expires_at IS NULL)),
  CHECK (kind='PACKET' OR packet_settled_at IS NULL),
  CHECK (kind NOT IN ('PACKET','SYSTEM') OR (recalled_at IS NULL AND deleted_for_all_at IS NULL)),
  CHECK ((kind='PACKET')=(packet_id IS NOT NULL))
) ENGINE=InnoDB COMMENT='会话内有序，撤回保留序号';

-- 新消息调用方序列化会话设置与发信。重试命中原记录，不重写倒计时。
CREATE TRIGGER message_timers BEFORE INSERT ON message FOR EACH ROW
SET NEW.conversation_expires_at=IF(NEW.system_subtype <=> 'REFUND',NULL,
      COALESCE(NEW.conversation_expires_at,(SELECT TIMESTAMPADD(DAY,NULLIF(c.auto_delete_days,0),NEW.sent_at)
        FROM conversation c WHERE c.id=NEW.conversation_id))),
    NEW.notice_expires_at=IF(NEW.system_subtype <=> 'CLAIM',
      COALESCE(NEW.notice_expires_at,(SELECT TIMESTAMPADD(HOUR,-8,
        TIMESTAMPADD(DAY,p.claim_notice_days,DATE(NEW.sent_at+INTERVAL 8 HOUR)))
        FROM retention_policy p WHERE p.id=1 AND p.business_tz='Asia/Shanghai')),NEW.notice_expires_at);

-- 读取时先排除过期行，不依赖清理任务调度时刻。
CREATE VIEW visible_message AS
SELECT m.* FROM message m JOIN retention_policy p ON p.id=1
WHERE m.sent_at>p.expired_through
  AND m.sent_at>TIMESTAMPADD(DAY,-CAST(p.max_days AS SIGNED),UTC_TIMESTAMP(3))
  AND (m.purge_due_at IS NULL OR m.purge_due_at>UTC_TIMESTAMP(3))
  AND m.deleted_for_all_at IS NULL AND m.recalled_at IS NULL;

CREATE TABLE message_hide (
  user_id BIGINT NOT NULL COMMENT '单向隐藏消息的用户ID',
  message_id BIGINT NOT NULL COMMENT '被隐藏的消息ID',
  hidden_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '单向隐藏时间',
  PRIMARY KEY(user_id,message_id),
  FOREIGN KEY(message_id) REFERENCES message(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='普通单删同步本人；退款通知仅本地，不写此表';

DELIMITER //
CREATE TRIGGER hide_ordinary_only BEFORE INSERT ON message_hide FOR EACH ROW
BEGIN
  IF EXISTS (SELECT 1 FROM message WHERE id=NEW.message_id AND
            (kind='PACKET' OR system_subtype IN ('CLAIM','REFUND'))) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Protected message or local-only notice';
  END IF;
END//
DELIMITER ;

-- 不含跨服务鉴权。调用前须校验群状态、当前 enrollment_id 和用户身份。
CREATE VIEW member_message AS
SELECT cm.user_id AS viewer_id,m.*
FROM conversation_member cm JOIN visible_message m ON cm.conversation_id=m.conversation_id
JOIN conversation c ON c.id=cm.conversation_id
LEFT JOIN message_hide h ON h.user_id=cm.user_id AND h.message_id=m.id
WHERE cm.active=1 AND m.seq>=cm.since_seq
  AND (m.target_id IS NULL OR cm.user_id IN (m.sender_id,m.target_id))
  AND (c.kind<>'ASSISTANT' OR c.assistant_user_id=cm.user_id)
  AND (m.kind='PACKET' OR m.system_subtype IN ('CLAIM','REFUND')
       OR (m.seq>cm.clear_seq AND h.message_id IS NULL));

CREATE TABLE group_change (
  conversation_id BIGINT NOT NULL COMMENT '群会话ID',
  conversation_kind VARCHAR(12) NOT NULL DEFAULT 'GROUP' COMMENT '会话类型，固定为群聊' CHECK (conversation_kind='GROUP'),
  change_seq BIGINT UNSIGNED NOT NULL COMMENT '群内递增变更序号',
  first_seq BIGINT UNSIGNED NOT NULL COMMENT '受影响的首条消息序号',
  last_seq BIGINT UNSIGNED NOT NULL COMMENT '受影响的末条消息序号',
  event_kind VARCHAR(16) NOT NULL COMMENT '变更类型，撤回、删除、过期或红包更新' CHECK (event_kind IN ('RECALL','DELETE','EXPIRE','PACKET_STATE')),
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '变更事件时间',
  PRIMARY KEY(conversation_id,change_seq),
  KEY ix_compact(created_at,conversation_id,change_seq),
  FOREIGN KEY(conversation_id,conversation_kind) REFERENCES conversation(id,kind),
  CHECK (first_seq>0 AND last_seq>=first_seq AND change_seq>0)
) ENGINE=InnoDB COMMENT='群变更每批一次，无正文，物理清理后仍可补拉';

CREATE TABLE user_feed (
  user_id BIGINT NOT NULL COMMENT '个人同步流所属用户ID',
  feed_seq BIGINT UNSIGNED NOT NULL COMMENT '用户内递增同步序号',
  event_id BIGINT NOT NULL COMMENT '来源事件ID',
  event_kind VARCHAR(24) NOT NULL COMMENT '需同步的个人事件类型',
  conversation_id BIGINT NOT NULL COMMENT '涉及的会话ID',
  message_id BIGINT COMMENT '涉及的消息ID',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '同步事件创建时间',
  PRIMARY KEY (user_id,feed_seq),
  UNIQUE KEY uk_feed_event (user_id,event_id),
  FOREIGN KEY (conversation_id) REFERENCES conversation(id),
  FOREIGN KEY (message_id) REFERENCES message(id),
  CHECK (feed_seq>0)
) ENGINE=InnoDB COMMENT='私聊、个人设置、定向及成员事件，普通群消息不逐人写入';

CREATE TABLE feed_head (
  user_id BIGINT NOT NULL PRIMARY KEY COMMENT '同步流所属用户ID',
  last_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '最近分配的同步序号',
  min_seq BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '可补拉的最早同步序号'
) ENGINE=InnoDB COMMENT='行锁分配用户序号，早于最小序号时按快照恢复';

CREATE TABLE device_cursor (
  user_id BIGINT NOT NULL COMMENT '设备所属用户ID',
  device_id BIGINT NOT NULL COMMENT '设备绑定ID',
  ack_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '设备已连续确认的个人同步序号',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '最后确认更新时间',
  PRIMARY KEY (user_id,device_id)
) ENGINE=InnoDB COMMENT='每设备最后连续确认序号，与用户已读位置分离';

CREATE TABLE favorite (
  user_id BIGINT NOT NULL COMMENT '收藏用户ID',
  message_id BIGINT NOT NULL COMMENT '被收藏消息ID',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '收藏时间',
  PRIMARY KEY (user_id,message_id),
  KEY ix_favorites (user_id,created_at),
  FOREIGN KEY (message_id) REFERENCES message(id)
) ENGINE=InnoDB COMMENT='仅保存引用，查询时重新校验可见性';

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
