#!/usr/bin/env python3
"""Read and consume Codex rate-limit reset credits."""

import json
import os
import select
import subprocess
import sys
import tempfile
import time
import uuid
from pathlib import Path


def rpc_request(proc, request_id, method, params=None, timeout=8):
  payload = {"id": request_id, "method": method, "params": params or {}}
  proc.stdin.write(json.dumps(payload) + "\n")
  proc.stdin.flush()
  deadline = time.time() + timeout
  while time.time() < deadline:
    ready, _, _ = select.select([proc.stdout], [], [], 0.25)
    if not ready:
      continue
    line = proc.stdout.readline()
    if not line:
      break
    try:
      message = json.loads(line)
    except Exception:
      continue
    if message.get("id") == request_id:
      return message
  raise TimeoutError(method)


def reset_credit_count(result):
  summary = result.get("rateLimitResetCredits") if isinstance(result, dict) else None
  if not isinstance(summary, dict):
    return None
  count = summary.get("availableCount")
  if isinstance(count, bool) or not isinstance(count, int) or count < 0:
    return None
  return count


def earliest_reset_credit(result, now=None):
  summary = result.get("rateLimitResetCredits") if isinstance(result, dict) else None
  credits = summary.get("credits") if isinstance(summary, dict) else None
  if not isinstance(credits, list):
    return None

  current = int(time.time() if now is None else now)
  available = []
  for credit in credits:
    if not isinstance(credit, dict) or credit.get("status") != "available":
      continue
    credit_id = credit.get("id")
    if not isinstance(credit_id, str) or not credit_id:
      continue
    expires_at = credit.get("expiresAt")
    if isinstance(expires_at, bool) or (expires_at is not None and not isinstance(expires_at, int)):
      continue
    if expires_at is not None and expires_at < current:
      continue
    granted_at = credit.get("grantedAt")
    if isinstance(granted_at, bool) or not isinstance(granted_at, int):
      granted_at = 0
    available.append((expires_at is None, expires_at or 0, granted_at, credit_id, credit))

  if not available:
    return None
  available.sort(key=lambda item: item[:4])
  return available[0][4]


def reset_credit_info(result, now=None):
  count = reset_credit_count(result)
  if count is None:
    return None
  credit = earliest_reset_credit(result, now)
  return {
    "availableCount": count,
    "creditId": credit.get("id") if credit else None,
    "expiresAt": credit.get("expiresAt") if credit else None,
  }


def start_app_server():
  return subprocess.Popen(
    ["codex", "-s", "read-only", "-a", "never", "app-server"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.DEVNULL,
    text=True,
  )


def initialize_app_server(proc):
  rpc_request(proc, 1, "initialize", {
    "clientInfo": {"name": "omarchy-agent-usage", "version": "1"},
  })
  proc.stdin.write(json.dumps({"method": "initialized", "params": {}}) + "\n")
  proc.stdin.flush()


def read_reset_credit_info(proc, request_id):
  response = rpc_request(proc, request_id, "account/rateLimits/read", timeout=4)
  return reset_credit_info(response.get("result") or {})


def stop_app_server(proc):
  try:
    proc.terminate()
    proc.wait(timeout=1)
  except Exception:
    proc.kill()


def fetch_reset_credit_info():
  proc = start_app_server()
  try:
    initialize_app_server(proc)
    return read_reset_credit_info(proc, 2)
  finally:
    stop_app_server(proc)


def fetch_reset_credit_count():
  info = fetch_reset_credit_info()
  return info.get("availableCount") if info else None


def consume_reset_credit():
  proc = start_app_server()
  try:
    initialize_app_server(proc)
    info = read_reset_credit_info(proc, 2)
    if info is None:
      raise ValueError("reset credit details unavailable")
    if info["availableCount"] < 1:
      return "noCredit", info
    if not info["creditId"]:
      return "creditDetailsUnavailable", info

    response = rpc_request(proc, 3, "account/rateLimitResetCredit/consume", {
      "idempotencyKey": str(uuid.uuid4()),
      "creditId": info["creditId"],
    })
    outcome = (response.get("result") or {}).get("outcome")
    if outcome not in {"reset", "nothingToReset", "noCredit", "alreadyRedeemed"}:
      raise ValueError("invalid reset outcome")
    return outcome, read_reset_credit_info(proc, 4)
  finally:
    stop_app_server(proc)


def update_record(path, info):
  record = json.loads(path.read_text())
  if not isinstance(record, dict):
    raise ValueError("Codex usage record is not an object")

  record.pop("resetCreditsAvailable", None)
  record.pop("resetCreditSelectable", None)
  record.pop("resetCreditExpiresAt", None)
  if info is not None:
    record["resetCreditsAvailable"] = info["availableCount"]
    record["resetCreditSelectable"] = bool(info.get("creditId"))
    if info.get("expiresAt") is not None:
      record["resetCreditExpiresAt"] = info["expiresAt"]

  descriptor, temp_name = tempfile.mkstemp(prefix=".codex-reset-", dir=path.parent)
  try:
    with os.fdopen(descriptor, "w") as handle:
      json.dump(record, handle, separators=(",", ":"))
      handle.write("\n")
    os.replace(temp_name, path)
  except Exception:
    try:
      os.unlink(temp_name)
    except OSError:
      pass
    raise


def main():
  if len(sys.argv) == 2:
    path = Path(sys.argv[1])
    update_record(path, fetch_reset_credit_info())
    return
  if len(sys.argv) == 3 and sys.argv[1] == "--consume":
    path = Path(sys.argv[2])
    outcome, info = consume_reset_credit()
    update_record(path, info)
    print(outcome)
    return
  raise SystemExit("usage: codex-reset-credits.py [--consume] <codex-record.json>")


if __name__ == "__main__":
  main()
