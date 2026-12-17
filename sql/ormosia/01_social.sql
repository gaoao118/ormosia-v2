-- MySQL 8.0.16+ / InnoDB. Fresh schema only. Stop on first error.
CREATE DATABASE ormosia_social CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE ormosia_social;
SET NAMES utf8mb4;
SET time_zone = '+00:00';

CREATE TABLE app_user (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '用户ID',
  login_name VARCHAR(64) COLLATE utf8mb4_0900_as_ci NOT NULL UNIQUE COMMENT '私有规范化登录名',
  verify_each_login TINYINT NOT NULL DEFAULT 0 COMMENT '是否每次登录都追加一次验证',
  require_friend_approval TINYINT NOT NULL DEFAULT 1 COMMENT '好友请求是否需要本人审核',
  confirm_group_invite TINYINT NOT NULL DEFAULT 1 COMMENT '入群邀请是否需本人确认',
  credential_version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '凭据版本，重置后使旧挑战失效',
  nickname_changed_at DATETIME(3) COMMENT '最近一次修改昵称时间',
  global_muted_until DATETIME(3) COMMENT '全局禁言截止时间',
  closed_at DATETIME(3) COMMENT '注销完成时间',
  bean_no BIGINT NOT NULL UNIQUE COMMENT '红豆号，兼容旧 beanId',
  mobile_lookup BINARY(32) UNIQUE COMMENT '规范化手机号的带密钥摘要',
  mobile_cipher VARBINARY(512) COMMENT '预留手机号密文',
  mobile_verified_at DATETIME(3) COMMENT '手机号验证通过时间',
  password_hash VARCHAR(255) CHARACTER SET ascii NOT NULL COMMENT '登录密码加盐哈希',
  nickname VARCHAR(10) NOT NULL UNIQUE COMMENT '公开昵称',
  avatar_key VARCHAR(255) COMMENT '头像对象键',
  state VARCHAR(12) NOT NULL DEFAULT 'ACTIVE' COMMENT '账号状态，正常、停用或注销',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '注册时间',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '账号资料更新时间',
  CHECK (CHAR_LENGTH(TRIM(login_name))>0 AND OCTET_LENGTH(login_name)=OCTET_LENGTH(TRIM(login_name))),
  CHECK (CHAR_LENGTH(TRIM(nickname))>0 AND CHAR_LENGTH(TRIM(password_hash))>0),
  CHECK (verify_each_login IN (0,1) AND require_friend_approval IN (0,1) AND confirm_group_invite IN (0,1)),
  CHECK ((mobile_lookup IS NULL)=(mobile_verified_at IS NULL)),
  CHECK ((state='CLOSED')=(closed_at IS NOT NULL)),
  CHECK (state IN ('ACTIVE','SUSPENDED','CLOSED')),
  CHECK ((mobile_lookup IS NULL) = (mobile_cipher IS NULL))
) ENGINE=InnoDB COMMENT='App 账户，独立于后台 sys_user';

CREATE TABLE social_policy (
  id TINYINT PRIMARY KEY COMMENT '全局社交配置，固定为1' CHECK (id=1),
  mobile_entry_enabled TINYINT NOT NULL DEFAULT 0 COMMENT '手机号入口开关，不含短信验证' CHECK (mobile_entry_enabled IN (0,1)),
  registration_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '开放注册开关' CHECK (registration_enabled IN (0,1)),
  challenge_max_failures INT UNSIGNED COMMENT '空值使用服务端默认限流策略',
  challenge_cooldown_seconds INT UNSIGNED COMMENT '验证失败冷却秒数',
  login_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '开放登录开关' CHECK (login_enabled IN (0,1)),
  alias_changes_daily INT UNSIGNED NOT NULL DEFAULT 1 COMMENT '每日群昵称修改次数上限',
  nickname_interval_hours INT UNSIGNED NOT NULL DEFAULT 168 COMMENT '个人昵称最短修改间隔，小时',
  friend_requests_daily INT UNSIGNED NOT NULL DEFAULT 30 COMMENT '每日好友申请上限',
  friend_interval_seconds INT UNSIGNED NOT NULL DEFAULT 6 COMMENT '两次好友申请最小间隔，秒',
  searches_daily INT UNSIGNED NOT NULL DEFAULT 100 COMMENT '每日账号搜索次数上限',
  ip_search_count INT UNSIGNED NOT NULL DEFAULT 5 COMMENT '单IP窗口内最大搜索次数',
  ip_search_seconds INT UNSIGNED NOT NULL DEFAULT 30 COMMENT '单IP搜索统计窗口，秒',
  business_tz VARCHAR(64) NOT NULL DEFAULT 'Asia/Shanghai' COMMENT '每日额度重置时区',
  version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '社交策略版本',
  updated_by BIGINT COMMENT '最后修改管理员ID',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '策略更新时间'
) ENGINE=InnoDB COMMENT='每日额度按账号跨端统计，手机号入口不授予短信能力';
INSERT INTO social_policy(id) VALUES (1);

