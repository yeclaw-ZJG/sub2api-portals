#!/usr/bin/env python3
"""Run the two integration tests in separate, temporary local clusters."""

import argparse
from pathlib import Path
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile


def checked(cmd, env, cwd):
    # A background server can inherit a pipe on Windows. Use files for both
    # streams so the parent never waits on an open handle in a child process.
    subprocess.run(
        cmd,
        cwd=cwd,
        env=env,
        check=True,
        timeout=120,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def run(package, source, tools):
    keep = {
        "PATH",
        "SYSTEMROOT",
        "COMSPEC",
        "TEMP",
        "TMP",
        "TMPDIR",
        "WINDIR",
        "HOME",
        "LOCALAPPDATA",
        "APPDATA",
        "USERPROFILE",
        "PROGRAMDATA",
        "GOPATH",
        "GOROOT",
        "GOCACHE",
        "GOMODCACHE",
        "GOMAXPROCS",
        "GOTOOLCHAIN",
        "LANG",
        "LC_ALL",
    }
    env = {k: v for k, v in os.environ.items() if k.upper() in keep}
    env.update(
        GOPROXY="off",
        GOWORK="off",
        CGO_ENABLED="0",
        NO_PROXY="*",
        GOFLAGS="-mod=readonly",
    )
    with tempfile.TemporaryDirectory(prefix="partner-local-") as tmp:
        folder = Path(tmp)
        data = folder / "data"
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            port = str(sock.getsockname()[1])
        secret = secrets.token_hex(24)
        init = folder / "initial"
        init.write_text(secret + "\n", encoding="ascii")
        checked(
            [
                tools["initdb"],
                "-D",
                data,
                "-U",
                "site_qa",
                "--locale=C",
                "-E",
                "UTF8",
                "--auth=scram-sha-256",
                "--pwfile",
                init,
                "--no-sync",
            ],
            env,
            folder,
        )
        init.unlink()
        options = f"-F -h 127.0.0.1 -p {port} -c cluster_name=partner-sites-qa"
        if os.name != "nt":
            options += " -c unix_socket_directories=''"
        control = [tools["pg_ctl"], "-D", data]
        try:
            checked(
                control + ["-o", options, "-l", folder / "pg.log", "-w", "start"],
                env,
                folder,
            )
            if tools["createdb"]:
                checked(
                    [
                        tools["createdb"],
                        "-h",
                        "127.0.0.1",
                        "-p",
                        port,
                        "-U",
                        "site_qa",
                        "-w",
                        "--maintenance-db=postgres",
                        "site_qa",
                    ],
                    dict(env, PGPASSWORD=secret, PGSSLMODE="disable"),
                    folder,
                )
            else:
                import psycopg

                with psycopg.connect(
                    host="127.0.0.1",
                    port=port,
                    dbname="postgres",
                    user="site_qa",
                    password=secret,
                    sslmode="disable",
                    autocommit=True,
                ) as db:
                    db.execute("CREATE DATABASE site_qa")
            command = [
                "go",
                "test",
                "-tags",
                "unit,partnerpg",
                "-count=1",
                "-v",
                "-timeout",
                "5m",
                "-run",
                "^TestPartner",
                "./internal/" + package,
            ]
            proc = subprocess.run(
                command,
                cwd=source / "backend",
                timeout=360,
                env=dict(env, QA_SITES_PORT=port, QA_SITES_PASSWORD=secret),
                capture_output=True,
                encoding="utf-8",
                errors="replace",
            )
            report = (proc.stdout + proc.stderr).replace(secret, "<local>")
            report = re.sub(
                r"(?i)(Bearer |sk-)\S+|[\w-]{30,}(?:\.[\w-]{14,})+", "<local>", report
            )
            if (
                proc.returncode
                or "PASS: TestPartner" not in report
                or "SKIP: TestPartner" in report
            ):
                raise SystemExit(report[-3000:] + "\nIntegration tests incomplete.")
            for line in report.splitlines():
                if any(
                    n in line
                    for n in (
                        "PASS:",
                        "HTTP checks",
                        "concurrent",
                        "migrations",
                        "accounting:",
                    )
                ):
                    print(line.strip(), flush=True)
        finally:
            if (data / "postmaster.pid").is_file():
                checked(control + ["-m", "fast", "-w", "stop"], env, folder)


def main():
    p = argparse.ArgumentParser(
        description="在临时本地 PostgreSQL 上测试副站资金和路由"
    )
    p.add_argument("--source", required=True, type=Path)
    p.add_argument("--pg-bin", type=Path, help="PostgreSQL bin 目录，默认从 PATH 查找")
    args = p.parse_args()
    if hasattr(os, "geteuid") and os.geteuid() == 0:
        raise SystemExit("请用非 root 用户执行，initdb 需要普通用户。")
    source = args.source.resolve(strict=True)
    subprocess.run(
        [
            sys.executable,
            str(Path(__file__).with_name("install.py")),
            "verify",
            "--source",
            str(source),
        ],
        check=True,
    )
    names = ["initdb", "pg_ctl", "createdb"]
    tools = {
        n: shutil.which(n, path=str(args.pg_bin.resolve()) if args.pg_bin else None)
        for n in names
    }
    if not all(tools[n] for n in names[:2]) or not shutil.which("go"):
        raise SystemExit("需要 Go、initdb 和 pg_ctl。")
    if not tools["createdb"]:
        try:
            __import__("psycopg")
        except ImportError:
            raise SystemExit("需要 createdb 或 Python 的 psycopg 3。") from None
    for package in ("repository", "server"):
        run(package, source, tools)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as err:
        raise SystemExit(
            f"命令执行失败 {Path(err.cmd[0]).name}，退出码 {err.returncode}。请检查路径、权限和本地依赖。"
        ) from None
