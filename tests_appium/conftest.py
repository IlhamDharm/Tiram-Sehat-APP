"""Pytest plugin lokal untuk otomatis meng-generate Excel QC 6-sheet setelah run Appium selesai."""
from __future__ import annotations

import os
from datetime import datetime
from pathlib import Path

import pytest

from generate_e2e_excel import DEFAULT_OUT, export_excel

# Pemetaan fungsi pytest Appium -> daftar ID Test Case pada sheet Test Case
FUNC_TO_TC_IDS: dict[str, list[str]] = {
    "test_tc01_onboarding": ["TC-001"],
    "test_tc02_login_pengelola": ["TC-002"],
    "test_tc03_beranda_dan_kelola_kumbung": ["TC-003", "TC-004"],
    "test_tc06b_scan_kamera": ["TC-005"],
    "test_tc04_transaksi": ["TC-006", "TC-007", "TC-008"],
    "test_tc05_laporan": ["TC-009", "TC-010"],
    "test_tc06_riwayat_dan_inspeksi_manual": ["TC-011"],
    "test_tc07_profil_dan_kelola_petani": ["TC-012"],
    "test_tc08_role_petani_hanya_lihat": ["TC-013"],
}

_RUN_OUTCOMES: dict[str, str] = {}


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item, call):
    outcome = yield
    rep = outcome.get_result()
    func_name = item.originalname or item.name
    if func_name not in FUNC_TO_TC_IDS:
        return

    if rep.when == "setup" and rep.failed:
        _RUN_OUTCOMES[func_name] = "Blocked"
    elif rep.when == "call":
        if rep.passed:
            _RUN_OUTCOMES[func_name] = "Pass"
        elif rep.failed:
            _RUN_OUTCOMES[func_name] = "Fail"
        elif rep.skipped:
            _RUN_OUTCOMES[func_name] = "Not Run"


def pytest_sessionfinish(session, exitstatus):
    if not _RUN_OUTCOMES:
        return

    cases = []
    for func_name, status in _RUN_OUTCOMES.items():
        for tc_id in FUNC_TO_TC_IDS.get(func_name, []):
            cases.append({
                "id": tc_id,
                "status": status,
                "note": f"tests_appium/test_tiramsehat_e2e.py::{func_name} ({status})",
            })

    device_id = os.environ.get("ANDROID_DEVICE_ID", "Android Physical Device")
    results = {
        "executed_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "device": f"Android Device ({device_id})",
        "backend": "FastAPI + Neon PostgreSQL",
        "cases": cases,
    }

    try:
        saved = export_excel(results, out_path=DEFAULT_OUT)
        print(f"\n[Auto-Excel] Laporan QC 6-sheet otomatis diperbarui: {saved}")
    except PermissionError:
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        fallback = Path(DEFAULT_OUT).with_name(f"TEST_SCENARIO_CASE_TIRAMSEHAT_SIKLUS2_{ts}.xlsx")
        saved = export_excel(results, out_path=fallback)
        print(
            f"\n[Auto-Excel] File utama sedang terbuka di Excel; "
            f"laporan otomatis disimpan ke: {saved}"
        )
