"""Validate schemas in a NEW disposable MySQL instance. No use of installed services."""
import argparse
import os
import secrets
import subprocess as sp
import tempfile
import time
from pathlib import Path

from verify_services import ROOT, HIDDEN, SERVICES, free_port, verify


def check(cond, message):
    if not cond:
        raise RuntimeError(message)


def check_comments(sql, schema, require_tables=False):
    metadata = f"""FROM information_schema.columns c JOIN information_schema.tables t
        ON c.table_schema=t.table_schema AND c.table_name=t.table_name
        WHERE t.table_type='BASE TABLE' AND t.table_schema='{schema}'"""
    table_check = " OR TRIM(t.table_comment)=''" if require_tables else ""
    missing = sql(f"""SELECT CONCAT(c.table_name,'.',c.column_name) {metadata}
        AND (TRIM(c.column_comment)=''{table_check});""")
    check(not missing, f"{schema}: missing column or table comments: {missing}")
    count = int(sql(f"SELECT COUNT(*) {metadata};"))
    check(count > 0, f"No columns found in {schema}")
    return count


def run(bin_dir, with_services, redis_server, keep):
    server = str(bin_dir / "mysqld")
    client = str(bin_dir / "mysql")
    options = dict(creationflags=HIDDEN, stdout=sp.PIPE, stderr=sp.STDOUT)
    port = free_port()
    password = secrets.token_hex(24)
    env = dict(os.environ, MYSQL_PWD=password)
    with tempfile.TemporaryDirectory(prefix="ormosia_test_") as temp:
        d = Path(temp)
        data = d / "data"
        common = [server, "--no-defaults", "--basedir=" + str(bin_dir.parent),
                  "--datadir=" + str(data), "--skip-log-bin", "--secure-file-priv=NULL",
                  "--innodb-buffer-pool-size=64M", "--mysqlx=OFF"]
        init = sp.run(common + ["--initialize-insecure"], cwd=temp, timeout=120, **options)
        check(init.returncode == 0, init.stdout.decode(errors="replace")[-1400:])
        bootstrap = d / "init.sql"
        bootstrap.write_text(f"ALTER USER 'root'@'localhost' IDENTIFIED BY '{password}';\n", encoding="ascii")
        args = common + [f"--port={port}", "--bind-address=127.0.0.1", "--init-file=" + bootstrap.as_posix(),
                         "--log-error=" + (d / "server.log").as_posix()]
        conn = [client, "--no-defaults", "--protocol=TCP", "--host=127.0.0.1", f"--port={port}",
                "--user=root", "--batch", "--skip-column-names", "--default-character-set=utf8mb4",
                "--connect-timeout=2"]

        def sql(statement, error=None):
            result = sp.run(conn, input=statement.encode(), cwd=temp, env=env, timeout=90, **options)
            output = result.stdout.decode("utf-8", errors="replace").strip()
            if error:
                check(result.returncode != 0 and "ERROR " + str(error) in output,
                      f"Expected MySQL error {error}, got {output[:300]}")
            else:
                check(result.returncode == 0, output[-600:].replace(password, "[redacted]"))
            return output

        proc = sp.Popen(args, cwd=temp, creationflags=HIDDEN, stdout=sp.DEVNULL, stderr=sp.DEVNULL)
        verified = False
        try:
            for _ in range(90):
                if proc.poll() is not None:
                    break
                try:
                    actual = sql("SELECT @@datadir;")
                except RuntimeError:
                    time.sleep(0.5)
                    continue
                verified = Path(actual).samefile(data)
                break
            if not verified:
                log = d / "server.log"
                raise RuntimeError(log.read_text(errors="replace")[-1200:].replace(password, "[redacted]")
                                   if log.exists() else "Isolated server failed to start")
            print("Temporary MySQL " + sql("SELECT VERSION();"), flush=True)
            base = ROOT / "sql"
            sql("CREATE DATABASE `ry-cloud` CHARACTER SET utf8mb4;")
            for file in ["ry_20261117.sql", "quartz.sql", "ormosia_cash_config.sql", "ry_config_20260918.sql"]:
                sql("USE `ry-cloud`;\n" + (base / file).read_text(encoding="utf-8-sig"))
                print("OK", file, flush=True)
            for schema in ("ry-cloud", "ry-config"):
                print(schema, check_comments(sql, schema), "documented columns", flush=True)
            for i, name in enumerate(SERVICES, 1):
                file = base / "ormosia" / f"{i:02}_{name}.sql"
                sql(file.read_text(encoding="utf-8-sig"))
                tables = sql(f"SELECT count(*) FROM information_schema.tables WHERE table_type='BASE TABLE' AND table_schema='ormosia_{name}';")
                check(int(tables) == file.read_text(encoding="utf-8-sig").count("CREATE TABLE "), name)
                columns = check_comments(sql, f"ormosia_{name}", require_tables=True)
                print(name, tables, "tables,", columns, "documented columns", flush=True)
            reconcile = (base / "checks" / "reconcile.sql").read_text(encoding="utf-8-sig")
            check(not sql(reconcile), "Unexpected opening balances")
            validate(sql, reconcile)
            if with_services:
                sql(f"CREATE USER 'ormosia_probe'@'localhost' IDENTIFIED BY '{password}';")
                for name in SERVICES:
                    sql(f"GRANT SELECT ON ormosia_{name}.* TO 'ormosia_probe'@'localhost';")
                verify((port, password))
            if redis_server:
                from verify_admin import run_admin
                run_admin(sql, d, port, redis_server.resolve(), keep)
        finally:
            if verified and proc.poll() is None:
                try:
                    sql("SHUTDOWN;")
                except (RuntimeError, sp.TimeoutExpired):
                    pass
            try:
                proc.wait(timeout=15)
            except sp.TimeoutExpired:
                proc.kill()
                proc.wait()


