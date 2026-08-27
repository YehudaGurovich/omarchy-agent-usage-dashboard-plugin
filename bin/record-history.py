#!/usr/bin/env python3
"""Keep one rolling year of daily token totals for the agents panel."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import stat
import tempfile
from pathlib import Path
from typing import Any


HISTORY_DAYS = 366


def read_object(path: Path) -> dict[str, Any]:
  try:
    value = json.loads(path.read_text(encoding="utf-8"))
  except (OSError, json.JSONDecodeError):
    return {}
  return value if isinstance(value, dict) else {}


def token_count(value: Any) -> int:
  try:
    return max(0, round(float(value or 0)))
  except (TypeError, ValueError):
    return 0


def valid_date(value: Any, first_day: dt.date, today: dt.date) -> str:
  try:
    day = dt.date.fromisoformat(str(value or ""))
  except ValueError:
    return ""
  return day.isoformat() if first_day <= day <= today else ""


def merge_days(
  previous: Any,
  current: Any,
  today: dt.date,
) -> list[dict[str, Any]]:
  first_day = today - dt.timedelta(days=HISTORY_DAYS - 1)
  totals: dict[str, int] = {}
  previous_rows = previous if isinstance(previous, list) else []
  current_rows = current if isinstance(current, list) else []
  for row in [*previous_rows, *current_rows]:
    if not isinstance(row, dict):
      continue
    day = valid_date(row.get("date"), first_day, today)
    if day:
      totals[day] = token_count(row.get("messageCount"))

  return [{"date": day, "messageCount": totals[day]} for day in sorted(totals)]


def write_object(path: Path, value: dict[str, Any]) -> None:
  path.parent.mkdir(parents=True, exist_ok=True)
  mode = stat.S_IMODE(path.stat().st_mode) if path.exists() else 0o600
  descriptor, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
  temporary_path = Path(temporary_name)
  try:
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
      json.dump(value, handle, separators=(",", ":"))
      handle.write("\n")
    os.chmod(temporary_path, mode)
    os.replace(temporary_path, path)
  finally:
    temporary_path.unlink(missing_ok=True)


def record_paths(usage_directory: Path, provider_ids: list[str]) -> list[Path]:
  if provider_ids:
    return [usage_directory / f"{provider_id}.json" for provider_id in provider_ids]
  return sorted(usage_directory.glob("*.json"))


def update_record(record_path: Path, history_directory: Path, today: dt.date) -> None:
  record = read_object(record_path)
  if not record:
    return

  history_path = history_directory / record_path.name
  history = read_object(history_path)
  days = merge_days(history.get("days", []), record.get("recentDays", []), today)

  record["recentDays"] = days
  record["historyStartDate"] = days[0]["date"] if days else ""
  write_object(record_path, record)
  write_object(
    history_path,
    {
      "schemaVersion": 1,
      "historyStartDate": record["historyStartDate"],
      "days": days,
    },
  )


def parse_arguments() -> argparse.Namespace:
  default_directory = Path(
    os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")
  ) / "omarchy/agents/usage"
  parser = argparse.ArgumentParser()
  parser.add_argument("provider_ids", nargs="*")
  parser.add_argument("--usage-dir", type=Path, default=default_directory)
  return parser.parse_args()


def main() -> None:
  arguments = parse_arguments()
  history_directory = arguments.usage_dir / "history"
  today = dt.date.today()
  for record_path in record_paths(arguments.usage_dir, arguments.provider_ids):
    update_record(record_path, history_directory, today)


if __name__ == "__main__":
  main()
