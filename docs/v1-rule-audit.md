# Ormosia 一版运营规则与 V2 回归清单

2026-12-17 · 旧仓库只读审阅 · 对照 [开发方案](development-plan.md)、[数据库设计](database.md) 和 [四库 DDL](../sql/ormosia/)。[下载可筛选的回归清单](v1-regression.csv)

## 先处理哪些问题

本次审查记录一版业务规则和二版验收条件。四库建表及数据库级验证已单独落地，不能据此把业务回归场景标为通过。

| 优先处理 | 直接证据和影响 | V2 的处理建议 |
|---|---|---|
| W08 提现拒绝退到不同账户 | U 的 OsUsdtTransferServiceImpl 第 151–206 行扣主账户，OsTronTransferServiceImpl 第 69–78 行拒绝时将金额加手续费写到独立 USDT 账户。I 从独立账户扣并退回同一账户。 | 迁移前按原订单号核对扣款、手续费、审核、退回及外部结果。仅恢复原冻结红豆。不能依据分支名判定线上已发生错账。 |
| R03、R05 普通群包的金额单位 | U 的 OsBeanPacketServiceImpl 第 839–845 行读初始金额，第 889 行改写总额，第 914–921 行仍用先前局部变量校验上限和均值。手续费按改写后金额匹配。 | 普通群包先算本金总额，拼手气按总额。手续费按订单固定收一次，默认 0.05 元，允许设 0。 |
| W18、M04 删除与存档 | U 的 OsBeanBillsServiceImpl 第 72–95 行可清理账单、红包订单、领取表。后台另有删除入口。仓库不能证明生产实际调度。 | 用户和群管不能删除红包。全平台消息默认 90 天到期物理删除。红包业务信息、账单按各自策略物理清理，实施前核验结算和对账。 |
| W19 退款任务 | 只有 im、usdt、xsd 在本地分支头同时启用 Hutool 的启动调用和红包退款条目。存在任务类不能证明会运行。 | 单独验收超时关闭、退款补偿、任务心跳和账务核对。禁止将旧缓存消失当成已退款。 |
| R09、R11、R15、R17 群红包权限 | 专属目标在常规群校验前返回，状态预查也会增加群计数，详情权限与缓存状态相关，日统计出现查询对象与操作者混用。 | 统一鉴权。群成员资格是基础条件，群级例外逐项列明。纯查询不占业务领取次数。 |
| G16、G17 开关联动 | U 与 S 修改入群验证会继续执行专属自动领取分支。I 的群管理旧数字类型 9、10、11 进入同一处理块。 | 更新一个配置只改变一个字段。迁移按来源版本及原始列解释，不复用数字 type 作为跨版本协议。 |
| G15 邀请贡献口径 | 旧贡献查询包含退群分支，但退群关联依赖仍在群的同邀请人记录，结果映射也需核实。复入会清理旧退群记录。 | 按最近一次有效入群归属。退出保留已退群标记，复入成功即切换，历史留作核对。 |
| A03、A04 登录保护 | U 登录异常日志参数包含用户口令，I 有新设备验证分支，U 对应路径没有同样的信任校验。 | 先排查旧日志访问范围。新项目不写敏感日志，保留新设备验证及撤销能力。 |

## 审查范围与证据

基于 D:\code\ormosia 本地 Git 快照。检查 10 个分支头、检索本地可达的 1,276 条提交记录，其中 293 条标题仅为 deBUG。按功能比较关键文件内容，追读 App 入口、业务服务、Mapper SQL、配置、定时任务、部分后台页面和修复差异。清单引用 44 个历史提交。没有逐行审计全部提交或废弃模块，没有拉取远端、连接生产库、执行支付或运行旧系统。旧 App 源码缺失，无法确认客户端附加校验。

**U** 表示 usdt@5a89b191，**I** 表示 im-develop@2b650c5d，**S** 表示 star@46ea17a4。U 便于追查单主余额相关路径，I 用于交叉核对聊天、设备和双账户行为。后期分支加入其他业务，不按提交日期直接覆盖。表末四项依次为红包服务、群服务、用户服务、USDT 提现服务的 Git 文件对象缩写。同值表示文件相同，不代表部署行为相同。

| 分支 | 提交 | 日期 | 退款条目 | 启动调用 | 四个关键文件的 Git 对象 |
|---|---|---|---|---|---|
| `im` | `bc592ad0` | 2024-07-13 | 启用 | 启用 | 26f330b / 5f6202f / 2d52aa7 / 4faca69 |
| `im-develop` | `2b650c5d` | 2024-07-13 | 未启用 | 未启用 | 26f330b / 5f6202f / 2d52aa7 / 4faca69 |
| `star` | `46ea17a4` | 2025-12-23 | 未启用 | 未启用 | 73c92fd / ff4219f / ed2651e / 932b110 |
| `star-develop` | `2a27fd55` | 2025-12-23 | 未启用 | 未启用 | 73c92fd / ff4219f / ed2651e / 932b110 |
| `usdt` | `5a89b191` | 2024-07-16 | 启用 | 启用 | fff5a53 / 74c35b6 / 3aa22bd / 932b110 |
| `usdt-agent` | `04be4505` | 2024-07-16 | 未启用 | 未启用 | fff5a53 / 74c35b6 / b343f91 / 932b110 |
| `usdt-develop` | `0622192c` | 2025-03-28 | 未启用 | 未启用 | 1678b73 / 989c2f4 / f731456 / 932b110 |
| `usdt-develop-agent` | `bc172b92` | 2024-07-16 | 未启用 | 未启用 | fff5a53 / 74c35b6 / b343f91 / 932b110 |
| `xsd` | `187d9f66` | 2024-04-25 | 启用 | 启用 | 26f330b / 3dc6f12 / 3042f9a / 4faca69 |
| `xsd-develop` | `4cc9eb45` | 2024-07-13 | 未启用 | 未启用 | 26f330b / bd0329d / 6c6af9b / 4faca69 |

检查点为 `ormosia-modules/ormosia-pay/src/main/resources/config/cron.setting` 和同模块 `src/main/java/com/ormosia/pay/OrmosiaPayApplication.java`。U 中退款每 10 分钟扫描，日对账条目为 04:01，需核对部署时区与启用开关。另查 Quartz、独立调度器、运行镜像和任务日志，避免漏调或重调。

## 对 V2 现有结构的影响

下表列出当前空库结构及仍需业务服务实现的行为。原始脚本已留档，现有库需要单独的增量方案。

| 领域 | 已有基础 | 优先补齐 |
|---|---|---|
| [社交](../sql/ormosia/01_social.sql) | app_user、user_device、contact、contact_request | 账号封禁与全局禁言分离，记录时效、原因、操作人。自设账号和密码，新设备额外验证任选一种，手机号入口后台可控，暂不接短信，不启用平台实名。按策略表及验证挑战实现登录、限频和找回。 |
| 群权限 | chat_group、group_member、group_enrollment、group_contribution | 按群控制窗口与次数，按最近成功入群归属邀请。服务检查角色与有效成员版本，入群前消息不可见。 |
| [自研 IM](../sql/ormosia/02_im.sql) | message、packet_id、target_id、clear_seq、user_feed、device_cursor | 核对会话期限、通知分类、结清时间投影、分批清理索引、单方隐藏和双删事件。手动清空保留红包及领取提示。卡片到达会话期限且已结清才提前清理。平台上限约束全部消息。 |
| [红包钱包](../sql/ormosia/03_wallet.sql) | wallet、wallet_flow、packet_quote、red_packet、packet_claim、cash_order | 单笔只写一条资金流水，确认报价、变更余额、更新订单和投递事件须同事务。充提和红包手续费独立。联调时核对并发领取、退款、提现互斥及结转。 |
| [支付](../sql/ormosia/04_payment.sql) | payment_channel、payment_binding、payment_order、payment_receipt、reconcile_issue | 保留渠道独立开关、回调查单统一幂等、失败补偿。按地址归属期和扫描进度核对链上成功及实际入账。银行卡和支付宝仅预留，真实渠道仍关闭。 |
| 运营与调度 | 各库 outbox/inbox、若依后台 | 群管理与资金审核分权，补配置版本、操作审计、失败重试和积压报警。先沿用数据库事务事件，无需为此强制部署 RocketMQ。 |

