"""Pytest plugin lokal untuk otomatis memperbarui laporan Excel E2E per tool setelah run Appium selesai."""
from __future__ import annotations

import os
import time
from datetime import datetime
from pathlib import Path

import pytest

from generate_e2e_excel import APPIUM_CASES, DEFAULT_OUT, export_excel

KNOWN_APPIUM_FUNCS = {c["fungsi"] for c in APPIUM_CASES}
_RUN_RESULTS: dict[str, dict] = {}
_SESSION_START: float = 0.0


def pytest_sessionstart(session):
    global _SESSION_START
    _SESSION_START = time.monotonic()
    _RUN_RESULTS.clear()


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    outcome = yield
    rep = outcome.get_result()
    func_name = item.originalname or item.name
    if func_name not in KNOWN_APPIUM_FUNCS:
        return

    if rep.when == "setup" and rep.failed:
        _RUN_RESULTS[func_name] = {
            "status": "BLOCKED",
            "durasi": round(rep.duration, 1),
            "pesan": f"Setup gagal: {rep.longreprtext.splitlines()[-1] if rep.longreprtext else 'lihat log'}",
        }
    elif rep.when == "call":
        if rep.passed:
            _RUN_RESULTS[func_name] = {"status": "PASS", "durasi": round(rep.duration, 1)}
        elif rep.failed:
            last_line = rep.longreprtext.splitlines()[-1] if rep.longreprtext else "Gagal"
            _RUN_RESULTS[func_name] = {
                "status": "FAIL",
                "durasi": round(rep.duration, 1),
                "pesan": last_line[:220],
            }
        elif rep.skipped:
            _RUN_RESULTS[func_name] = {"status": "NOT RUN", "durasi": 0.0}


def pytest_sessionfinish(session, exitstatus):
    if not _RUN_RESULTS:
        return

    total_dur = round(time.monotonic() - _SESSION_START, 1) if _SESSION_START else None
    device_id = os.environ.get("ANDROID_DEVICE_ID", "RR8W5061CBZ")
    results = {
        "executed_at": datetime.now().strftime("%Y-%m-%d %H:%M"),
        "device": f"Android Physical Device ({device_id})",
        "appium": _RUN_RESULTS,
        "appium_total_durasi": total_dur,
    }

    try:
        saved = export_excel(results, out_path=DEFAULT_OUT)
        print(f"\n[Auto-Excel] Laporan E2E per tool otomatis diperbarui: {saved}")
    except PermissionError:
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        fallback = Path(DEFAULT_OUT).with_name(f"HASIL_TESTING_E2E_{ts}.xlsx")
        saved = export_excel(results, out_path=fallback)
        print(
            f"\n[Auto-Excel] File utama sedang terbuka di Excel; "
            f"laporan otomatis disimpan ke: {saved}"
        )
