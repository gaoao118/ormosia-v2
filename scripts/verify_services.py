"""Smoke-test the actual packaged services on loopback. Standard Python 3.9+ only."""
import json
import os
from pathlib import Path
import socket
import subprocess
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
SERVICES = ("social", "im", "wallet", "payment")
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def verify(db=None):
    logs = ROOT / "target" / "smoke"
    logs.mkdir(parents=True, exist_ok=True)
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    for name in SERVICES:
        jar = ROOT / "ormosia-services" / ("ormosia-" + name) / "target" / ("ormosia-" + name + ".jar")
        if not jar.is_file():
            raise FileNotFoundError(f"Run mvn package first: {jar}")
        port = free_port()
        args = ["java", "-Xmx256m", "-jar", str(jar), f"--server.port={port}",
                "--server.address=127.0.0.1", "--spring.cloud.nacos.discovery.enabled=false",
                "--spring.profiles.active=" + ("db" if db else "local")]
        if db:
            args.append("--management.endpoint.health.show-details=always")
        env = os.environ.copy()
        if db:
            prefix = "ORMOSIA_" + name.upper()
            env[prefix + "_USER"] = "ormosia_probe"
            env[prefix + "_PASSWORD"] = db[1]
            env[prefix + "_URL"] = (f"jdbc:mysql://127.0.0.1:{db[0]}/ormosia_{name}"
                                    "?connectionTimeZone=UTC&forceConnectionTimeZoneToSession=true")
        path = logs / (name + ".log")
        with path.open("wb") as output:
            proc = subprocess.Popen(args, cwd=logs, env=env, stdout=output,
                                    stderr=subprocess.STDOUT, creationflags=HIDDEN)
            try:
                deadline = time.monotonic() + 65
                while time.monotonic() < deadline and proc.poll() is None:
                    try:
                        with opener.open(f"http://127.0.0.1:{port}/actuator/health", timeout=3) as response:
                            health = json.load(response)
                        if health["status"] == "UP":
                            if db and health.get("components", {}).get("db", {}).get("status") != "UP":
                                raise RuntimeError(f"{name}: no live DB health contributor: {health}")
                            print(f"{name}: UP ({'db' if db else 'local'})", flush=True)
                            break
                    except OSError:
                        pass
                    time.sleep(0.5)
                else:
                    raise RuntimeError(f"{name} did not become healthy. See {path}")
            finally:
                if proc.poll() is None:
                    proc.terminate()
                try:
                    proc.wait(8)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


if __name__ == "__main__":
    verify()