def validate_cash_limits(sql, w):
    config = "`ry-cloud`.sys_config"
    check(sql(f"SELECT COUNT(*) FROM {config} WHERE config_key LIKE 'ormosia.cash.%' "
              "AND config_type='Y' AND config_value='0';") == "6", "Missing initial cash limits")
    for method in ("TRC20", "BANK", "ALIPAY"):
        for direction in ("DEPOSIT", "WITHDRAW"):
            key = f"ormosia.cash.{method.lower()}.min{direction.title()}"
            match = f"WHERE config_key='{key}'"
            set_value = f"UPDATE {config} SET config_value="
            withdrawal = direction == "WITHDRAW"
            trc = method == "TRC20"
            invalid = "1.00001" if withdrawal else ("1.0000001" if trc else "1.001")
            for bad in ("-1", "1e2", "", invalid):
                sql(f"{set_value}'{bad}' {match};", 1644)
            sql(f"UPDATE {config} SET config_type='N' {match};", 1644)
            sql(f"UPDATE {config} SET config_key='other' {match};", 1644)
            sql(f"DELETE FROM {config} {match};", 1644)

            # Simulate the service passing the trusted configuration into the quote.
            currency = "USDT" if trc else "CNY"
            rate = "2,7.2,NOW(3)" if trc else "NULL,NULL,NULL"
            external = "10" if trc else "72"
            exact = "72" if withdrawal else external
            step = "0001" if withdrawal else ("000001" if trc else "01")
            for threshold, error in ((f"{exact}.{step}", 3819), (exact, None), ("0", None)):
                sql(f"{set_value}'{threshold}' {match};")
                snapshot = sql(f"SELECT config_value FROM {config} {match};")
                check(snapshot == threshold, f"Invalid admin setting {key}")
                w(f"""START TRANSACTION;
                    INSERT INTO cash_order(id,user_id,request_key,direction,method,currency,external_amount,
                        bean_amount,minimum_amount,pricing_snapshot,rate_version,bean_per_usdt,quoted_at)
                    VALUES(88,1,'test','{direction}','{method}','{currency}',{external},
                        72,{snapshot},JSON_OBJECT('minimumKey','{key}'),{rate});
                    ROLLBACK;""", error)
    print("OK: six built-in cash limits, unit precision, value validation and order boundaries", flush=True)