-- 注册事务中同时写入三个不同槽位，问题指纹由服务端按用户做密钥摘要。
CREATE TABLE security_question (
  user_id BIGINT NOT NULL COMMENT '题目所属用户ID',
  slot TINYINT NOT NULL COMMENT '密保题编号，1至3' CHECK (slot IN (1,2,3)),
  question_cipher VARBINARY(1024) NOT NULL COMMENT '自定义问题密文',
  question_digest BINARY(32) NOT NULL COMMENT '同用户题目去重摘要',
  answer_hash VARCHAR(255) CHARACTER SET ascii NOT NULL COMMENT '密保答案独立加盐慢哈希',
  PRIMARY KEY(user_id,slot),
  UNIQUE KEY uk_question(user_id,question_digest),
  FOREIGN KEY(user_id) REFERENCES app_user(id),
  CHECK (OCTET_LENGTH(question_cipher)>0 AND CHAR_LENGTH(TRIM(answer_hash))>0)
) ENGINE=InnoDB COMMENT='三题抽一，答案只存独立加盐的慢哈希';

CREATE TABLE passkey_credential (
  credential_id VARBINARY(1024) PRIMARY KEY COMMENT 'WebAuthn凭据标识',
  user_id BIGINT NOT NULL COMMENT '凭据所属用户ID',
  public_key VARBINARY(2048) NOT NULL COMMENT '验证签名的凭据公钥',
  sign_count BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '认证器签名计数',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '绑定时间',
  revoked_at DATETIME(3) COMMENT '撤销时间',
  KEY ix_passkey(user_id,revoked_at),
  FOREIGN KEY(user_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='可选通行密钥，不保存私钥或生物特征';

CREATE TABLE totp_credential (
  user_id BIGINT PRIMARY KEY COMMENT '验证器所属用户ID',
  seed_cipher VARBINARY(512) NOT NULL COMMENT '动态口令种子密文',
  key_version INT UNSIGNED NOT NULL COMMENT '种子加密密钥版本',
  verified_at DATETIME(3) COMMENT '首次验证通过时间',
  last_used_step BIGINT UNSIGNED COMMENT '最近成功使用的时间步，防重放',
  revoked_at DATETIME(3) COMMENT '解绑时间',
  FOREIGN KEY(user_id) REFERENCES app_user(id),
  CHECK (verified_at IS NULL OR last_used_step IS NOT NULL)
) ENGINE=InnoDB COMMENT='谷歌验证器，首验后启用，按时间步防重放';

CREATE TABLE verification_challenge (
  token_hash BINARY(32) PRIMARY KEY COMMENT '一次性验证令牌摘要',
  user_id BIGINT NOT NULL COMMENT '被验证用户ID',
  session_hash BINARY(32) NOT NULL COMMENT '发起会话绑定摘要',
  purpose VARCHAR(16) NOT NULL COMMENT '用途，登录、找回、修改安全设置或提现',
  credential_version BIGINT UNSIGNED NOT NULL COMMENT '签发时的用户凭据版本',
  question_slot TINYINT COMMENT '本次固定抽取的密保题编号',
  failures INT UNSIGNED NOT NULL DEFAULT 0 COMMENT '累计验证失败次数',
  passed_by VARCHAR(12) COMMENT '通过方式，密保、动态口令或通行密钥',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '签发时间',
  expires_at DATETIME(3) NOT NULL COMMENT '挑战过期时间',
  consumed_at DATETIME(3) COMMENT '验证通过并消费时间',
  KEY ix_expiry(expires_at),
  KEY ix_user_challenge(user_id,purpose,expires_at),
  FOREIGN KEY(user_id) REFERENCES app_user(id),
  FOREIGN KEY(user_id,question_slot) REFERENCES security_question(user_id,slot),
  CHECK (purpose IN ('LOGIN','LOGIN_RESET','PAY_RESET','SECURITY_CHANGE','WITHDRAW')),
  CHECK (expires_at>created_at AND (consumed_at IS NULL OR
         (consumed_at>=created_at AND consumed_at<expires_at))),
  CHECK ((consumed_at IS NULL)=(passed_by IS NULL)),
  CHECK (passed_by IN ('QUESTION','TOTP','PASSKEY')),
  CHECK (passed_by IS NULL OR passed_by<>'QUESTION' OR question_slot IS NOT NULL)
) ENGINE=InnoDB COMMENT='一个用途一次挑战，任选一种方式原子消费，无原机批准';

CREATE TABLE registration_code (
  code VARBINARY(64) PRIMARY KEY COMMENT '注册邀请码',
  inviter_id BIGINT NOT NULL COMMENT '邀请码所属用户ID',
  disabled_at DATETIME(3) COMMENT '邀请码停用时间',
  UNIQUE KEY uk_code_owner(code,inviter_id),
  FOREIGN KEY(inviter_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='注册邀请码与邀请人';

CREATE TABLE registration_invite (
  user_id BIGINT PRIMARY KEY COMMENT '注册用户ID，首次绑定后唯一',
  inviter_id BIGINT NOT NULL COMMENT '注册邀请人ID',
  code VARBINARY(64) NOT NULL COMMENT '注册时使用的邀请码',
  bound_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '邀请关系绑定时间',
  FOREIGN KEY(user_id) REFERENCES app_user(id),
  FOREIGN KEY(code,inviter_id) REFERENCES registration_code(code,inviter_id),
  CHECK (user_id<>inviter_id)
) ENGINE=InnoDB COMMENT='仅首次绑定，和双向 contact 及通知事件同事务';

CREATE TABLE keyword_rule (
  id BIGINT PRIMARY KEY COMMENT '关键词规则ID',
  keyword VARCHAR(128) NOT NULL COMMENT '待匹配关键词',
  scope VARCHAR(12) NOT NULL COMMENT '适用范围，私聊、群聊或好友申请' CHECK (scope IN ('DIRECT','GROUP','FRIEND')),
  action VARCHAR(8) NOT NULL COMMENT '命中后拒绝或静默拦截' CHECK (action IN ('REJECT','SILENT')),
  enabled TINYINT NOT NULL DEFAULT 0 COMMENT '规则启用开关' CHECK (enabled IN (0,1)),
  version BIGINT UNSIGNED NOT NULL DEFAULT 1 COMMENT '关键词规则版本',
  updated_by BIGINT COMMENT '最后修改管理员ID',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '规则更新时间',
  UNIQUE KEY uk_scope_keyword(scope,keyword),
  CHECK (CHAR_LENGTH(TRIM(keyword))>0)
) ENGINE=InnoDB COMMENT='反垃圾关键词规则';
INSERT INTO keyword_rule(id,keyword,scope,action) VALUES
  (1,'恭喜你发现了一个彩蛋','DIRECT','REJECT'),(2,'爆粉','FRIEND','SILENT');

CREATE TABLE keyword_daily (
  rule_id BIGINT NOT NULL COMMENT '命中的关键词规则ID',
  business_date DATE NOT NULL COMMENT '命中统计业务日期',
  hits BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '当日累计命中次数',
  PRIMARY KEY(rule_id,business_date)
) ENGINE=InnoDB COMMENT='保留历史计数，不存命中正文';

CREATE TABLE user_device (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '设备绑定ID',
  user_id BIGINT NOT NULL COMMENT '设备所属用户ID',
  installation_id VARBINARY(128) NOT NULL COMMENT '客户端安装实例标识',
  platform VARCHAR(12) NOT NULL COMMENT '平台，安卓、iOS或网页',
  push_token_cipher VARBINARY(2048) COMMENT '推送令牌密文',
  last_seen_at DATETIME(3) COMMENT '设备最近活跃时间',
  revoked_at DATETIME(3) COMMENT '设备授权撤销时间',
  UNIQUE KEY uk_install (user_id,installation_id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  CHECK (platform IN ('ANDROID','IOS','WEB'))
) ENGINE=InnoDB COMMENT='设备注册与推送目标，退出清除绑定';

CREATE TABLE contact_request (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '好友申请ID',
  requester_id BIGINT NOT NULL COMMENT '发起人用户ID',
  target_id BIGINT NOT NULL COMMENT '目标用户ID',
  source VARCHAR(20) NOT NULL COMMENT '添加好友的来源',
  note VARCHAR(32) COMMENT '申请验证文字',
  alias_name VARCHAR(64) COMMENT '申请时填写的好友备注',
  state VARCHAR(12) NOT NULL DEFAULT 'PENDING' COMMENT '申请状态，待处理、通过、拒绝或取消',
  pending TINYINT GENERATED ALWAYS AS (IF(state='PENDING',1,NULL)) STORED COMMENT '仅待处理时为1，限制重复申请',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '申请发起时间',
  resolved_at DATETIME(3) COMMENT '申请处理完成时间',
  FOREIGN KEY (requester_id) REFERENCES app_user(id),
  FOREIGN KEY (target_id) REFERENCES app_user(id),
  UNIQUE KEY uk_pending (requester_id,target_id,pending),
  KEY ix_requests (target_id,state,created_at),
  CHECK (requester_id<>target_id),
  CHECK (state IN ('PENDING','ACCEPTED','REJECTED','CANCELED'))
) ENGINE=InnoDB COMMENT='好友申请';

CREATE TABLE contact (
  user_id BIGINT NOT NULL COMMENT '关系所属用户ID',
  peer_id BIGINT NOT NULL COMMENT '对方用户ID',
  is_friend TINYINT NOT NULL DEFAULT 0 COMMENT '是否已为好友',
  is_blocked TINYINT NOT NULL DEFAULT 0 COMMENT '本人是否已拉黑对方',
  alias_name VARCHAR(64) COMMENT '本人对好友的备注名',
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3) COMMENT '关系最后变更时间',
  PRIMARY KEY (user_id,peer_id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  FOREIGN KEY (peer_id) REFERENCES app_user(id),
  CHECK (user_id<>peer_id AND is_friend IN (0,1) AND is_blocked IN (0,1))
) ENGINE=InnoDB COMMENT='有向关系，双方好友同事务写两行，拉黑单向生效';

-- 注册事务内自动建立双向好友关系。旧绑定重试由 user_id 唯一键拦截。
DELIMITER //
CREATE TRIGGER registration_friend AFTER INSERT ON registration_invite FOR EACH ROW
BEGIN
  IF NOT EXISTS (SELECT 1 FROM registration_code WHERE code=NEW.code AND disabled_at IS NULL)
     OR EXISTS (SELECT 1 FROM contact WHERE is_blocked=1 AND
          ((user_id=NEW.user_id AND peer_id=NEW.inviter_id) OR
           (user_id=NEW.inviter_id AND peer_id=NEW.user_id)))
     OR EXISTS (SELECT 1 FROM app_user WHERE id IN (NEW.user_id,NEW.inviter_id) AND state<>'ACTIVE') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Unavailable invitation or blocked contact';
  END IF;
  INSERT INTO contact(user_id,peer_id,is_friend)
    VALUES (NEW.user_id,NEW.inviter_id,1),(NEW.inviter_id,NEW.user_id,1)
    ON DUPLICATE KEY UPDATE is_friend=1;
END//
DELIMITER ;

CREATE VIEW login_ready AS
SELECT u.id,u.login_name,u.credential_version,u.verify_each_login
FROM app_user u WHERE u.state='ACTIVE' AND
  (SELECT COUNT(*) FROM security_question q WHERE q.user_id=u.id)=3;

CREATE TABLE chat_group (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '群ID',
  legacy_tid BIGINT UNIQUE COMMENT '一版群号映射，可为空',
  name VARCHAR(80) NOT NULL COMMENT '群名称',
  avatar_key VARCHAR(255) COMMENT '群头像对象键',
  owner_id BIGINT NOT NULL COMMENT '当前群主用户ID',
  join_policy VARCHAR(12) NOT NULL DEFAULT 'APPROVAL' COMMENT '入群策略，开放、审批或仅邀请',
  protect_members TINYINT NOT NULL DEFAULT 1 COMMENT '是否开启群成员保护',
  mute_all TINYINT NOT NULL DEFAULT 0 COMMENT '是否全群禁言',
  helper_enabled TINYINT NOT NULL DEFAULT 0 COMMENT '是否允许群助手',
  show_amount TINYINT NOT NULL DEFAULT 0 COMMENT '是否展示红包金额',
  show_targeted TINYINT NOT NULL DEFAULT 0 COMMENT '是否展示专属红包',
  block_claims TINYINT NOT NULL DEFAULT 0 COMMENT '全群禁抢普通及拼手气红包开关',
  claim_window_minutes TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '抢包统计窗口分钟数，0关闭',
  claim_limit TINYINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '窗口内每人可抢次数，0关闭',
  suspended_until DATETIME(3) COMMENT '群封禁截止时间',
  suspended TINYINT NOT NULL DEFAULT 0 COMMENT '群封禁标志',
  scan_enabled TINYINT NOT NULL DEFAULT 1 COMMENT '扫码入群开关',
  member_limit INT UNSIGNED NOT NULL DEFAULT 200 COMMENT '群人数上限',
  last_join_seq BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '最近分配的成功入群序号',
  version BIGINT NOT NULL DEFAULT 0 COMMENT '群资料并发版本',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '建群时间',
  dissolved_at DATETIME(3) COMMENT '解散时间',
  FOREIGN KEY (owner_id) REFERENCES app_user(id),
  CHECK ((claim_window_minutes=0 AND claim_limit=0) OR
         (claim_window_minutes BETWEEN 1 AND 10 AND claim_limit BETWEEN 1 AND 30)),
  CHECK (suspended IN (0,1) AND scan_enabled IN (0,1) AND member_limit>0),
  CHECK (join_policy IN ('OPEN','APPROVAL','INVITE')),
  CHECK (protect_members IN (0,1) AND mute_all IN (0,1) AND helper_enabled IN (0,1)
    AND show_amount IN (0,1) AND show_targeted IN (0,1) AND block_claims IN (0,1))
) ENGINE=InnoDB COMMENT='群主以 owner_id 为准';

CREATE TABLE group_enrollment (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '本次入群记录ID',
  group_id BIGINT NOT NULL COMMENT '所属群ID',
  user_id BIGINT NOT NULL COMMENT '申请或被邀请用户ID',
  inviter_id BIGINT COMMENT '本次入群邀请人ID，可为空',
  state VARCHAR(12) NOT NULL DEFAULT 'PENDING' COMMENT '入群状态，待处理、在群、已离开、拒绝或取消',
  source VARCHAR(12) NOT NULL COMMENT '入群方式，邀请、申请、扫码、建群或助手' CHECK (source IN ('INVITE','APPLY','SCAN','CREATE','HELPER')),
  invite_confirmed_at DATETIME(3) COMMENT '受邀人确认时间',
  approved_at DATETIME(3) COMMENT '审批通过时间',
  join_seq BIGINT UNSIGNED COMMENT '群内成功加入序号，用于判定最近一次归属',
  exit_reason VARCHAR(12) COMMENT '离开原因，主动退出、被踢或解散',
  active_slot TINYINT GENERATED ALWAYS AS (IF(state IN ('PENDING','JOINED'),1,NULL)) STORED COMMENT '待审或在群时为1，防止重复加入',
  requested_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '申请或邀请时间',
  joined_at DATETIME(3) COMMENT '实际入群时间',
  left_at DATETIME(3) COMMENT '离群时间',
  UNIQUE KEY uk_active (group_id,user_id,active_slot),
  UNIQUE KEY uk_enrollment (group_id,user_id,id),
  UNIQUE KEY uk_join_seq(group_id,join_seq),
  KEY ix_latest(group_id,user_id,join_seq),
  KEY ix_contribution (group_id,inviter_id,joined_at,user_id),
  KEY ix_review (group_id,state,requested_at),
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (user_id) REFERENCES app_user(id),
  FOREIGN KEY (inviter_id) REFERENCES app_user(id),
  CHECK ((joined_at IS NULL)=(join_seq IS NULL) AND (join_seq IS NULL OR join_seq>0)),
  CHECK (source NOT IN ('CREATE','HELPER','APPLY') OR inviter_id IS NULL),
  CHECK (exit_reason IN ('LEFT','KICKED','DISSOLVED')),
  CHECK ((exit_reason IS NOT NULL)=(state='LEFT')),
  CHECK (inviter_id IS NULL OR inviter_id<>user_id),
  CHECK (state IN ('PENDING','JOINED','LEFT','REJECTED','CANCELED')),
  CHECK ((state IN ('JOINED','LEFT')) = (joined_at IS NOT NULL)),
  CHECK ((state='LEFT') = (left_at IS NOT NULL)),
  CHECK (left_at IS NULL OR left_at>=joined_at)
) ENGINE=InnoDB COMMENT='每次申请一行，邀请统计与群贡献的事实记录';

CREATE TABLE group_member (
  group_id BIGINT NOT NULL COMMENT '所属群ID',
  user_id BIGINT NOT NULL COMMENT '当前成员用户ID',
  enrollment_id BIGINT NOT NULL COMMENT '本次成功入群记录ID',
  is_admin TINYINT NOT NULL DEFAULT 0 COMMENT '是否为群管理员',
  group_alias VARCHAR(10) COMMENT '成员在本群的昵称',
  UNIQUE KEY uk_alias(group_id,group_alias),
  muted_until DATETIME(3) COMMENT '个人群禁言截止时间',
  claim_blocked TINYINT NOT NULL DEFAULT 0 COMMENT '个人禁抢普通及拼手气红包开关',
  PRIMARY KEY (group_id,user_id),
  KEY ix_groups (user_id,group_id),
  FOREIGN KEY (group_id,user_id,enrollment_id) REFERENCES group_enrollment(group_id,user_id,id),
  CHECK (is_admin IN (0,1) AND claim_blocked IN (0,1))
) ENGINE=InnoDB COMMENT='仅当前成员，退群时结束 enrollment 并移除此行';

CREATE TABLE group_notice (
  id BIGINT NOT NULL PRIMARY KEY COMMENT '公告ID',
  group_id BIGINT NOT NULL COMMENT '所属群ID',
  author_id BIGINT NOT NULL COMMENT '发布者用户ID',
  content TEXT NOT NULL COMMENT '群公告正文',
  pinned TINYINT NOT NULL DEFAULT 0 COMMENT '是否置顶',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) COMMENT '公告发布时间',
  removed_at DATETIME(3) COMMENT '公告移除时间',
  KEY ix_notices (group_id,pinned,created_at),
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (author_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='群公告';

CREATE TABLE group_helper (
  group_id BIGINT NOT NULL PRIMARY KEY COMMENT '授权群ID',
  actor_id BIGINT NOT NULL COMMENT '助手发送消息使用的用户ID',
  token_hash BINARY(32) NOT NULL UNIQUE COMMENT '助手授权令牌摘要',
  expires_at DATETIME(3) NOT NULL COMMENT '授权过期时间',
  revoked_at DATETIME(3) COMMENT '授权撤销时间',
  FOREIGN KEY (group_id) REFERENCES chat_group(id),
  FOREIGN KEY (actor_id) REFERENCES app_user(id)
) ENGINE=InnoDB COMMENT='仅授权群消息发送，不能动用钱包';

-- 最新一次成功加入决定归属，先取最新行再排除无邀请人，退群保留，复入替换。
CREATE VIEW group_contribution AS
SELECT e.group_id,e.user_id,e.inviter_id,e.state,e.joined_at,e.left_at
FROM group_enrollment e JOIN chat_group g ON g.id=e.group_id
WHERE e.join_seq IS NOT NULL AND e.inviter_id IS NOT NULL AND e.user_id<>g.owner_id
  AND NOT EXISTS (SELECT 1 FROM group_enrollment n WHERE n.group_id=e.group_id
                  AND n.user_id=e.user_id AND n.join_seq>e.join_seq);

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
