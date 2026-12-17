-- 新版若依后台独立初始化，先导入 ry_20261117.sql。只执行一次，不覆盖运营配置。
USE `ry-cloud`;
SET NAMES utf8mb4;

INSERT INTO sys_config(config_name,config_key,config_value,config_type,create_by,create_time,remark) VALUES
('红豆-最低充值（USDT）','ormosia.cash.trc20.minDeposit','0','Y','admin',NOW(),'TRC20 实付 USDT，最多 6 位小数。0 不另设门槛。'),
('红豆-最低提现（USDT）','ormosia.cash.trc20.minWithdraw','0','Y','admin',NOW(),'提现到 TRC20，填含手续费的红豆总额，最多 4 位小数。0 不另设门槛。'),
('红豆-最低充值（银行卡）','ormosia.cash.bank.minDeposit','0','Y','admin',NOW(),'银行卡实付人民币元，最多 2 位小数。0 不另设门槛。'),
('红豆-最低提现（银行卡）','ormosia.cash.bank.minWithdraw','0','Y','admin',NOW(),'提现到银行卡，填含手续费的红豆总额，最多 4 位小数。0 不另设门槛。'),
('红豆-最低充值（支付宝）','ormosia.cash.alipay.minDeposit','0','Y','admin',NOW(),'支付宝实付人民币元，最多 2 位小数。0 不另设门槛。'),
('红豆-最低提现（支付宝）','ormosia.cash.alipay.minWithdraw','0','Y','admin',NOW(),'提现到支付宝，填含手续费的红豆总额，最多 4 位小数。0 不另设门槛。');

-- 内置键由初始化脚本保留。后台仍使用原参数权限、修改日志和缓存刷新。
DELIMITER //
CREATE TRIGGER cash_config_insert BEFORE INSERT ON sys_config FOR EACH ROW
BEGIN
  IF NEW.config_key LIKE 'ormosia.cash.%' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Reserved cash configuration key';
  END IF;
END//
CREATE TRIGGER cash_config_update BEFORE UPDATE ON sys_config FOR EACH ROW
BEGIN
  IF OLD.config_key LIKE 'ormosia.cash.%' OR NEW.config_key LIKE 'ormosia.cash.%' THEN
    IF NOT (CAST(NEW.config_key AS BINARY) <=> CAST(OLD.config_key AS BINARY))
       OR NOT (NEW.config_type <=> 'Y') THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Cash limit keys must remain built-in and unchanged';
    END IF;
    IF NEW.config_value IS NULL OR NOT REGEXP_LIKE(NEW.config_value,
        CASE WHEN OLD.config_key LIKE '%.minWithdraw' THEN '^[0-9]{1,20}([.][0-9]{1,4})?$'
             WHEN OLD.config_key='ormosia.cash.trc20.minDeposit' THEN '^[0-9]{1,22}([.][0-9]{1,6})?$'
             ELSE '^[0-9]{1,22}([.][0-9]{1,2})?$' END)
       OR REGEXP_LIKE(NEW.config_value,'[^0-9.]') THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Invalid cash limit value or precision';
    END IF;
  END IF;
END//
CREATE TRIGGER cash_config_delete BEFORE DELETE ON sys_config FOR EACH ROW
BEGIN
  IF OLD.config_key LIKE 'ormosia.cash.%' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Cash limit keys cannot be removed';
  END IF;
END//
DELIMITER ;