def validate(sql, reconcile):
    def db(name):
        def query(statement, error=None):
            return sql(f"USE ormosia_{name}; SET time_zone='+00:00'; " + statement, error)
        return query

    s, im, w, p = map(db, ("social", "im", "wallet", "payment"))
    s("""INSERT INTO app_user(id,login_name,bean_no,nickname,password_hash)
           VALUES (1,'alice',11,'Alice','fixture'),(2,'bob',22,'Bob','fixture'),(3,'c',33,'C','fixture');
         INSERT INTO chat_group(id,name,owner_id) VALUES(3,'Team',1);
         INSERT INTO group_enrollment(id,group_id,user_id,inviter_id,source) VALUES(4,3,2,1,'INVITE');""")
    s("INSERT INTO group_enrollment(id,group_id,user_id,source) VALUES(5,3,2,'SCAN');", 1062)
    s("UPDATE group_enrollment SET state='LEFT',joined_at=NOW(),left_at=NOW(),exit_reason='LEFT',join_seq=1 WHERE id=4;"
      "INSERT INTO group_enrollment(id,group_id,user_id,inviter_id,source) VALUES(5,3,2,3,'INVITE');")
    check(s("SELECT inviter_id,state FROM group_contribution;") == "1\tLEFT", "Pending invite changed credit")
    s("UPDATE group_enrollment SET state='JOINED',joined_at=NOW(),join_seq=2 WHERE id=5;")
    check(s("SELECT inviter_id,state FROM group_contribution;") == "3\tJOINED", "Duplicate invitation credit")
    check(s("SELECT mobile_entry_enabled,alias_changes_daily,friend_requests_daily,searches_daily "
            "FROM social_policy;") == "0\t1\t30\t100", "Social defaults")
    s("INSERT INTO registration_code(code,inviter_id) VALUES('invite',1);"
      "INSERT INTO registration_invite(user_id,inviter_id,code) VALUES(2,1,'invite');")
    check(s("SELECT COUNT(*) FROM contact WHERE is_friend=1;") == "2", "Invite did not link both users")
    s("INSERT INTO registration_invite(user_id,inviter_id,code) VALUES(2,1,'invite');", 1062)
    s("INSERT INTO registration_invite(user_id,inviter_id,code) VALUES(1,1,'invite');", 3819)
    for slot in range(1, 5):
        s(f"INSERT INTO security_question VALUES(1,{slot},'fixture',UNHEX(SHA2('{slot}',256)),'hash');",
          3819 if slot == 4 else None)
    check(s("SELECT id FROM login_ready;") == "1", "Three security questions required")
    s("INSERT INTO verification_challenge(token_hash,user_id,session_hash,purpose,credential_version,question_slot,expires_at)"
      " VALUES(UNHEX(SHA2('token',256)),1,UNHEX(SHA2('session',256)),'PAY_RESET',1,2,NOW()+INTERVAL 5 MINUTE);")
    consume = ("UPDATE verification_challenge SET passed_by='QUESTION',consumed_at=NOW(3) "
               "WHERE token_hash=UNHEX(SHA2('token',256)) AND purpose='PAY_RESET' AND consumed_at IS NULL; SELECT ROW_COUNT();")
    check(s(consume) == "1" and s(consume) == "0", "Replayed verification challenge")
    print("OK: account policies, invitation history, security slots and single-use challenge", flush=True)

    im("INSERT INTO conversation(id,kind,group_id,auto_delete_days) VALUES(3,'GROUP',3,1);"
       "INSERT INTO conversation_member(user_id,conversation_id,conversation_kind,enrollment_id,since_seq)"
       " VALUES(2,3,'GROUP',5,2);")
    im("UPDATE conversation SET auto_delete_days=2;", 3819)
    insert = "INSERT INTO message(id,conversation_id,seq,sender_id,client_msg_id,kind,body) VALUES"
    im(insert + "(1,3,1,1,'a','TEXT',JSON_OBJECT()),(2,3,2,1,'b','FILE',JSON_OBJECT());")
    im(insert + "(5,3,3,1,'a','TEXT',JSON_OBJECT());", 1062)
    im(insert + "(6,3,2,1,'c','TEXT',JSON_OBJECT());", 1062)
    check(im("SELECT seq FROM member_message;") == "2", "History before join was visible")
    im("INSERT INTO message(id,conversation_id,seq,sender_id,client_msg_id,kind,body,packet_id,sent_at)"
       " VALUES(3,3,3,1,'p','PACKET',JSON_OBJECT(),100,NOW()-INTERVAL 2 DAY);"
       "UPDATE conversation_member SET clear_seq=3; UPDATE conversation SET auto_delete_days=0;")
    check(im("SELECT seq FROM member_message;") == "3", "Clear hid unsettled packet")
    im("INSERT INTO message_hide(user_id,message_id) VALUES(2,3);", 1644)
    im("UPDATE message SET recalled_at=NOW() WHERE id=3;", 3819)
    im("UPDATE message SET packet_settled_at=NOW(3) WHERE id=3;")
    check(not im("SELECT seq FROM member_message;"), "Settled expired packet returned")
    check(im("SELECT TIMESTAMPDIFF(HOUR,sent_at,conversation_expires_at) FROM message WHERE id=2;") == "24",
          "Timer was changed retroactively")
    im("INSERT INTO message(id,conversation_id,seq,sender_id,client_msg_id,kind,body,system_subtype,related_packet_id,sent_at)"
       " VALUES(4,3,4,0,'cl','SYSTEM',JSON_OBJECT(),'CLAIM',100,'2025-01-01 15:58:00');")
    check(im("SELECT TIMESTAMPDIFF(MINUTE,sent_at,notice_expires_at) FROM message WHERE id=4;") == "2",
          "Notice should expire at midnight in Shanghai")
    im("UPDATE retention_policy SET max_days=1; UPDATE retention_policy SET max_days=90;")
    check(im("SELECT expired_through>UTC_TIMESTAMP()-INTERVAL 2 DAY FROM retention_policy;") == "1",
          "Retention watermark regressed")
    print("OK: history, idempotency, expiry, packet settlement, notice midnight, retention watermark", flush=True)

    check(w("SELECT packet_fee_yuan,packet_days,bill_days FROM wallet_policy;") == "0.0500\t90\t365",
          "Incorrect wallet defaults")
    w("INSERT INTO wallet(user_id) VALUES(1),(2),(3);")
    check(w("SELECT SUM(auto_claim_targeted) FROM wallet;") == "3", "Targeted claim default")
    w("UPDATE wallet SET available=-1 WHERE user_id=1;", 3819)
    w("UPDATE wallet_policy SET packet_fee_yuan=-1;", 3819)
    w("""SET @t=NOW(3)-INTERVAL 2 DAY;
         INSERT INTO packet_quote(id,sender_id,request_key,payload_digest,total_amount,created_at,consumed_at)
           VALUES(10,1,'p','fixture',100,@t,@t);
         UPDATE wallet_policy SET packet_fee_yuan=0;
         INSERT INTO packet_quote(id,sender_id,request_key,payload_digest,total_amount)
           VALUES(11,1,'q','fixture',100);
         INSERT INTO red_packet(id,quote_id,request_key,sender_id,conversation_id,group_id,kind,
              total_amount,total_count,left_amount,left_count,created_at)
           VALUES(100,10,'p',1,3,3,'RANDOM',100,3,100,3,@t);""")
    check(w("SELECT fee_amount,TIMESTAMPDIFF(HOUR,created_at,expires_at) FROM red_packet;") == "0.0500\t24",
          "Quote changed or invalid packet lifetime")
    check(w("SELECT fee_amount FROM packet_quote WHERE id=11;") == "0.0000", "Zero packet fee ignored")
    w("UPDATE red_packet SET state='EMPTY',left_amount=0,left_count=0;", 3819)
    flow = ("INSERT INTO wallet_flow(id,user_id,biz_type,biz_id,action_code,available_delta,frozen_delta,"
            "available_after,frozen_after,fee_amount,balance_version) VALUES")
    targeted = ("START TRANSACTION; UPDATE packet_quote SET consumed_at=created_at WHERE id=11;"
                "INSERT INTO red_packet(id,quote_id,request_key,sender_id,conversation_id,group_id,recipient_id,kind,"
                "total_amount,total_count,left_amount,left_count) VALUES(101,11,'q',1,3,3,2,'TARGETED',100,1,100,1);")
    auto = ("INSERT INTO packet_claim(id,packet_id,user_id,amount,claim_method)"
            " VALUES(4,101,2,100,'AUTO');")
    w(targeted + auto.replace("101,2", "101,3").replace("AUTO", "MANUAL"), 1644)
    w(targeted + auto + "ROLLBACK;")
    w(targeted + "UPDATE wallet SET auto_claim_targeted=0 WHERE user_id=2;" + auto, 1644)
    w(targeted + auto + auto.replace("4,101", "5,101"), 1062)
    w(flow + """(1,1,'ADJUST',1,'OPENING',200,0,200,0,0,1),
                (2,1,'PACKET',100,'SEND',-100.05,0,99.95,0,0.05,2);""")
    w(flow + "(9,1,'PACKET',100,'SEND',-10,0,89.95,0,0,3);", 1062)
    w(flow + "(9,1,'PACKET',100,'REFUND',10,0,109.95,0,0,2);", 1062)
    w("""INSERT INTO packet_claim(id,packet_id,user_id,amount,claimed_at) VALUES
         (1,100,2,30,NOW()-INTERVAL 36 HOUR),(2,100,3,40,NOW()-INTERVAL 36 HOUR);
         UPDATE red_packet SET state='REFUNDED',settled_at=NOW(),refunded_amount=30,left_amount=0,left_count=0;""")
    w("INSERT INTO packet_claim(id,packet_id,user_id,amount) VALUES(3,100,2,5);", 1644)
    check("BUSINESS_FLOW" in sql(reconcile), "Missing claim flows not detected")
    w(flow + """(3,2,'PACKET',100,'CLAIM',30,0,30,0,0,1),
                (4,3,'PACKET',100,'CLAIM',40,0,40,0,0,1),
                (5,1,'PACKET',100,'REFUND',30,0,129.95,0,0,3);
         UPDATE wallet SET available=CASE user_id WHEN 1 THEN 129.95 WHEN 2 THEN 30 ELSE 40 END,
           balance_version=IF(user_id=1,3,1);""")
    check(not sql(reconcile), "Packet flow should balance")
    w("UPDATE wallet SET available=available+1 WHERE user_id=3;")
    check("BALANCE" in sql(reconcile), "Balance error not detected")
    w("UPDATE wallet SET available=available-1 WHERE user_id=3;")
    w("UPDATE usdt_pricing SET is_current=0;"
      "INSERT INTO usdt_pricing(version,mode,rate) VALUES(2,'AUTO',7.2);")
    check(w("SELECT refresh_seconds FROM usdt_pricing WHERE is_current=1;") == "3600", "Wrong refresh")
    w("INSERT INTO usdt_pricing(version,mode,rate) VALUES(3,'MANUAL',7.5);", 1062)
    validate_cash_limits(sql, w)
    w("""INSERT INTO cash_order(id,user_id,request_key,direction,method,currency,external_amount,
            bean_amount,bean_fee,minimum_amount,pricing_snapshot,rate_version,bean_per_usdt,quoted_at)
          VALUES(9,1,'wd','WITHDRAW','TRC20','USDT',10,72,0,72,JSON_OBJECT(),2,7.2,NOW(3));""")
    w("UPDATE cash_order SET minimum_amount=0;", 1644)
    w("UPDATE cash_order SET locked_at=quote_expires_at;", 3819)
    w("UPDATE cash_order SET state='REVIEW', locked_at=quoted_at+INTERVAL 599 SECOND;"
      "UPDATE wallet SET available=57.95,frozen=72,balance_version=4 WHERE user_id=1;" +
      flow + "(6,1,'WITHDRAW',9,'FREEZE',-72,72,57.95,72,0,4);")
    check(not sql(reconcile), "Withdrawal freeze failed reconciliation")
    w("UPDATE cash_order SET state='REJECTED';"
      "UPDATE wallet SET available=129.95,frozen=0,balance_version=5 WHERE user_id=1;" +
      flow + "(7,1,'WITHDRAW',9,'RELEASE',72,-72,129.95,0,0,5);")
    w(flow + "(8,1,'WITHDRAW',9,'PAYOUT',0,-72,129.95,0,0,6);", 1062)
    check(not sql(reconcile), "Rejected withdrawal must release the original amount")
    print("OK: packet fees, claims, refund, balance discrepancy, rates, quote boundary and release", flush=True)

    check(p("SELECT COUNT(*) FROM payment_channel WHERE deposit_enabled=0 AND withdraw_enabled=0;") == "5",
          "Unexpected default channels")
    p("UPDATE payment_channel SET deposit_enabled=1 WHERE code='TRON_USDT';", 3819)
    p("INSERT INTO event_inbox(consumer,event_id) VALUES('wallet',5);")
    p("INSERT INTO event_inbox(consumer,event_id) VALUES('wallet',5);", 1062)
    transfer = ("INSERT INTO chain_transfer(network,tx_hash,log_index,token_contract,to_address,block_height,"
                "block_time,amount) VALUES('TRC20','fixture',1,'asset','receiver',10,NOW(),10);")
    p(transfer)
    p(transfer, 1062)
    print("OK: channels disabled, chain event deduplication, inbox", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--bin", type=Path, required=True, help="MySQL 8 bin directory")
    parser.add_argument("--services", action="store_true", help="Also test packaged services against temporary DB")
    parser.add_argument("--redis-server", type=Path, help="Also smoke-test admin stack with this Redis executable")
    parser.add_argument("--preview", action="store_true", help="Keep admin stack until Enter is pressed")
    opts = parser.parse_args()
    if opts.preview and not opts.redis_server:
        parser.error("--preview requires --redis-server")
    run(opts.bin.resolve(), opts.services, opts.redis_server, opts.preview)