### 红包卡片的可见规则

先判定会话访问权、成员可见起点、指定收件人范围，再检查平台与会话期限。手动清空不得隐藏红包卡片和领取提示，不可对所有类型直接应用 `seq > clear_seq`。红包卡片仅当会话期限已到且领完或退款成功才参与提前销毁。平台最长保留期默认 90 天，覆盖所有类型，与资金清理分开。

例如甲、乙单聊中，会话销毁关闭，序号 10 为文本、11 为红包、12 为图片。清空操作以当时的序号 12 为边界。随后 13 到达并收到 11 的退款更新。在平台保留期内，双方在线、重装恢复和旧设备补拉后均应看到 11 和 13。退款改变卡片状态，不产生第二张卡。群聊隐藏专属红包时，无关成员始终不可见。领取提示不可手动清理，默认次日零点到期。支付助手退款通知仅发包人可见，可在当前设备清理。

## 选择接续旧数据时才需取得的只读证据

新开服可以只沿用规则，不导入旧数据。以下迁移检查仅针对选择接续的数据，空库上线仍要做适用的回归测试。

1. **版本与配置**。用实际部署包的提交号、启用的服务及任务记录确定来源。只导出相关开关、数值和版本，排除证书、密钥、验证码和用户隐私。核实支付配置缓存与持久配置。U 的 PayConfig 第 50–60 行从缓存和数据库取值，缺值抛错，枚举中的值不能视为线上默认。
2. **资金链**。按原用户、订单号、币种和动作对齐主钱包及独立 USDT 流水、冻结与待审、拒绝与费用退回、链上实际结果。单列旧交易中心锁定、已停渠道在途、延迟发放等存量，不新增对应业务。不得把双余额直接相加。遇差异保留原证据、人工复核，禁止自动补账。
3. **红包**。逐单复算已领、未领、退回和手续费。核对领完或退完仍未关闭、重复领取、过期未退、订单缺失、卡片缺失。先确认现表、归档、备份和云信导出时间窗，不能从缺失记录推断零余额或伪造卡片。
4. **群与账号**。以旧用户内部编号、红豆号、搜索编号和群 tid 建立稳定映射。抽查已注销复注册、同人多群、全员离群、不同邀请人复入、群助手加入等样本。比对运营历史报表与新统计口径，未知邀请人保留为空。
5. **回归门槛**。先跑下列 P0 的适用场景，录入实际结果、脱敏证据和版本。财务差异逐项处理，留存与权限问题关闭后再灰度。此处未执行任何迁移或测试。

### 已确认的例外与后续事项

