"""Run upstream gateway/auth/system on loopback with a disposable Redis and test MySQL."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess as sp
import time
import urllib.request

from verify_services import ROOT, HIDDEN, free_port

JARS = {
    "ruoyi-system": "ruoyi-modules/ruoyi-system/target/ruoyi-modules-system.jar",
    "ruoyi-auth": "ruoyi-auth/target/ruoyi-auth.jar",
    "ruoyi-gateway": "ruoyi-gateway/target/ruoyi-gateway.jar",
}


def stop(proc):
    if proc.poll() is None:
        proc.terminate()
    try:
        proc.wait(8)
    except sp.TimeoutExpired:
        proc.kill()
        proc.wait()


def run_admin(sql, temp, db_port, redis_server, keep):
    logs = ROOT / "target" / "smoke"
    logs.mkdir(exist_ok=True, parents=True)
    pwd = secrets.token_hex(24)
    sql(f"CREATE USER 'ry_local'@'localhost' IDENTIFIED BY '{pwd}';"
        "GRANT SELECT, INSERT, UPDATE, DELETE ON `ry-cloud`.* TO 'ry_local'@'localhost';")
    ports = {}
    for name in [*JARS, "redis"]:
        while (p := free_port()) in ports.values() or p == db_port:
            pass
        ports[name] = p
    redis_pwd = secrets.token_hex(24)
    (temp / "redis.conf").write_text(
        f'bind 127.0.0.1\nport {ports["redis"]}\nrequirepass {redis_pwd}\nsave ""\nappendonly no\n', encoding="ascii")
    env = os.environ.copy()
    env.update(SPRING_DATASOURCE_DYNAMIC_DATASOURCE_MASTER_USERNAME="ry_local",
               SPRING_DATASOURCE_DYNAMIC_DATASOURCE_MASTER_PASSWORD=pwd,
               SPRING_DATASOURCE_DYNAMIC_DATASOURCE_MASTER_URL=(
                   f"jdbc:mysql://127.0.0.1:{db_port}/ry-cloud?characterEncoding=utf8&serverTimezone=UTC"),
               SPRING_DATA_REDIS_HOST="127.0.0.1", SPRING_DATA_REDIS_PORT=str(ports["redis"]),
               SPRING_DATA_REDIS_PASSWORD=redis_pwd)
    with ExitStack() as stack:
        def start(name, cmd):
            output = stack.enter_context((logs / (name + ".log")).open("wb"))
            proc = sp.Popen(cmd, cwd=temp, env=env, stdout=output, stderr=sp.STDOUT, creationflags=HIDDEN)
            stack.callback(stop, proc)
            return proc

        procs = {"redis": start("redis", [str(redis_server), "redis.conf"])}
        for name, jar in JARS.items():
            raw = sql(f"SELECT HEX(content) FROM `ry-config`.config_info WHERE data_id='{name}-dev.yml';")
            config = bytes.fromhex(raw).decode()
            # The fixture is used here only in this isolated instance.
            if not config.strip():
                raise RuntimeError("Missing fixture for " + name)
            (temp / (name + ".yml")).write_text(config, encoding="utf-8")
            procs[name] = start(name, [
                "java", "-Xmx320m", "-Dspring.cloud.bootstrap.name=ormosia-local",
                "-jar", str(ROOT / jar), "--spring.config.name=" + name, "--spring.application.name=" + name,
                "--server.address=127.0.0.1", "--server.port=" + str(ports[name]),
                "--spring.cloud.nacos.config.enabled=false", "--spring.cloud.nacos.discovery.enabled=false",
                "--spring.cloud.sentinel.enabled=false", "--management.endpoints.web.exposure.include=health",
                "--spring.datasource.druid.stat-view-servlet.enabled=false",
                *[f"--spring.cloud.discovery.client.simple.instances.{app}[0].uri=http://127.0.0.1:{ports[app]}"
                  for app in ("ruoyi-auth", "ruoyi-system")]])
        deadline = time.monotonic() + 100
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        base = f"http://127.0.0.1:{ports['ruoyi-gateway']}"
        last = "not ready"
        while time.monotonic() < deadline:
            for name, proc in procs.items():
                if proc.poll() is not None:
                    raise RuntimeError(f"{name} stopped, inspect target/smoke/{name}.log")
            try:
                for name, port in ports.items():
                    with socket.create_connection(("127.0.0.1", port), timeout=1):
                        pass
                with opener.open(base + "/code", timeout=6) as response:
                    result = json.load(response)
                if result.get("code") == 200 and result.get("img") and result.get("uuid"):
                    print("OK: RuoYi gateway captcha, Redis, auth and system ports", flush=True)
                    break
                last = str(result.get("code"))
            except (OSError, ValueError) as exc:
                last = str(exc)
            time.sleep(1)
        else:
            raise RuntimeError(f"Gateway test failed: {last}. See target/smoke/")
        if keep:
            print(f"Local only. Run in ruoyi-ui: $env:ORMOSIA_GATEWAY='{base}'; npm.cmd run dev", flush=True)
            input("Press Enter to stop the disposable environment and discard all data. ")