- R09 专属红包豁免个人禁抢、全群禁抢和群频控，仍须在群并通过全局校验。R19 专属红包自动领取默认开启，收件人可关闭。G15 以最近一次有效入群为准，不跨邀请人累计。
- M03 采用后台可配置关键词，旧词默认关闭。M07、M08、M10 区分手动删除、按会话销毁、领取提示清理和平台上限。剩余实施选择见[开发方案末尾](development-plan.md#后续需要确认的事项)。
- 已确定保留超过 10 分钟的一键领取和注册邀请码自动加好友。手机号入口可开关，首期不接短信。排除平台实名、延迟入账和概率干预。按[当前开发方案](development-plan.md)逐模块先查规则再写测试。
- 延续既定范围。排除音视频通话、自动发包、交易中心、内部兑换、独立可用 USDT 余额、K 豆钱包、四方支付、代理支付宝。旧玩法、机器人、收费业务、代理分成、相亲和群押金不因本次查到而恢复。历史未结事项仍需核实。

## 逐项回归清单

共 87 项（原 77 项，新增 10 项），包含旧版行为、本轮确认的 V2 规则和安全建议。34 项保留、22 项修正、6 项排除、24 项已定、1 项建议。P0 表示相关功能交付或迁移前要验证的关键条件，P1 表示后续场景。优先级和修正建议由本次审查提出，不代表已批准上线。位置以固定提交的文件及行号为准，提交号用于回溯当时意图。完整路径见末尾索引。

### 红包发领退

| 编号 | 处理 | 旧版证据或已定要求 | V2 建议及预期结果 | 定位 |
|---|---|---|---|---|
| R01 | P0 保留 | 发包总开关、私聊、群聊、拼手气分开控制。 | 分别关闭单个开关，其余类型仍能正常发。关新单不阻断领、退和对账。 | `U OsBeanPacketServiceImpl.java:820-885`<br>`U PayConfigEnum.java:15-25` |
| R02 | P0 保留 | 私聊只给好友、指定一人一份、排除自己，类型由服务端归一。 | 非好友、发给自己、份数非一均拒绝。支付前被拉黑时重新校验，客服免好友聊天不等于免好友发包。 | `U OsBeanPacketServiceImpl.java:835-879`<br>`提交 5c4f1c05` |
| R03 | P0 修正 | 普通群包输入按单份乘份数。旧最小值、总额、均值判断引用乘前的局部金额，拼手气按总额。 | 单份 2 发 3 份应预览和托管 6，拼手气总额 2 发 3 份仍为 2。按最终总额、每份下限、均值上限精确校验并测试临界值。 | `U OsBeanPacketServiceImpl.java:838-846`<br>`U OsBeanPacketServiceImpl.java:886-922`<br>`提交 0ada2629` |
| R04 | P0 保留 | 旧输入向下至两位小数，份数至少 1，备注最多 32，单聊、专属、普通群总额、均值分别限额。 | 测零、负数、超精度、超大份数、32/33 字和各限额两侧。建议超精度明确报错，统一预览和扣款精度，补份数上限。 | `U CreateBeanPacketRequest.java:17-41`<br>`U OsBeanPacketServiceImpl.java:838-921` |
| R05 | P0 已定 | 旧版本金与手续费合计扣款，发包账单一条，领取和退款不分摊手续费。 | 1 元对应 1 红豆。每单固定默认 0.05 元，可设 0，拒绝负数。发 100 一次扣 100.05，账单一条、详情分列，红包本金 100，手续费 0.05，退款另记。配置变更和重试不改变已确认订单。 | `U PayConfig.java:39-47`<br>`U OsBeanPacketServiceImpl.java:775-810`<br>`U OsBeanPacketServiceImpl.java:649-687`<br>`U OsBeanPacketServiceImpl.java:206-242`<br>`提交 dc335efe` |
| R06 | P0 修正 | 发包先预下单，5 分钟有效，确认校验归属、支付密码和余额。读取预单在账户锁之前，扣款时删除缓存。 | 同一预单并发两次、断线重付、他人确认、过期、锁后余额变化均测试。持久幂等键保证一单一扣一卡，失败无半笔。 | `U OsBeanPacketServiceImpl.java:631-695`<br>`U OsBeanPacketServiceImpl.java:802-810`<br>`U AppBeanPacketController.java:162-169` |
| R07 | P0 保留 | 全局禁言限制发包和抢包。群内发包还查成员和个人禁言。禁言、禁抢、资金锁是不同状态。 | 分别切换各状态。预单后退群、禁言、封群或资金锁定都不能继续扣款。全员禁言按角色走群发言权限。 | `U OsBeanPacketServiceImpl.java:467-505`<br>`U OsBeanPacketServiceImpl.java:821-824`<br>`U OsBeanPacketServiceImpl.java:891-895`<br>`U OsTeamController.java:198-206`<br>`提交 cab0f62e` |
| R08 | P0 保留 | 私聊和群专属仅目标可领。群专属限定一份，可在群内展示或仅通知双方。 | 隐藏模式只有发件人和收件人可见，其他成员的搜索、摘要、推送、未读和详情均不泄露。公开展示也不放开领取权。 | `U OsBeanPacketServiceImpl.java:428-441`<br>`U OsBeanPacketServiceImpl.java:716-735`<br>`U OsBeanPacketServiceImpl.java:900-911`<br>`提交 8b1a33b9` |
| R09 | P0 已定 | 群专属命中目标直接返回，先于群成员、个人禁抢、全员禁抢和群频控。历史明确允许专属不受全员禁抢。 | 仅指定收件人可手领或自动领。个人禁抢、全群禁抢、群领取次数耗尽时专属可领且不计次，普通与拼手气按原规则。退群、被踢、非目标、群封禁、全局禁言、账号或资金冻结、过期、已领均拒绝。 | `U OsBeanPacketServiceImpl.java:416-462`<br>`U OsTeamServiceImpl.java:489-502`<br>`提交 782d6259` |
| R10 | P0 保留 | 普通群红包先查个人禁抢，再查群成员。群禁抢仅作用于普通成员，群主和管理员免群级禁抢及频控。 | 普通、管理员、群主各跑一次群禁抢与个人禁抢，角色降级立即生效。免群级限制不能免钱包锁。 | `U OsTeamServiceImpl.java:489-502`<br>`U OsTeamMapper.xml:398-420`<br>`U OsBeanPacketServiceImpl.java:443-461`<br>`提交 bfc9e020` |
| R11 | P0 修正 | 用户级发抢窗口以秒计。预下单类型 3 豁免发包限流。群内为每群每人 1–10 分钟内 1–30 次，检查和领取都调用带递增的权限判断。 | 配置 2 分钟 3 次，普通群成员查状态和专属领取不耗群额度，同请求重试不重复计，三次普通或拼手气有效领取后第四次受限，窗口过后恢复。独立保留防刷限流。 | `U AppBeanPacketController.java:138-159`<br>`U AppBeanPacketController.java:175-202`<br>`U OsTeamServiceImpl.java:190-207`<br>`U OsBeanPacketServiceImpl.java:402-458`<br>`U OsBeanPacketServiceImpl.java:495-499`<br>`提交 23275c83` |
| R12 | P0 排除 | 实名领取开关同时出现在预检和实领，旧值 0 且钱包标识为空会拒绝。 | 不设实名开关。未填手机号、未提交证件也能预检和实领。仍校验全局禁言、群权限、资金锁，按 R09、R10 区分禁抢与频控。 | `U PayConfigEnum.java:24`<br>`U OsBeanPacketServiceImpl.java:378-382`<br>`U OsBeanPacketServiceImpl.java:467-471`<br>`提交 cccdc77f` |
| R13 | P0 修正 | 按订单和领取人查重，旧领取在账户锁下取缓存份额，入账与最终领完状态分步处理。 | 同人多设备、多人抢最后一份、退款竞态和回滚重试均不得多领或少记。锁定红包，领取事实、余额变动和对应资金流水原子提交。 | `U OsBeanPacketServiceImpl.java:482-568`<br>`U OsGrabOddsServiceImpl.java:45-59` |
| R14 | P0 保留 | 红包可领缓存 24 小时，退款查询选择未完且满 24 小时的订单。退款本金等于原金额减已领之和。 | 到期与最后一份并发只能结算一次。任务重跑与服务重启均可追账。到达领取期限不等于退款成功。卡片按 M07、M10 独立处理。 | `U OsBeanPacketServiceImpl.java:688-695`<br>`U OsBeanPacketMapper.xml:72-77`<br>`U OsBeanPacketServiceImpl.java:192-257`<br>`U BeanPacketTask.java:60-89` |
| R15 | P0 修正 | 详情有发件人、已领者和管理员检查，但依赖红包状态、缓存存在及缓存是否完整。 | 相同用户分别走冷缓存、热缓存、领完、已退款四个入口，可见范围一致。我的领取金额按人计算，详情按权限脱敏。 | `U OsBeanPacketServiceImpl.java:264-359` |
| R16 | P1 保留 | 领取通知开关、个人已领、领取合计、领取人数、最大领取者标记、默认祝福语分开处理。 | 关闭通知仍然记账和更新卡片。检查最后一份、退款、最大值并列及零领取时详情。 | `U OsBeanPacketServiceImpl.java:280-281`<br>`U OsBeanPacketServiceImpl.java:335-357`<br>`U OsBeanPacketServiceImpl.java:589-606`<br>`提交 371d0857` |
| R17 | P0 修正 | 日发包统计按群、发件人和日期汇总本金与手续费。查询他人统计时权限调用传了被查人的编号。 | 以当前操作者鉴权。普通成员可查自己，群管可查同群成员，不能跨群。按业务日测午夜与退款，发包原额和退款分列。 | `U AppBeanPacketController.java:85-101`<br>`U OsBeanPacketMapper.xml:150-161`<br>`U OsTeamServiceImpl.java:1186-1200` |
| R18 | P0 已定 | 旧版提供超过 10 分钟未领完的非专属群红包列表和一键领取，权限参数 1 含管理员，提示文案只写群主。 | 按旧权限保留群主及管理员入口。严格超过 10 分钟、未过期、未领完、非专属、本人未领才展示。批量仅本人领，逐包复验，展示每笔结果。 | `U AppBeanPacketController.java:104-134`<br>`U OsBeanPacketServiceImpl.java:143-173`<br>`U OsBeanPacketMapper.xml:110-132`<br>`U TeamEnum.java:22-24` |
| R19 | P0 已定 | 专属红包有收件人自动领取偏好，付款后调用领取服务。这与自动发红包是两个功能。 | 专属红包自动领取默认开启，收件人可关闭，跨端一致。验证离线、新包、关后手领、重开不补旧包、退群及超时。与手领并发、重复投递只到账一次，失败仍可按资格手领。 | `U OsBeanPacketServiceImpl.java:750-758`<br>`U OsBeanPacketServiceImpl.java:782-799`<br>`U OsUserController.java:130-141`<br>`提交 61c45d50` |
| R20 | P0 排除 | 旧拼手气算法存在按备注、账号、群和配置影响分配的分支，另有首份放大和机器人处理。 | 删除按用户、备注、群和首份偏置影响结果的配置、代码及机器人入口。随机分配检查总额、份数和单份下限。保留的群助手无资金权限。 | `U PacketAlgorithmUtil.java:44-86`<br>`U PacketAlgorithmUtil.java:135-191`<br>`U OsGrabOddsServiceImpl.java:45-101`<br>`U OsBeanPacketServiceImpl.java:609-618` |
| R21 | P1 排除 | 有历史延迟入账处理及防重修复，所查 usdt 手动领包路径直接入主余额。 | 正常领取成功同一事务记账并立即到账，不建延迟配置、定时放款或人工放款。若迁移有旧未结记录，隔离核账，勿重付。 | `U OsDelayGrantServiceImpl.java:75-100`<br>`U OsBeanPacketServiceImpl.java:518-542`<br>`提交 e97433e3` |
| R22 | P0 已定 | 批量领取与手领、退款并发。 | 分别覆盖 9分59秒、恰好10分钟、超过10分钟、业务过期及部分已领。列表之后被撤管或退群应拒绝。最后一份只记一次，失败项不阻断其余合规项。 | V2 开发方案及数据库设计 |

### 消息与留存

| 编号 | 处理 | 旧版证据或已定要求 | V2 建议及预期结果 | 定位 |
|---|---|---|---|---|
| M01 | P0 保留 | 网易消息回调拦截空自定义载荷、缺类型和红包类型。后续分支还多拦了类型 7。 | 自研 IM 在落库前做普通类型白名单，转发不得生成有效红包。只接受可信钱包事件并按 packet_id 唯一投递。 | `U AppController.java:98-107`<br>`S AppController.java:100-109`<br>`提交 5ea85362` |
| M02 | P0 保留 | 旧单聊回调查好友，客服名单一方匹配时特许。群聊回调查发件人是否在群。 | 好友解除、拉黑、退群、封群、禁言后长连接也要立即失权。客服例外限定客服会话，不扩展到资金或群。 | `U AppController.java:108-142`<br>`提交 53f51361`<br>`提交 5f2ab817` |
| M03 | P1 已定 | 旧版私聊拦截“恭喜你发现了一个彩蛋”，好友申请含“爆粉”时不发送申请。 | 后台可增删改、启停，按私聊、群聊和好友申请限定范围，旧词默认关闭。测试明确拒绝、静默拦截、相似正常文本、停用及重试。命中统计不重复，拦截不产生消息、申请或未读。 | `U AppController.java:110-115`<br>`U OsFriendApplyServiceImpl.java:103-109`<br>`提交 929d4abb` |
| M04 | P0 已定 | 红包对用户不可删除。旧群管理有通用撤回入口，支付后台另有订单、领取和账单删除入口。 | 本人、对方、群主、群管单删、双删、撤回、清空均跳过红包卡片及领取提示。混合批量返回跳过数量。会话、通知与平台到期按 M07、M08、M10 独立判定。 | `U OsTeamServiceImpl.java:2002-2005`<br>`U OsBeanPacketController.java:94-98`<br>`U OsBeanReceiveController.java:83-87`<br>`U OsBeanBillsController.java:160-164` |
| M05 | P0 已定 | V2 的 member_message 按入群起点与清空位置区分普通消息和受保护卡片。 | 序号 10 普通、11 红包、12 普通，清至 12 后只剩 11，13 新消息照常。分页、搜索、收藏、未读与快照同步同口径。退群和目标可见限制始终优先。 | `V2 02_im.sql + 会话约定` |
| M06 | P0 已定 | V2 需要普通私聊支持双方删除已发送或已接收的消息，单方删除仅作用于本人全部设备。 | 测试单删、双删、历史批量、按已见序号清空、并发新消息和离线设备。新事件去重，旧快照不能复活已删消息，不留撤回提示。 | `V2 02_im.sql + 会话约定` |
| M07 | P0 已定 | 会话销毁默认关闭，可选 24 小时、3 天、7 天、30 天。私聊任一方可改，群聊仅群主。支付助手不可改。 | 修改产生系统提示。首次发送计时，未读也到期。开启不补算历史，改期和关闭不改变已发期限，重试不续期。对所有参与者生效。卡片提前领完仍等期限，期限已到退款延迟则等结清，平台上限优先。 | `V2 02_im.sql + 会话约定`<br>`V2 03_wallet.sql + 红包约定` |
| M08 | P1 已定 | 旧版领取推送与发给发包人的退款助手通知分离。 | 普通系统通知可单删、不可双删，跟随会话销毁。领取提示不可手删，默认次日零点清理、后台可调，取会话与提示较早期限。退款通知仅发包人可见，只能清理本机，不跟随会话。两类提醒都受平台上限约束，清理后账单仍能查保留期内的领取记录。 | `U OsBeanPacketServiceImpl.java:244-255`<br>`U OsBeanPacketServiceImpl.java:589-606`<br>`V2 02_im.sql + 会话约定` |
| M09 | P0 已定 | 私聊群聊用加密传输，正文按明文存储，不做端到端加密、截录屏或水印。 | APP 与网页走 HTTPS/WSS，按权限读取，排查日志和通知不得直接输出正文、凭据。保护规则也覆盖补拉和推送。 | `V2 02_im.sql + 会话约定` |
| M10 | P0 已定 | 全平台最大保留期限默认 90 天，后台可调，覆盖所有 IM 类型。 | 按首次发送时间覆盖新旧消息。90 天缩至 30 天时满 30 天的消息立即过期，含未结红包卡片，退款继续。调长不能复活。置顶、收藏、撤回占位、卡片更新、补发与迁入不得续期。 | V2 开发方案及数据库设计 |
| M11 | P0 已定 | 过期消息须物理删除。 | 过期即时过滤，再验证主表行、收藏引用、搜索索引、缓存、预览、独占媒体和派生副本清除。中断重跑不删有效共享附件，不破坏同步游标。 | V2 开发方案及数据库设计 |
| M12 | P0 建议 | 历史恢复和迟到事件不得复活数据。 | 过期期间离线的设备重新连接先清理后展示。重放历史钱包事件、旧发件请求、备份恢复均不重建已清卡片。不得靠已删行的唯一约束防重。 | V2 开发方案及数据库设计 |

### 群与邀请

| 编号 | 处理 | 旧版证据或已定要求 | V2 建议及预期结果 | 定位 |
|---|---|---|---|---|
| G01 | P0 保留 | 普通建群、批量邀请校验好友，单批 1–200 人。邀请时检查重复、邀请人资格和群状态。 | 建群、拉人、扫码、审批与并发入群最终写入均查实际容量。重复成员及非好友按规则返回，群人数上限与单批上限分开。 | `U OsTeamServiceImpl.java:1252-1281`<br>`U OsTeamServiceImpl.java:1570-1591`<br>`提交 e342f0c5` |
| G02 | P0 修正 | 旧入群数只统计正常群的普通成员身份，超限用户从批次剔除并通知。旧比较使用大于。 | 按原身份口径，N−1、N、N+1 和批次部分超额分别测试，已达 N 拒绝下一群。角色变更后重算。 | `U OsTeamServiceImpl.java:452-456`<br>`U OsTeamServiceImpl.java:1544-1549`<br>`U OsTeamServiceImpl.java:1654-1666`<br>`U OsTeamMemberMapper.xml:316-323`<br>`提交 2f456858` |
| G03 | P0 保留 | 入群有主动申请、邀请、扫码三种来源。扫码开关独立，主动申请不计邀请人。 | 禁扫码仍可走合法申请。拒绝将自报邀请人当有效邀请。扫码有无邀请证据与主动申请分开计。 | `U TeamEnum.java:31-33`<br>`U OsTeamServiceImpl.java:436-484`<br>`U OsTeamServiceImpl.java:654-674`<br>`提交 3f06ac18` |
| G04 | P0 保留 | 个人同意被邀请和群管理审批是两道验证。普通成员邀请受群审核，群主或管理员邀请走不同分支。 | 个人确认开关 × 群审核开关 × 邀请人角色逐项测。先本人确认再决定是否送群审，管理员直邀也尊重本人确认。 | `U OsTeamServiceImpl.java:1282-1362`<br>`U OsTeamServiceImpl.java:2050-2097`<br>`提交 4c58f390` |
| G05 | P0 修正 | 群审批由管理者执行。本人确认邀请时检查记录归属和邀请人资格，已在群会提前结束。 | 确认前邀请人退群、申请撤销、群满、重复同意、同意与拒绝竞态，最终至多一份有效成员和一份贡献。 | `U OsTeamApplyServiceImpl.java:61-95`<br>`U OsTeamServiceImpl.java:2050-2097` |
| G06 | P0 保留 | 普通成员互加开关与管理员例外并存。群详情和个人资料会按角色决定能否发起好友申请。 | 禁成员互加时普通成员间受限，联系群主或管理员保留。群列表、成员详情、名片、搜索来源不能借用过期授权。 | `U OsTeamServiceImpl.java:694-710`<br>`U OsUserServiceImpl.java:220-252`<br>`U OsFriendApplyServiceImpl.java:86-96` |
| G07 | P0 保留 | 群主转让有全局开关，原群主降为普通成员。群主不可直接退群。任免管理员仅群主，一批最多 10。 | 转让与退群并发只剩一名有效群主。非成员不得接任，角色即时刷新，任免测 10 与 11。 | `U AppTeamController.java:302-314`<br>`U OsTeamServiceImpl.java:611-617`<br>`U OsTeamServiceImpl.java:955-1012`<br>`提交 b169d552` |
| G08 | P0 修正 | 退群或被移除会保存邀请人、入群来源。App 踢人检查调用人身份和不可移除自己，后台另有群主保护。 | 统一管理层级，禁止管理员移除群主或越级操作。移除后撤销发言、助手、领取和新增历史访问，不删原资金记录。 | `U OsTeamServiceImpl.java:622-633`<br>`U OsTeamServiceImpl.java:1018-1048`<br>`U OsTeamMemberServiceImpl.java:187-201` |
| G09 | P0 保留 | 群全员禁言、单人禁言和禁抢分离。个人禁言有 10 分、30 分、1 小时、1/5/7/15 天。 | 提前解禁、到期、延期与旧任务重跑均测试。单人解禁不能解除全员禁言，也不能取消禁抢。 | `U OsTeamServiceImpl.java:529-595`<br>`U OsTeamServiceImpl.java:854-864`<br>`U OsTeamServiceImpl.java:1899-1946`<br>`U CheckGroupTask.java:30-36` |
| G10 | P0 保留 | 群正常、封禁、解散分开处理，另有定时解除封禁的旧任务。 | 临时封禁、永久封禁和解散分开，过期任务不能复活已解散群或覆盖新处罚。 | `U OsTeamServiceImpl.java:1757-1768`<br>`U OsTeamServiceImpl.java:1806-1832`<br>`U OsBanRecordServiceImpl.java:155-189`<br>`U CheckUserTask.java:46-52` |
| G11 | P1 保留 | 群公告成员可读，发布、编辑、置顶、删除需要管理权限。群消息提醒及是否显示成员昵称是个人设置。 | 非成员不可读，管理者不能跨群改公告。删置顶后同步摘要，个人免打扰不影响其他人。 | `U OsTeamNoticeServiceImpl.java:47-111`<br>`U OsTeamNoticeServiceImpl.java:203-213`<br>`U OsTeamServiceImpl.java:871-889` |
| G12 | P1 修正 | 群昵称可清空，限制 10 字、字符集、与已有账号昵称及同群别名冲突。自改按日期和账号计数，缓存仅 10 小时。 | 后台默认同账号跨群每天自改 1 次，成功改为非空才计次。测试跨群同人、重名、清空、管理员代改、并发和次日重置，10 小时后仍在同一业务日不能再次自改。 | `U OsTeamServiceImpl.java:894-935`<br>`提交 baebf45e`<br>`提交 0ca83e19` |
| G13 | P0 保留 | 群管可启停助手、查看和轮换令牌，启用时补助手成员，停用删授权，发送校验群、令牌和成员。 | 轮换、关闭、跨群、过期、助手被移除立即失效。只授权本群文字和合规图片，禁止以助手身份发红包、领红包、审批和管理成员。 | `U OsTeamServiceImpl.java:211-237`<br>`U OsTeamServiceImpl.java:241-258`<br>`U OsTeamServiceImpl.java:276-291`<br>`U OsTeamServiceImpl.java:756-777`<br>`提交 be09aaab` |
| G14 | P1 保留 | 群贡献由群主或管理员查看，合并在群和离群结果，按邀请人数排序。直属邀请列表只查当前群成员。 | 同群 A 邀 B、C，B 退出。分别核对在群、离群明细、直属当前人数及权限。发红包金额统计独立展示。 | `U OsTeamServiceImpl.java:2021-2045`<br>`U OsTeamServiceImpl.java:2112-2121`<br>`U OsTeamMapper.xml:497-506`<br>`提交 95e4772b` |
| G15 | P0 已定 | 旧退群统计依赖同邀请人仍有在群记录，退群查询列别名与结果映射不同。复入会删除旧退群列表记录，建群初始成员未显式设置邀请人。 | 每群每人仅归属最近一次有效入群。A 邀 B，B 退出后显示已退群，A 名下无人留群也可见。C 再邀待审不变，成功后立即从 A 移到 C。反复进退、跨日和重复审批不累计。无邀请人复入不沿用旧归属，初始群主及助手不计贡献，历史可查。 | `U OsTeamMemberMapper.xml:40-52`<br>`U OsTeamMemberMapper.xml:228-253`<br>`U OsTeamMemberMapper.xml:277-302`<br>`U OsTeamServiceImpl.java:669-674`<br>`U OsTeamServiceImpl.java:1640-1648` |
| G16 | P0 修正 | 不同分支群设置的数字类型不同。im-develop 的 9、10、11 落到同一专属显示逻辑，usdt 以 7 控制专属显示，10 控制限流。 | 使用具名配置与显式目标值。迁移按来源版本和存储列映射，重试不能反向切换，逐字段测试互不改变。 | `I OsTeamServiceImpl.java:640-646`<br>`U OsTeamServiceImpl.java:779-792` |
| G17 | P0 修正 | usdt 修改入群确认的 case 5 缺少 break，继续修改自动领取。star 也有该结构，im-develop 把两项分开。 | 入群确认与自动领取分别开关，重复请求不能反转设置。未配置默认开启，保留用户明确关闭的偏好，疑似旧开关联动值单独复核。 | `U OsUserConfigServiceImpl.java:151-157`<br>`S OsUserConfigServiceImpl.java:158-164`<br>`I OsUserConfigServiceImpl.java:156-162` |
| G18 | P0 已定 | 入群前历史固定不可见，无群主、管理员、用户或后台开关。重入按本次生效序号判断。 | 首次入群、重入、升管理员、分页、引用、搜索、媒体及迟到事件不泄露此前内容。入群前红包不可见不可领。IM 混合模式下，500 人群一条普通消息只写一份，不逐人写同步事件。私聊和个人通知按用户同步。 | V2 开发方案及数据库设计 |

### 账户与好友

| 编号 | 处理 | 旧版证据或已定要求 | V2 建议及预期结果 | 定位 |
|---|---|---|---|---|
| A01 | P0 保留 | 注册和登录有独立控制开关、IP 限频、图形码及短信验证，手机号与 IP 封禁分别校验。 | 关闭注册不影响允许登录的老户。账号、IP、设备分层限流，异常触发图形验证。注册登录不依赖手机号或证件，风控操作可审计。 | `U AppLoginController.java:46-79`<br>`U AliYunController.java:47-78`<br>`U OsUserServiceImpl.java:458-467`<br>`U OsUserServiceImpl.java:958-970`<br>`U ShortMessageServiceImpl.java:106-122` |
| A02 | P0 排除 | 短信校验实际在 5 分钟内累计 3 次错误使该码失效，另计 2 小时内失效轮次，3 轮后限制发码。注释写 5 次、1 小时。 | 手机号入口后台开关独立于短信能力。开关两态均可无手机号注册登录。暂不发短信，禁止未验证号码占用唯一身份、登录、找回或解支付锁。 | `U ShortMessageServiceImpl.java:106-122`<br>`U ShortMessageServiceImpl.java:259-286`<br>`提交 143f47ae` |
| A03 | P0 修正 | 密码登录失败次数可配，usdt 计数窗口 3 小时，配置说明称每日。原错误分支把密码写入日志。 | 统一登录账号与计数键，测试跨端失败、正确登录重置、到期。日志验收不含密码、短信码、支付口令及令牌，旧日志单独排查。 | `U OsUserServiceImpl.java:713-758`<br>`U OsUserServiceImpl.java:958-969`<br>`U ImConfigEnum.java:42` |
| A04 | P0 已定 | im-develop 新设备登录会查询信任列表并按开关要求手机验证，usdt 同名登录路径主要校验唯一标识存在。 | 用户可开启每次登录额外验证。按此前规则新设备在当前端任选一种，两条件同时命中也只验证一次。断开所有原设备后仍可操作，无原设备授权或可信设备白名单。测试过期、重复提交、撤销旧会话和注销推送。 | `I OsUserServiceImpl.java:785-823`<br>`U OsUserServiceImpl.java:737-758` |
| A05 | P1 保留 | 昵称修改限制中文、英文、数字和 10 字长度，重名拒绝，相同昵称直接结束，修改间隔可配。 | 个人昵称默认间隔 168 小时，后台可调。空白、重复、并发改名、冷却临界时刻及原昵称重试。保留改名时间，独立于群昵称次数。 | `U OsUserServiceImpl.java:369-398`<br>`U ImConfigEnum.java:43`<br>`提交 b09042ef` |
| A06 | P0 修正 | 旧注销先查主账户余额，非零拒绝。注销写标志和时间并清令牌。重注册短信分支在间隔大于等于配置值时拒绝，方向存疑。 | 本版不以手机号计算冷却。注销检查余额、冻结、未退红包、未结充提和群主职责，吊销全部会话。建议原登录名不回收，旧账留原身份。 | `U OsUserServiceImpl.java:1073-1094`<br>`U OsAccountController.java:226-230`<br>`U OsAccountMapper.xml:70-74`<br>`U AliYunController.java:59-76` |
| A07 | P1 保留 | 搜索按 IP 和用户日计数，好友申请按用户短窗与日计数。两个日计数比较都用大于。 | 参考初值可调。搜索按 IP 每 30 秒 5 次、账号每日 100 次，含空结果。好友申请按令牌每 6 秒 1 次、账号每日 30 次，来源校验通过后计尝试。测第 N 次及拒绝第 N+1 次、并发、跨端、重试去重、跨零点。 | `U ApiUserController.java:155-166`<br>`U ApiUserController.java:202-221`<br>`U OsFriendApplyServiceImpl.java:97-105`<br>`U OsUserServiceImpl.java:274-294`<br>`U ImConfigEnum.java:28-36`<br>`提交 d03f6e3b` |
| A08 | P0 保留 | 好友申请区分来源与申请者，申请语和备注限长，拒绝自己、已存在关系、对方黑名单、无效账号和重复待审。 | 记录名片、搜索、群成员等来源。重放别人的来源凭证或群权限失效时拒绝。32/33 字、拉黑前后与重复申请分别验收。 | `U OsFriendApplyServiceImpl.java:86-144`<br>`U OsFriendApplyServiceImpl.java:262-273`<br>`U ApiUserController.java:126-134`<br>`提交 e104557a` |
| A09 | P0 保留 | 好友验证关闭可直接添加，开启需被申请者处理。处理要求申请存在、待审且归本人。 | 双方同时申请、重复通过、通过时刚拉黑、非本人代批，关系双向一致且只有一份。好友申请与群邀请不能串用。 | `U OsFriendApplyServiceImpl.java:135-176`<br>`U OsFriendApplyServiceImpl.java:187-231`<br>`提交 23915e14` |
| A10 | P1 保留 | 删除好友会清理申请和好友关联。黑名单和静音是独立关系，非好友也可拉黑。 | 解除好友后双方停发，原红包和账本仍在。解除静音不解除黑名单，解除拉黑不自动恢复好友。 | `U OsFriendServiceImpl.java:56-65`<br>`U OsFriendServiceImpl.java:82-132`<br>`提交 8aca4ece` |
| A11 | P0 已定 | 注册邀请码绑定成功后自动加好友及通知属于用户推广关系，群内 inviter 属于群关系。 | 有效注册邀请码绑定成功即双向加好友并通知。注册重试不重复加、通知或覆盖后续拉黑。注册邀请人 A 与群邀请人 B 分开统计，无代理分成。 | `U OsUserServiceImpl.java:498-521`<br>`U OsTeamServiceImpl.java:1398-1401`<br>`提交 df7e9a2d` |
| A12 | P0 已定 | 自设账号和密码，手机号入口由后台开关控制，账号密码主流程不依赖手机号。 | 规范化后账号唯一。并发注册只能有一个成功，昵称、红豆号和登录名独立。密码和密保答案仅存独立加盐哈希，问题加密存储。日志不得出现明文或密钥。 | V2 开发方案及数据库设计 |
| A13 | P0 已定 | 设置三道不同的自定义密保问题。密保、通行密钥和谷歌验证器任选一种可用方式。 | 允许与题面无关的自定义答案。密保随机抽一道，答对即通过，不叠加其他验证。刷新与切换返回不换题，限次、防重放、并发消费及敏感日志检查。 | V2 开发方案及数据库设计 |
| A14 | P0 已定 | 密保可独立兜底找回登录密码和支付密码。首期不提供人工申诉。 | 旧设备不可用且密钥、验证器均丢失时，凭账号和一道密保重置登录密码。重新登录后可用单独的密保挑战重置支付密码，无需人工复核。禁止跨用途复用授权。全部验证方式丢失时无人工代重置。 | V2 开发方案及数据库设计 |

### 钱包与渠道

| 编号 | 处理 | 旧版证据或已定要求 | V2 建议及预期结果 | 定位 |
|---|---|---|---|---|
| W01 | P0 修正 | 支付密码首次只设一次，改密验证有 5 分钟凭证并绑定本人。旧另有短信和密保重置分支。 | 记得旧密码时验证后修改。忘记时在当前登录会话中任选密保、通行密钥、谷歌验证器之一，答对抽中的一题即可重置。不追加动态码或原设备确认。重置授权限时、单次、绑定用途，不解除后台资金锁。 | `U OsAccountServiceImpl.java:447-514` |
| W02 | P0 保留 | 支付密码错误累计到第 5 次锁定，计数首次设 1 天，正确时清除，短信重置另有解锁。资金锁单独检查。 | 第 5 次错误限制试密。重置清除口令错误计数不影响后台资金锁或提现已占用金额。后台解锁检查权限和原因，原提现拒绝或明确失败只释放一次。 | `U OsAccountServiceImpl.java:722-751`<br>`U OsAccountServiceImpl.java:501-514`<br>`U RedisService.java:39-45`<br>`提交 0fcb6557` |
| W03 | P0 排除 | 旧实名认证检查成年人、证件黑名单、重复认证，同证件按未注销数量限制至 10，存在独立人脸开关。 | 不建设平台实名、证件、人脸或同证件计数功能。注册、登录、红包和钱包都不检查实名字段。将来需要额外资料的支付渠道独立评估，当前保持关闭。 | `U OsAccountServiceImpl.java:320-378`<br>`U OsUserMapper.xml:445-455`<br>`提交 98feeb3c` |
| W04 | P0 修正 | 发包预单有环境风控开关，核对 UA、IP、省份和白名单数量。地区查询失败分支记录后放行。 | 测试换机、换网、地址服务故障与名单满额的审计记录。不得要求原设备审批或仅凭 UA、IP 放行。风控、提现审核和自助找回分别处理。 | `U AppBeanPacketController.java:157-159`<br>`U OsRiskServiceImpl.java:46-115`<br>`U OsRiskServiceImpl.java:132-153`<br>`提交 1f6036dd` |
| W05 | P0 保留 | 链上充值手工刷新和扫描均走确认服务，检查交易状态、代币合约、收款地址和交易重复。 | 错误网络、资产、地址、未确认、失败不入账。扫描与手动同时处理仅一笔，链、交易及事件序号组成唯一键，同交易不同转账不互相覆盖。 | `U AppTronController.java:33-40`<br>`U TronScanServiceImpl.java:205-221`<br>`U TronServiceImpl.java:162-192` |
| W06 | P0 修正 | usdt 充值按两位向下截取，低于 0.01 拒绝，直接按数值加主账户。扫描中间表状态与钱包实际入账结果分开。 | 自动每小时刷新，充提同价，手动模式无汇率到期。单笔报价均 10 分钟。覆盖自动任务迟到、模式切换、充值按时入块但确认延迟、过期到账、重放及尾差。手动价不可被迟到的自动更新覆盖。 | `U TronServiceImpl.java:188-217`<br>`U TronScanServiceImpl.java:147-157`<br>`U TronScanServiceImpl.java:215-221` |
| W07 | P0 保留 | 外部提现预单有渠道开关、地址格式、支付密码、余额含费用、通道余额与大于等于阈值审核。预单缓存 5 分钟。 | 新版 USDT 提现报价 10 分钟，确认后冻结并审核，跨小时不改价。校验地址、精度、限额、固定费、百分比、零手续费与非正净额，费用不得重复扣。 | `U OsUsdtTransferServiceImpl.java:76-131`<br>`U OsUsdtTransferServiceImpl.java:136-160`<br>`提交 33dc48d7` |
| W08 | P0 修正 | usdt 外部提现确认扣主账户，审核拒绝将本金加费写独立 USDT 账户。im-develop 扣款与退回都走独立账户。 | 迁移按原单串联主账、USDT 账与审核结果。V2 拒绝只释放原红豆冻结一次，审核与重复拒绝并发不能错退或重复出款。 | `U OsUsdtTransferServiceImpl.java:151-206`<br>`U OsTronTransferServiceImpl.java:45-78`<br>`U OsUsdtAccountServiceImpl.java:183-211`<br>`I OsUsdtTransferServiceImpl.java:142-184`<br>`I OsTronTransferServiceImpl.java:69-78` |
| W09 | P0 排除 | 旧提现识别平台地址后可走免审免费内部转账，自身充值地址拒绝。 | V2 排除内部转账与兑换。识别平台内地址时明确阻止误走旧路径，外部出款未知状态只查原单，不换渠道重付。 | `U OsUsdtTransferServiceImpl.java:101-128`<br>`U OsUsdtTransferServiceImpl.java:211-249`<br>`U TronServiceImpl.java:384-422` |
| W10 | P0 保留 | 旧充值与提现有不同方向开关和渠道选择。直接支付宝实现中仍有调用代理服务的代码。 | 仅启用已选直连渠道，测试无代理依赖和回退路径。关闭入口时历史订单查单、回调和对账继续可用。 | `U AppPayController.java:136-178`<br>`U AliPayServiceImpl.java:397-408`<br>`U PayConfigEnum.java:65-70` |
| W11 | P1 保留 | 银行卡及支付宝充值检查资金锁、支付密码、正数、固定费、各自单笔上限、短窗。支付宝额外查日次数。 | 未开通时拒绝新单。模拟单验证扣费后必须大于零、到账净额与展示原额分列，分渠道测试次数边界和签约收款目标。 | `U OsBandRechargeServiceImpl.java:62-102`<br>`U XsPayServiceImpl.java:166-197`<br>`U AliPayServiceImpl.java:489-520`<br>`提交 03dd3509`<br>`提交 58b7a67c` |
| W12 | P0 修正 | 旧提现最低额、单笔和日限额，银行卡与支付宝阈值不同却使用同一日计数键。手续费按比例加固定额再四舍五入。 | 后台分别调整 USDT、银行卡、支付宝的最低充值和提现。充值看实付原币，提现看含费红豆总额。测低于、等于、设零、配置缺失和旧报价不追溯。明确全局与各渠道日限额，余额、费用、已冻结待审均计入校验。手续费口径按订单快照，跨渠道并发及失败退回测试。 | `U OsAccountServiceImpl.java:256-310`<br>`U OsWithdrawServiceImpl.java:147-160` |
| W13 | P0 保留 | 历史重大资金修复涉及支付宝交易状态和新生返回结果。支付宝处理含验签、待付状态和成功判断。 | 签名正确但业务未成功也不得加钱。回调校验商户、原单、金额、币种和收款方。重复成功、成功后失败、轮询并发各测一次。 | `U AliPayServiceImpl.java:253-301`<br>`提交 d5d3dd49` |
| W14 | P0 保留 | 旧提现人工退回对成功和已退状态设防，保留账单、通知和完成时间。 | 已成功禁退，结果未知不可当失败。审核拒绝或明确失败仅解冻一次，迟到成功转差异处理，通知失败不得再动账。 | `U OsWithdrawServiceImpl.java:167-213`<br>`提交 e0e7b8ce`<br>`提交 ccaf2414` |
| W15 | P0 保留 | 旧红包在途余额以未结订单金额减其已领取合计。历史曾修正提现流水方向、部分领取余额和账单统计。 | 检查红包订单、领取明细与资金流水均保留。发 100、领 30 和 40、退 30 后应有 1 张订单、2 条领取明细、4 次资金变动，默认费用 0.05 只扣一次。验证本金守恒、余额版本与退款重试。 | `U OsBeanPacketMapper.xml:134-147`<br>`U OsBeanPacketServiceImpl.java:1001-1012`<br>`提交 25f9b101`<br>`提交 292bca9f` |
| W16 | P0 修正 | 旧对账按上期结果滚动，非零报警、绝对差额至少 0.5 标异常。自动锁资金调用已注释，前期 ERROR 会提前退出。 | 正负差额均持续报警，留复核及冲正记录，不能跳过后续日期。迁移验收要求差额为零，旧阈值不作为容差。 | `U OsAccountCheckServiceImpl.java:86-164`<br>`提交 1fe5919f` |
| W17 | P0 修正 | 旧 App 账单删除为个人展示标志，后台有物理删除方法。历史查询有 os_bean_bills_back，另有按日归档任务。 | 迁移核对现表、归档及逻辑删除行。个人隐藏与后台到期清理分离，后台清理账单须验证余额、冻结与对账一致。 | `U AppBillsController.java:35-70`<br>`U OsBeanBillsMapper.xml:348-374`<br>`U OsBeanBillsServiceImpl.java:212-277`<br>`U OsBeanBillsServiceImpl.java:532-539` |
| W18 | P0 已定 | 旧清理任务可按时间范围清理账单及红包主表、领取表，处理红包前依赖手续费统计。是否实际调度未知。 | 消息、红包订单及领取明细、账单分别执行物理清理。只扫描已结清且核对通过的资金数据，未退、冻结、争议与对账差异跳过。禁止照抄旧按 ID 范围删表任务。 | `U BillsTask.java:65-69`<br>`U OsBeanBillsServiceImpl.java:72-95`<br>`U OsBeanBillsServiceImpl.java:110-138`<br>`U OsBeanBillsMapper.xml:389-394` |
| W19 | P0 修正 | 旧退款扫描有独立开关、任务锁和每批 500 条限制。不同分支 Cron 启动与任务配置不同。 | 启动后验证实际调度心跳。停机跨过 24 小时再恢复，自动补退，双实例不重退，持续积压报警，日对账验证真实产出。 | `U BeanPacketTask.java:30-51`<br>`U BeanPacketTask.java:60-89`<br>`U OrmosiaPayApplication.java:26 + cron.setting:4-6` |
| W20 | P0 已定 | 红包业务信息与消息卡片分层清理。 | 后台单独可调，默认 90 天。已结清红包和领取记录按评估通过的表清理。未结不删，账单 365 天内可独立查询。仍在保留期的卡片只展示必要状态。 | V2 开发方案及数据库设计 |
| W21 | P0 已定 | 账单使用独立保留期限。 | 默认 365 天，独立调节。采用单一流水，先验证期初余额、资金版本、费用汇总及独立防重，按表试算、授权。清理重跑后余额、冻结、业务核对和对账仍正确，当前余额和期初记录不跟随清理。 | V2 开发方案及数据库设计 |

## 源码索引

在一版仓库根目录按固定提交读取文件。以下 PowerShell 示例不会切换分支。

```powershell
git show 5a89b191:ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsBeanPacketServiceImpl.java | Select-Object -Skip 819 -First 106
git show --stat 5ea85362
```

| 文件 | 一版仓库相对路径 |
|---|---|
| AliPayServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/alipay/service/impl/AliPayServiceImpl.java` |
| AliYunController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/app/AliYunController.java` |
| ApiUserController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/app/ApiUserController.java` |
| AppBeanPacketController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/app/AppBeanPacketController.java` |
| AppBillsController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/app/AppBillsController.java` |
| AppController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/app/AppController.java` |
| AppLoginController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/app/AppLoginController.java` |
| AppPayController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/app/AppPayController.java` |
| AppTeamController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/app/AppTeamController.java` |
| AppTronController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/app/AppTronController.java` |
| BeanPacketTask.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/task/BeanPacketTask.java` |
| BillsTask.java | `ormosia-modules/ormosia-job/src/main/java/com/ormosia/job/task/BillsTask.java` |
| CheckGroupTask.java | `ormosia-modules/ormosia-job/src/main/java/com/ormosia/job/task/CheckGroupTask.java` |
| CheckUserTask.java | `ormosia-modules/ormosia-job/src/main/java/com/ormosia/job/task/CheckUserTask.java` |
| CreateBeanPacketRequest.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/domain/request/CreateBeanPacketRequest.java` |
| ImConfigEnum.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/enums/ImConfigEnum.java` |
| OsAccountCheckServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsAccountCheckServiceImpl.java` |
| OsAccountController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/controller/OsAccountController.java` |
| OsAccountMapper.xml | `ormosia-modules/ormosia-pay/src/main/resources/mapper/pay/OsAccountMapper.xml` |
| OsAccountServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsAccountServiceImpl.java` |
| OsBandRechargeServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsBandRechargeServiceImpl.java` |
| OsBanRecordServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsBanRecordServiceImpl.java` |
| OsBeanBillsController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/controller/OsBeanBillsController.java` |
| OsBeanBillsMapper.xml | `ormosia-modules/ormosia-pay/src/main/resources/mapper/pay/OsBeanBillsMapper.xml` |
| OsBeanBillsServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsBeanBillsServiceImpl.java` |
| OsBeanPacketController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/controller/OsBeanPacketController.java` |
| OsBeanPacketMapper.xml | `ormosia-modules/ormosia-pay/src/main/resources/mapper/pay/OsBeanPacketMapper.xml` |
| OsBeanPacketServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsBeanPacketServiceImpl.java` |
| OsBeanReceiveController.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/controller/OsBeanReceiveController.java` |
| OsDelayGrantServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsDelayGrantServiceImpl.java` |
| OsFriendApplyServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsFriendApplyServiceImpl.java` |
| OsFriendServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsFriendServiceImpl.java` |
| OsGrabOddsServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsGrabOddsServiceImpl.java` |
| OsRiskServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsRiskServiceImpl.java` |
| OsTeamApplyServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsTeamApplyServiceImpl.java` |
| OsTeamController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/controller/OsTeamController.java` |
| OsTeamMapper.xml | `ormosia-modules/ormosia-im/src/main/resources/mapper/im/OsTeamMapper.xml` |
| OsTeamMemberMapper.xml | `ormosia-modules/ormosia-im/src/main/resources/mapper/im/OsTeamMemberMapper.xml` |
| OsTeamMemberServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsTeamMemberServiceImpl.java` |
| OsTeamNoticeServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsTeamNoticeServiceImpl.java` |
| OsTeamServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsTeamServiceImpl.java` |
| OsTronTransferServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsTronTransferServiceImpl.java` |
| OsUsdtAccountServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsUsdtAccountServiceImpl.java` |
| OsUsdtTransferServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsUsdtTransferServiceImpl.java` |
| OsUserConfigServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsUserConfigServiceImpl.java` |
| OsUserController.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/controller/OsUserController.java` |
| OsUserMapper.xml | `ormosia-modules/ormosia-im/src/main/resources/mapper/im/OsUserMapper.xml` |
| OsUserServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/service/impl/OsUserServiceImpl.java` |
| OsWithdrawServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/service/impl/OsWithdrawServiceImpl.java` |
| PacketAlgorithmUtil.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/utils/PacketAlgorithmUtil.java` |
| PayConfig.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/utils/PayConfig.java` |
| PayConfigEnum.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/enums/PayConfigEnum.java` |
| RedisService.java | `ormosia-common/ormosia-common-redis/src/main/java/com/ormosia/common/redis/service/RedisService.java` |
| ShortMessageServiceImpl.java | `ormosia-modules/ormosia-im/src/main/java/com/ormosia/im/aliyun/service/impl/ShortMessageServiceImpl.java` |
| TeamEnum.java | `ormosia-common/ormosia-common-core/src/main/java/com/ormosia/common/core/enums/TeamEnum.java` |
| TronScanServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/tron/service/impl/TronScanServiceImpl.java` |
| TronServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/tron/service/impl/TronServiceImpl.java` |
| XsPayServiceImpl.java | `ormosia-modules/ormosia-pay/src/main/java/com/ormosia/pay/xspay/service/impl/XsPayServiceImpl.java` |

## 提交索引

标题只用于定位。历史提交有后续修改的，以具体版本的调用路径为准。

| 提交 | 日期 | 历史标题 | 对应规则 |
|---|---|---|---|
| `25f9b101` | 2024-06-12 | deBUG | W15 |
| `0ca83e19` | 2024-04-14 | 群昵称修改优化 | G12 |
| `b09042ef` | 2023-12-22 | 新增修改昵称时间限制，新增注销后重新注册限制 | A05 |
| `61c45d50` | 2023-12-21 | 修复自动领取专属红包BUG | R19 |
| `33dc48d7` | 2023-11-20 | 新增USDT提现审核 | W07 |
| `0fcb6557` | 2023-10-16 | 新增支付密码多次失败后锁定 | W02 |
| `8b1a33b9` | 2023-10-15 | 新增专属红包群内显示控制 | R08 |
| `dc335efe` | 2023-10-14 | 红包新增网络费用以及统计相关 | R05 |
| `23275c83` | 2023-09-23 | 专属红包不限流 | R11 |
| `5ea85362` | 2023-09-22 | 修复红包转发BUG | M01 |
| `d03f6e3b` | 2023-09-21 | 修复群搜索BUG | A07 |
| `baebf45e` | 2023-09-21 | 用户昵称限制唯一性，群昵称限制唯一，新增修改限流 | G12 |
| `e0e7b8ce` | 2023-09-14 | 新增提现失败退回功能 | W14 |
| `371d0857` | 2023-09-01 | 新增红包领取通知开关 | R16 |
| `e342f0c5` | 2023-07-20 | 群成员数量可配置 | G01 |
| `1fe5919f` | 2023-06-20 | 取消误差过大封禁资金账户 | W16 |
| `58b7a67c` | 2023-06-03 | 充值消息显示改为未扣除手续费金额 | W11 |
| `e104557a` | 2023-05-22 | 新增申请添加好友来源记录 | A08 |
| `1f6036dd` | 2023-04-13 | 新增风控白名单数量限制 | W04 |
| `b169d552` | 2023-03-10 | 新增群主转让功能开关，优化移除群成员逻辑，添加权限校验 | G07 |
| `0ada2629` | 2022-12-09 | 修改红包限流添加可配置，修改普通红包金额覆写 | R03 |
| `cccdc77f` | 2022-12-07 | 新增未实名不可领取红包开关 | R12 |
| `5f2ab817` | 2022-12-05 | 非群成员禁止发送消息校验 | M02 |
| `5c4f1c05` | 2022-12-02 | 添加非好友不可发送豆包限制 | R02 |
| `2f456858` | 2022-11-30 | 修复群成员限制统计BUG | G02 |
| `23915e14` | 2022-11-29 | 申请添加好友新增限流，修复好友申请同意BUG | A09 |
| `929d4abb` | 2022-11-27 | 关键字禁止 | M03 |
| `53f51361` | 2022-11-26 | 消息发送好友校验 | M02 |
| `03dd3509` | 2022-10-08 | 支付宝充值限制身份证必须为同一账户 | W11 |
| `292bca9f` | 2022-08-30 | 修复统计未领红包余额问题 | W15 |
| `e97433e3` | 2022-04-28 | 延迟入账漏洞修复 | R21 |
| `bfc9e020` | 2022-04-25 | 群聊红包限流忽略群主管理员，新增追回订单表 | R10 |
| `98feeb3c` | 2022-04-25 | 1.恢复一张身份证可以注册10个账户(不含注销的) 2.历史账单从库查询 | W03 |
| `4c58f390` | 2022-04-16 | 修复拉人入群BUG，直接入群过滤验证成员 | G04 |
| `8aca4ece` | 2022-04-16 | 修复退群功能和删除好友功能 | A10 |
| `cab0f62e` | 2022-04-12 | 全局禁言禁止抢红包 | R07 |
| `143f47ae` | 2022-04-08 | 新增短信限流，添加短信验证错误次数限制，关闭当面付扫码接口 | A02 |
| `3f06ac18` | 2022-03-17 | 去除主动申请邀请人信息 | G03 |
| `782d6259` | 2022-02-21 | 群聊全员禁止领取豆包修改专属豆包可领 | R09 |
| `ccaf2414` | 2022-02-11 | 修改提现退回的完成时间字段 | W14 |
| `95e4772b` | 2022-02-10 | 群贡献列表 | G14 |
| `be09aaab` | 2022-02-10 | 修改群助手 | G13 |
| `d5d3dd49` | 2022-01-22 | 紧急修复重大资金BUG | W13 |
| `df7e9a2d` | 2022-01-14 | 修改登录，新增注册邀请码绑定 | A11 |
