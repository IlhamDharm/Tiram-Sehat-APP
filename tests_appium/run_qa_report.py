"""Automated QA test runner & report generator (Excel + HTML) for TiramSehat.

Runs selected test suites (Backend, Flutter Unit/Widget, Espresso, Flutter
integration_test, Appium), parses their machine-readable XML/JSON results,
maps execution outcomes to Test Cases in
`docs/TEST_SCENARIO_TEST_CASE_TIRAMSEHAT.xlsx`, updates `docs/HASIL_TESTING_E2E.xlsx`,
and generates `docs/Laporan_QA_TiramSehat.html`.

Usage examples:
  python tests_appium/run_qa_report.py --unit --backend
  python tests_appium/run_qa_report.py --all --device RR8W5061CBZ
  python tests_appium/run_qa_report.py --from-existing
"""
from __future__ import annotations

import argparse
import html
import json
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Any

from openpyxl import load_workbook
from openpyxl.styles import PatternFill

ROOT_DIR = Path(__file__).resolve().parent.parent
REPORTS_DIR = ROOT_DIR / "build" / "qa_reports"
TS_TC_XLSX = ROOT_DIR / "docs" / "TEST_SCENARIO_TEST_CASE_TIRAMSEHAT.xlsx"
HTML_OUT = ROOT_DIR / "docs" / "Laporan_QA_TiramSehat.html"

if str(Path(__file__).resolve().parent) not in sys.path:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_e2e_excel import export_excel  # noqa: E402

ALERT_FILL = PatternFill("solid", fgColor="FF7C80")
CLEAR_FILL = PatternFill("solid", fgColor="FFF9E5")


@dataclass
class ExecutedTest:
    category: str  # API | Unit & Widget | Espresso | Flutter integration_test | Appium
    suite: str
    name: str
    status: str  # PASS | FAIL | BLOCKED | SKIPPED
    duration_s: float = 0.0
    message: str = ""


# Mapping: TC-xxx -> list of (category, substring matched case-insensitively against suite/name)
TC_MATCHERS: dict[str, list[tuple[str, str]]] = {
    "TC-001": [
        ("Unit & Widget", "onboarding_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc01_onboarding"),
    ],
    "TC-002": [
        ("Unit & Widget", "onboarding_screen_test.dart"),
    ],
    "TC-003": [
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc02_login_pengelola"),
    ],
    "TC-004": [
        ("Unit & Widget", "login_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc02_login_pengelola"),
    ],
    "TC-005": [
        ("API", "test_auth_deps"),
        ("Unit & Widget", "login_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc02_login_pengelola"),
    ],
    "TC-006": [
        ("Unit & Widget", "role_kumbung_test.dart"),
        ("Appium", "test_tc08_role_petani_hanya_lihat"),
    ],
    "TC-008": [
        ("Unit & Widget", "login_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc02_login_pengelola"),
    ],
    "TC-009": [
        ("Appium", "test_tc07_profil_dan_kelola_petani"),
    ],
    "TC-010": [
        ("API", "test_auth_deps"),
        ("API", "test_role_kumbung"),
        ("Unit & Widget", "role_kumbung_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc08_role_petani_hanya_lihat"),
    ],
    "TC-011": [
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc03_beranda_dan_kelola_kumbung"),
    ],
    "TC-012": [
        ("API", "test_home_cycle"),
        ("Unit & Widget", "home_baglog_cycle_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc03_beranda_dan_kelola_kumbung"),
    ],
    "TC-013": [
        ("API", "test_home_cycle"),
        ("Unit & Widget", "home_baglog_cycle_test.dart"),
    ],
    "TC-014": [
        ("Unit & Widget", "role_kumbung_test.dart"),
        ("Unit & Widget", "active_kumbung_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc03_beranda_dan_kelola_kumbung"),
    ],
    "TC-015": [
        ("API", "test_role_kumbung"),
        ("Appium", "test_tc03_beranda_dan_kelola_kumbung"),
    ],
    "TC-016": [
        ("API", "test_role_kumbung"),
        ("Appium", "test_tc07_profil_dan_kelola_petani"),
    ],
    "TC-017": [
        ("Unit & Widget", "feature_tour_test.dart"),
    ],
    "TC-018": [
        ("Unit & Widget", "scan_screen_test.dart"),
        ("Appium", "test_tc06b_scan_kamera"),
    ],
    "TC-020": [
        ("Unit & Widget", "on_device_classifier_test.dart"),
        ("API", "test_tflite_inference"),
    ],
    "TC-021": [
        ("Unit & Widget", "unified_tflite_dual_gate_test.dart"),
        ("API", "test_tflite_inference"),
    ],
    "TC-022": [
        ("Unit & Widget", "scan_result_sheet_test.dart"),
        ("Unit & Widget", "scan_classifier_test.dart"),
    ],
    "TC-023": [
        ("Unit & Widget", "scan_result_sheet_test.dart"),
        ("Unit & Widget", "on_device_classifier_test.dart"),
    ],
    "TC-024": [
        ("Unit & Widget", "baglog_location_test.dart"),
    ],
    "TC-025": [
        ("Unit & Widget", "baglog_location_test.dart"),
        ("Unit & Widget", "scan_api_service_test.dart"),
        ("API", "test_scans_migration"),
    ],
    "TC-027": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc04_transaksi"),
    ],
    "TC-028": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
    ],
    "TC-029": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc04_transaksi"),
    ],
    "TC-030": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
    ],
    "TC-031": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc04_transaksi"),
    ],
    "TC-032": [
        ("Unit & Widget", "harvest_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc04_transaksi"),
    ],
    "TC-033": [
        ("API", "test_harvests"),
        ("Unit & Widget", "harvest_screen_test.dart"),
    ],
    "TC-034": [
        ("Unit & Widget", "role_kumbung_test.dart"),
        ("Appium", "test_tc08_role_petani_hanya_lihat"),
    ],
    "TC-035": [
        ("Unit & Widget", "history_screen_test.dart"),
        ("Unit & Widget", "history_controller_test.dart"),
        ("Appium", "test_tc06_riwayat_dan_inspeksi_manual"),
    ],
    "TC-036": [
        ("Unit & Widget", "history_screen_test.dart"),
    ],
    "TC-037": [
        ("Unit & Widget", "history_screen_test.dart"),
        ("Unit & Widget", "history_controller_test.dart"),
    ],
    "TC-039": [
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc06_riwayat_dan_inspeksi_manual"),
    ],
    "TC-040": [
        ("Unit & Widget", "report_screen_test.dart"),
        ("Unit & Widget", "harvest_report_integration_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc05_laporan"),
    ],
    "TC-041": [
        ("Unit & Widget", "report_screen_test.dart"),
        ("Flutter integration_test", "E2E Alur Lengkap"),
        ("Appium", "test_tc05_laporan"),
        ("Appium", "test_tc08_role_petani_hanya_lihat"),
    ],
    "TC-042": [
        ("Espresso", "NativeEspressoSmokeTest"),
    ],
    "TC-043": [
        ("Flutter integration_test", "E2E Alur Lengkap"),
    ],
    "TC-044": [
        ("API", "test_"),
    ],
}


def _run_cmd(cmd: list[str], cwd: Path = ROOT_DIR, env: dict[str, str] | None = None) -> int:
    resolved = shutil.which(cmd[0]) or cmd[0]
    full_cmd = [resolved, *cmd[1:]]
    print(f"\n>>> Running: {' '.join(full_cmd)} (cwd={cwd})")
    proc = subprocess.run(full_cmd, cwd=str(cwd), env=env)
    return proc.returncode


def run_flutter_unit() -> None:
    out_json = REPORTS_DIR / "flutter_unit.json"
    _run_cmd(["flutter", "test", f"--file-reporter=json:{out_json}"])


def _ensure_adb_reverse(device_id: str | None) -> None:
    adb = shutil.which("adb")
    if not adb:
        local_adb = Path(os.environ.get("LOCALAPPDATA", "")) / "Android" / "Sdk" / "platform-tools" / "adb.exe"
        if local_adb.exists():
            adb = str(local_adb)
    if not adb:
        return
    cmd = [adb]
    if device_id:
        cmd.extend(["-s", device_id])
    cmd.extend(["reverse", "tcp:8000", "tcp:8000"])
    subprocess.run(cmd, capture_output=True)


def run_flutter_integration(device_id: str | None) -> None:
    out_json = REPORTS_DIR / "flutter_integration.json"
    blocked_xml = REPORTS_DIR / "flutter_integration_blocked.xml"
    if blocked_xml.exists():
        blocked_xml.unlink()
    _ensure_adb_reverse(device_id)
    cmd = [
        "flutter",
        "test",
        "integration_test/app_e2e_test.dart",
        f"--file-reporter=json:{out_json}",
    ]
    if device_id:
        cmd.extend(["-d", device_id])
    rc = _run_cmd(cmd)
    if rc != 0 and not out_json.exists():
        _write_blocked_junit(
            blocked_xml,
            suite="Flutter integration_test",
            name="integration_test/app_e2e_test.dart",
            message=f"flutter test integration_test gagal dijalankan (exit code {rc}). Pastikan perangkat terhubung.",
        )


def run_backend_tests() -> None:
    out_xml = REPORTS_DIR / "backend_tests.xml"
    venv_py = ROOT_DIR / "backend" / "venv" / "Scripts" / "python.exe"
    py_exe = str(venv_py if venv_py.exists() else Path(sys.executable))

    has_pytest = subprocess.run(
        [py_exe, "-c", "import pytest"], capture_output=True
    ).returncode == 0
    if has_pytest:
        _run_cmd(
            [py_exe, "-m", "pytest", "tests", "-v", f"--junitxml={out_xml}"],
            cwd=ROOT_DIR / "backend",
        )
        return

    # Fallback: run unittest in backend/venv and emit JUnit XML directly
    helper = (
        "import time, unittest, xml.etree.ElementTree as ET\n"
        "loader = unittest.TestLoader()\n"
        "suite = loader.discover('tests')\n"
        "results = []\n"
        "class R(unittest.TextTestResult):\n"
        "    def startTest(self, test):\n"
        "        self._t0 = time.time()\n"
        "        super().startTest(test)\n"
        "    def addSuccess(self, test):\n"
        "        results.append((test.id(), 'PASS', time.time() - self._t0, ''))\n"
        "        super().addSuccess(test)\n"
        "    def addFailure(self, test, err):\n"
        "        results.append((test.id(), 'FAIL', time.time() - self._t0, self._exc_info_to_string(err, test)))\n"
        "        super().addFailure(test, err)\n"
        "    def addError(self, test, err):\n"
        "        results.append((test.id(), 'FAIL', time.time() - self._t0, self._exc_info_to_string(err, test)))\n"
        "        super().addError(test, err)\n"
        "    def addSkip(self, test, reason):\n"
        "        results.append((test.id(), 'SKIPPED', time.time() - self._t0, reason))\n"
        "        super().addSkip(test, reason)\n"
        "runner = unittest.TextTestRunner(resultclass=R, verbosity=1)\n"
        "runner.run(suite)\n"
        "ts = ET.Element('testsuite', name='backend_tests', tests=str(len(results)))\n"
        "for tid, st, dur, msg in results:\n"
        "    cls, _, name = tid.rpartition('.')\n"
        "    tc = ET.SubElement(ts, 'testcase', classname=cls, name=name, time=f'{dur:.3f}')\n"
        "    if st == 'FAIL':\n"
        "        ET.SubElement(tc, 'failure', message=msg.splitlines()[-1] if msg else 'Failed').text = msg\n"
        "    elif st == 'SKIPPED':\n"
        "        ET.SubElement(tc, 'skipped', message=msg)\n"
        f"ET.ElementTree(ts).write(r'{out_xml}', encoding='utf-8', xml_declaration=True)\n"
    )
    _run_cmd([py_exe, "-c", helper], cwd=ROOT_DIR / "backend")


def run_espresso() -> None:
    blocked_xml = REPORTS_DIR / "espresso_blocked.xml"
    if blocked_xml.exists():
        blocked_xml.unlink()
    gradlew = ROOT_DIR / "android" / ("gradlew.bat" if os.name == "nt" else "gradlew")
    rc = _run_cmd(
        [
            str(gradlew),
            ":app:connectedDebugAndroidTest",
            "-Pandroid.testInstrumentationRunnerArguments.class=com.example.tiram_sehat.NativeEspressoSmokeTest",
        ],
        cwd=ROOT_DIR / "android",
    )
    if rc != 0 and not list((ROOT_DIR / "build").rglob("TEST-*.xml")) and not list((ROOT_DIR / "android").rglob("TEST-*.xml")):
        _write_blocked_junit(
            blocked_xml,
            suite="NativeEspressoSmokeTest",
            name="mainActivity_launchesAndDisplaysFlutterContent",
            message=f"Gradle connectedDebugAndroidTest gagal (exit code {rc}).",
        )


def run_appium(device_id: str | None) -> None:
    out_xml = REPORTS_DIR / "appium_results.xml"
    blocked_xml = REPORTS_DIR / "appium_blocked.xml"
    if blocked_xml.exists():
        blocked_xml.unlink()

    _ensure_adb_reverse(device_id)

    # Pastikan APK debug normal (entrypoint lib/main.dart) dibangun ulang
    # karena `flutter test integration_test/...` menimpa app-debug.apk.
    build_rc = _run_cmd(["flutter", "build", "apk", "--debug"])
    if build_rc != 0:
        _write_blocked_junit(
            blocked_xml,
            suite="tests_appium.test_tiramsehat_e2e",
            name="build_debug_apk",
            message=f"flutter build apk --debug gagal (exit code {build_rc}).",
        )
        return

    env = os.environ.copy()
    if device_id:
        env["ANDROID_DEVICE_ID"] = device_id
    rc = _run_cmd(
        [
            sys.executable,
            "-m",
            "pytest",
            "tests_appium/test_tiramsehat_e2e.py",
            "-v",
            f"--junitxml={out_xml}",
        ],
        env=env,
    )
    if rc != 0 and not out_xml.exists():
        _write_blocked_junit(
            blocked_xml,
            suite="tests_appium.test_tiramsehat_e2e",
            name="appium_session",
            message=f"Pytest Appium gagal sebelum menghasilkan XML (exit code {rc}). Pastikan Appium server aktif.",
        )


def _write_blocked_junit(path: Path, suite: str, name: str, message: str) -> None:
    ts = ET.Element("testsuite", name=suite, tests="1")
    tc = ET.SubElement(ts, "testcase", classname=suite, name=name, time="0")
    ET.SubElement(tc, "error", message=message, type="BLOCKED").text = message
    ET.ElementTree(ts).write(path, encoding="utf-8", xml_declaration=True)


def parse_junit_xml(path: Path, category: str) -> list[ExecutedTest]:
    items: list[ExecutedTest] = []
    tree = ET.parse(path)
    root = tree.getroot()
    testcases = root.findall(".//testcase")
    for tc in testcases:
        cls = tc.attrib.get("classname", "")
        name = tc.attrib.get("name", "")
        dur = float(tc.attrib.get("time", "0") or 0)
        failure = tc.find("failure")
        error = tc.find("error")
        skipped = tc.find("skipped")
        if error is not None and error.attrib.get("type") == "BLOCKED":
            status = "BLOCKED"
            msg = error.attrib.get("message", "") or (error.text or "")
        elif failure is not None or error is not None:
            node = failure if failure is not None else error
            status = "FAIL"
            msg = node.attrib.get("message", "") or (node.text or "")
        elif skipped is not None:
            status = "SKIPPED"
            msg = skipped.attrib.get("message", "") or (skipped.text or "")
        else:
            status = "PASS"
            msg = ""
        items.append(
            ExecutedTest(
                category=category,
                suite=cls,
                name=name,
                status=status,
                duration_s=dur,
                message=msg.strip(),
            )
        )
    return items


def parse_flutter_json(path: Path, category: str) -> list[ExecutedTest]:
    suites: dict[int, str] = {}
    tests: dict[int, dict[str, Any]] = {}
    errors: dict[int, str] = {}
    items: list[ExecutedTest] = []

    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            ev = json.loads(line)
        except json.JSONDecodeError:
            continue
        ev_type = ev.get("type")
        if ev_type == "suite":
            s = ev["suite"]
            suites[s["id"]] = s.get("path", "")
        elif ev_type == "testStart":
            t = ev["test"]
            tests[t["id"]] = t
        elif ev_type == "error":
            tid = ev.get("testID")
            if tid is not None:
                errors[tid] = (errors.get(tid, "") + "\n" + ev.get("error", "")).strip()
        elif ev_type == "testDone":
            if ev.get("hidden"):
                continue
            tid = ev.get("testID")
            t_meta = tests.get(tid, {})
            suite_path = suites.get(t_meta.get("suiteID"), "")
            res = ev.get("result", "")
            if ev.get("skipped"):
                status = "SKIPPED"
            elif res == "success":
                status = "PASS"
            else:
                status = "FAIL"
            start_t = t_meta.get("time", ev.get("time", 0))
            dur = max(0.0, (ev.get("time", 0) - start_t) / 1000.0) if isinstance(start_t, (int, float)) else 0.0
            items.append(
                ExecutedTest(
                    category=category,
                    suite=Path(suite_path).name if suite_path else "",
                    name=t_meta.get("name", f"test-{tid}"),
                    status=status,
                    duration_s=dur,
                    message=errors.get(tid, ""),
                )
            )
    return items


def collect_executed_tests() -> list[ExecutedTest]:
    executed: list[ExecutedTest] = []

    backend_xml = REPORTS_DIR / "backend_tests.xml"
    if backend_xml.exists():
        executed.extend(parse_junit_xml(backend_xml, "API"))

    unit_json = REPORTS_DIR / "flutter_unit.json"
    if unit_json.exists():
        executed.extend(parse_flutter_json(unit_json, "Unit & Widget"))

    int_json = REPORTS_DIR / "flutter_integration.json"
    if int_json.exists():
        executed.extend(parse_flutter_json(int_json, "Flutter integration_test"))
    int_blocked = REPORTS_DIR / "flutter_integration_blocked.xml"
    if int_blocked.exists() and not int_json.exists():
        executed.extend(parse_junit_xml(int_blocked, "Flutter integration_test"))

    appium_xml = REPORTS_DIR / "appium_results.xml"
    if appium_xml.exists():
        executed.extend(parse_junit_xml(appium_xml, "Appium"))
    appium_blocked = REPORTS_DIR / "appium_blocked.xml"
    if appium_blocked.exists() and not appium_xml.exists():
        executed.extend(parse_junit_xml(appium_blocked, "Appium"))

    # Collect Espresso JUnit XML from Gradle outputs
    espresso_xmls = list((ROOT_DIR / "build").rglob("TEST-*.xml")) + list(
        (ROOT_DIR / "android").rglob("TEST-*.xml")
    )
    seen_xml = set()
    for p in espresso_xmls:
        if p.resolve() not in seen_xml:
            seen_xml.add(p.resolve())
            executed.extend(parse_junit_xml(p, "Espresso"))
    esp_blocked = REPORTS_DIR / "espresso_blocked.xml"
    if esp_blocked.exists() and not espresso_xmls:
        executed.extend(parse_junit_xml(esp_blocked, "Espresso"))

    return executed


def map_tests_to_tc(
    tc_id: str, executed: list[ExecutedTest]
) -> list[ExecutedTest]:
    matchers = TC_MATCHERS.get(tc_id, [])
    if not matchers:
        return []
    matched: list[ExecutedTest] = []
    for ex in executed:
        hay = f"{ex.suite} {ex.name}".lower()
        for cat, needle in matchers:
            if ex.category == cat and needle.lower() in hay:
                matched.append(ex)
                break
    return matched


def update_ts_tc_workbook(
    executed: list[ExecutedTest], build_label: str, env_label: str
) -> list[dict[str, str]]:
    wb = load_workbook(TS_TC_XLSX)
    ws_info = wb["Info Proyek"]
    today_str = datetime.now().strftime("%d/%m/%Y")
    ws_info["B5"] = build_label
    ws_info["B7"] = env_label
    ws_info["B9"] = today_str

    ws_tc = wb["Test Case"]
    tc_rows_summary: list[dict[str, str]] = []

    for row in ws_tc.iter_rows(min_row=5):
        tc_id = row[0].value
        if not tc_id:
            continue
        tc_id = str(tc_id).strip()
        matched = map_tests_to_tc(tc_id, executed)

        if matched:
            statuses = {m.status for m in matched}
            if "FAIL" in statuses:
                final_status = "Fail"
                failed_items = [m for m in matched if m.status == "FAIL"]
                first_err = next((m.message.splitlines()[0] for m in failed_items if m.message), "Assertion gagal")
                actual = f"{len(failed_items)}/{len(matched)} test otomatis GAGAL: {first_err[:220]}"
                if not row[13].value:
                    row[13].value = "Major"
                if not row[14].value:
                    row[14].value = f"DEF-{tc_id}"
                row[13].fill = CLEAR_FILL
                row[14].fill = CLEAR_FILL
            elif "BLOCKED" in statuses and "PASS" not in statuses:
                final_status = "Blocked"
                actual = matched[0].message[:220] or "Eksekusi runner terblokir"
            elif "PASS" in statuses:
                final_status = "Pass"
                tools_used = ", ".join(sorted({m.category for m in matched if m.status == "PASS"}))
                actual = f"Lulus otomatis ({len([m for m in matched if m.status == 'PASS'])}/{len(matched)} check) via {tools_used}"
                row[13].value = ""
                row[14].value = ""
                row[13].fill = CLEAR_FILL
                row[14].fill = CLEAR_FILL
            else:
                final_status = "Not Run"
                actual = row[11].value or ""

            row[11].value = actual
            row[12].value = final_status
            row[15].value = today_str
            row[16].value = build_label
            if row[12].value == "Fail" and (not row[13].value or not row[14].value):
                row[13].fill = ALERT_FILL
                row[14].fill = ALERT_FILL
        else:
            final_status = str(row[12].value or "Not Run")
            actual = str(row[11].value or "")

        tc_rows_summary.append(
            {
                "id": tc_id,
                "ts_id": str(row[1].value or ""),
                "title": str(row[3].value or ""),
                "priority": str(row[6].value or ""),
                "status": final_status,
                "actual": actual,
                "defect": str(row[14].value or ""),
                "evidence": str(row[17].value or ""),
            }
        )

    wb.save(TS_TC_XLSX)
    return tc_rows_summary


def update_e2e_summary_xlsx(executed: list[ExecutedTest], device_id: str) -> None:
    e2e_categories = {"Espresso", "Appium", "Flutter integration_test"}
    e2e_items = [e for e in executed if e.category in e2e_categories]
    if not e2e_items:
        return

    cases = []
    bugs = []
    for idx, ex in enumerate(e2e_items, start=1):
        cases.append(
            {
                "id": f"E2E-{idx:02d}",
                "tool": ex.category,
                "module": ex.suite or "-",
                "scenario": ex.name,
                "status": "BLOCKED" if ex.status == "BLOCKED" else ("FAIL" if ex.status == "FAIL" else "PASS"),
                "duration_s": round(ex.duration_s, 2),
                "note": ex.message[:300] if ex.message else "Lulus otomatis",
            }
        )
        if ex.status == "FAIL":
            bugs.append(
                {
                    "id": f"BUG-E2E-{len(bugs)+1:02d}",
                    "date": datetime.now().strftime("%Y-%m-%d"),
                    "feature": ex.suite or ex.name,
                    "severity": "Major",
                    "tool": ex.category,
                    "summary": (ex.message.splitlines()[0] if ex.message else ex.name)[:200],
                    "status": "Open",
                }
            )

    payload = {
        "executed_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "device": device_id or "Connected Android Device",
        "backend": "Local FastAPI / Neon PostgreSQL",
        "cases": cases,
        "bugs": bugs,
    }
    export_excel(payload)


def generate_html_report(
    tc_rows: list[dict[str, str]],
    executed: list[ExecutedTest],
    env_label: str,
    build_label: str,
) -> Path:
    now_iso = datetime.now().astimezone().isoformat(timespec="seconds")
    total_tc = len(tc_rows)
    tc_pass = sum(1 for r in tc_rows if r["status"] == "Pass")
    tc_fail = sum(1 for r in tc_rows if r["status"] == "Fail")
    tc_blocked = sum(1 for r in tc_rows if r["status"] == "Blocked")
    tc_not_run = sum(1 for r in tc_rows if r["status"] not in ("Pass", "Fail", "Blocked"))
    exec_tc = tc_pass + tc_fail
    pass_rate_exec = f"{(tc_pass / exec_tc * 100):.1f}%" if exec_tc else "0.0%"
    pass_rate_total = f"{(tc_pass / total_tc * 100):.1f}%" if total_tc else "0.0%"

    auto_counts = {
        "PASS": sum(1 for e in executed if e.status == "PASS"),
        "FAIL": sum(1 for e in executed if e.status == "FAIL"),
        "BLOCKED": sum(1 for e in executed if e.status == "BLOCKED"),
        "SKIPPED": sum(1 for e in executed if e.status == "SKIPPED"),
    }

    categories = ["API", "Unit & Widget", "Espresso", "Flutter integration_test", "Appium"]
    cat_rows_html = []
    for cat in categories:
        c_items = [e for e in executed if e.category == cat]
        p = sum(1 for e in c_items if e.status == "PASS")
        f = sum(1 for e in c_items if e.status == "FAIL")
        b = sum(1 for e in c_items if e.status == "BLOCKED")
        s = sum(1 for e in c_items if e.status == "SKIPPED")
        cat_rows_html.append(
            f"<tr><td><strong>{html.escape(cat)}</strong></td><td>{p}</td><td>{f}</td><td>{b}</td><td>{s}</td></tr>"
        )

    failed_auto = [e for e in executed if e.status in ("FAIL", "BLOCKED")]
    defect_rows = []
    for idx, f in enumerate(failed_auto, start=1):
        err_line = html.escape((f.message.splitlines()[0] if f.message else "-")[:180])
        defect_rows.append(
            f"<tr><td>DEF-AUTO-{idx:02d}</td><td>{html.escape(f.category)}</td><td>{html.escape(f.suite)} :: {html.escape(f.name)}</td><td>{html.escape(f.status)} — {err_line}</td></tr>"
        )
    if not defect_rows:
        defect_rows.append('<tr><td colspan="4" class="muted">Belum ada defect / kegagalan otomatis terdaftar.</td></tr>')

    tc_table_rows = []
    for r in tc_rows:
        badge_cls = r["status"].lower().replace(" ", "-")
        tc_table_rows.append(
            f'<tr data-status="{html.escape(r["status"])}">'
            f'<td><strong>{html.escape(r["id"])}</strong></td>'
            f'<td>{html.escape(r["ts_id"])}</td>'
            f'<td>{html.escape(r["title"])}</td>'
            f'<td><span class="badge {badge_cls}">{html.escape(r["status"])}</span></td>'
            f'<td>{html.escape(r["actual"] or "-")}</td>'
            f'<td>{html.escape(r["evidence"])}</td>'
            f"</tr>"
        )

    doc = f"""<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Laporan QA TiramSehat</title>
  <style>
    body {{ font-family: 'Segoe UI', system-ui, sans-serif; margin: 0; background: #f3f6f4; color: #1f2937; }}
    .wrap {{ max-width: 1200px; margin: 24px auto; padding: 0 20px 40px; }}
    h1 {{ margin: 0 0 4px; color: #0f5e1b; font-size: 26px; }}
    .meta {{ color: #6b7280; font-size: 13px; margin-bottom: 16px; }}
    .bar {{ height: 6px; background: #e5e7eb; border-radius: 999px; overflow: hidden; margin-bottom: 16px; }}
    .bar > div {{ height: 100%; background: #16a34a; width: {pass_rate_total}; }}
    .cards {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(145px, 1fr)); gap: 12px; margin-bottom: 12px; }}
    .card {{ background: #fff; border: 1px solid #e5e7eb; border-radius: 10px; padding: 14px; text-align: center; }}
    .card .num {{ font-size: 26px; font-weight: 700; }}
    .card .lbl {{ font-size: 12px; color: #6b7280; margin-top: 4px; }}
    .pass {{ color: #15803d; }} .fail {{ color: #b91c1c; }} .blocked {{ color: #b45309; }} .muted {{ color: #6b7280; }}
    .note {{ font-size: 13px; color: #374151; margin: 10px 0 20px; background: #fff; padding: 10px 14px; border-radius: 8px; border: 1px solid #e5e7eb; }}
    h2 {{ font-size: 17px; margin: 22px 0 10px; color: #111827; }}
    table {{ width: 100%; border-collapse: collapse; background: #fff; border-radius: 10px; overflow: hidden; border: 1px solid #e5e7eb; font-size: 13px; }}
    th {{ background: #1f3864; color: #fff; text-align: left; padding: 10px 12px; font-weight: 600; }}
    td {{ padding: 9px 12px; border-top: 1px solid #e5e7eb; vertical-align: top; }}
    .badge {{ padding: 3px 9px; border-radius: 999px; font-weight: 700; font-size: 11px; display: inline-block; }}
    .badge.pass {{ background: #dcfce7; color: #166534; }}
    .badge.fail {{ background: #fee2e2; color: #991b1b; }}
    .badge.blocked {{ background: #fef3c7; color: #92400e; }}
    .badge.not-run {{ background: #f3f4f6; color: #4b5563; }}
    .filters {{ display: flex; gap: 8px; margin-bottom: 10px; flex-wrap: wrap; }}
    .filters button {{ border: 1px solid #d1d5db; background: #fff; padding: 6px 12px; border-radius: 8px; cursor: pointer; font-weight: 600; font-size: 12px; }}
    .filters button.active {{ background: #0f5e1b; color: #fff; border-color: #0f5e1b; }}
  </style>
</head>
<body>
  <div class="wrap">
    <h1>Laporan QA TiramSehat</h1>
    <div class="meta">Dibuat {html.escape(now_iso)} · Lingkungan: {html.escape(env_label)} · Build: {html.escape(build_label)} · Test Case sumber: {total_tc}</div>
    <div class="bar"><div></div></div>
    <div class="cards">
      <div class="card"><div class="num pass">{tc_pass}</div><div class="lbl">Passed</div></div>
      <div class="card"><div class="num fail">{tc_fail}</div><div class="lbl">Failed</div></div>
      <div class="card"><div class="num blocked">{tc_blocked}</div><div class="lbl">Blocked</div></div>
      <div class="card"><div class="num muted">{tc_not_run}</div><div class="lbl">Not Run</div></div>
      <div class="card"><div class="num">{pass_rate_exec}</div><div class="lbl">Pass rate (dieksekusi)</div></div>
      <div class="card"><div class="num">{pass_rate_total}</div><div class="lbl">Pass rate (dari total)</div></div>
    </div>
    <div class="note">Eksekusi tes otomatis: <strong>{len(executed)}</strong> — {html.escape(json.dumps(auto_counts))}</div>

    <h2>Hasil menurut jenis pengujian (jumlah eksekusi tes)</h2>
    <table>
      <thead><tr><th>Jenis</th><th>PASS</th><th>FAIL</th><th>BLOCKED</th><th>SKIPPED</th></tr></thead>
      <tbody>{''.join(cat_rows_html)}</tbody>
    </table>

    <h2>Defect / Kegagalan Otomatis</h2>
    <table>
      <thead><tr><th>Defect ID</th><th>Jenis</th><th>Nama Test</th><th>Detail Error</th></tr></thead>
      <tbody>{''.join(defect_rows)}</tbody>
    </table>

    <h2>Cakupan Test Case Excel ({total_tc} TC)</h2>
    <div class="filters">
      <button class="active" onclick="filterTc('ALL', this)">Semua ({total_tc})</button>
      <button onclick="filterTc('Pass', this)">Pass ({tc_pass})</button>
      <button onclick="filterTc('Fail', this)">Fail ({tc_fail})</button>
      <button onclick="filterTc('Blocked', this)">Blocked ({tc_blocked})</button>
      <button onclick="filterTc('Not Run', this)">Not Run ({tc_not_run})</button>
    </div>
    <table id="tc-table">
      <thead><tr><th>ID TC</th><th>Skenario</th><th>Judul Test Case</th><th>Status</th><th>Actual Result</th><th>Bukti / Target Tool</th></tr></thead>
      <tbody>{''.join(tc_table_rows)}</tbody>
    </table>
  </div>
  <script>
    function filterTc(status, btn) {{
      document.querySelectorAll('.filters button').forEach(b => b.classList.remove('active'));
      btn.classList.add('active');
      document.querySelectorAll('#tc-table tbody tr').forEach(tr => {{
        tr.style.display = (status === 'ALL' || tr.dataset.status === status) ? '' : 'none';
      }});
    }}
  </script>
</body>
</html>"""

    HTML_OUT.parent.mkdir(parents=True, exist_ok=True)
    HTML_OUT.write_text(doc, encoding="utf-8")
    return HTML_OUT


def main() -> None:
    parser = argparse.ArgumentParser(description="Run TiramSehat tests and update Excel + HTML QA report.")
    parser.add_argument("--unit", action="store_true", help="Jalankan flutter test (unit & widget)")
    parser.add_argument("--backend", action="store_true", help="Jalankan backend/tests")
    parser.add_argument("--espresso", action="store_true", help="Jalankan Espresso NativeEspressoSmokeTest")
    parser.add_argument("--integration", action="store_true", help="Jalankan Flutter integration_test")
    parser.add_argument("--appium", action="store_true", help="Jalankan Appium E2E tests")
    parser.add_argument("--all", action="store_true", help="Jalankan seluruh suite (unit, backend, espresso, integration, appium)")
    parser.add_argument("--from-existing", action="store_true", help="Hanya parse hasil yang sudah ada di build/qa_reports")
    parser.add_argument("--device", default=os.environ.get("ANDROID_DEVICE_ID", ""), help="ID perangkat Android (adb devices)")
    parser.add_argument("--env", default="qa-local", help="Label lingkungan uji")
    parser.add_argument("--build", default="v1.0.0-final", help="Label build/versi")
    args = parser.parse_args()

    REPORTS_DIR.mkdir(parents=True, exist_ok=True)

    run_any = args.all or args.unit or args.backend or args.espresso or args.integration or args.appium
    if not run_any and not args.from_existing:
        args.from_existing = True

    if args.all or args.backend:
        run_backend_tests()
    if args.all or args.unit:
        run_flutter_unit()
    if args.all or args.espresso:
        run_espresso()
    if args.all or args.integration:
        run_flutter_integration(args.device or None)
    if args.all or args.appium:
        run_appium(args.device or None)

    executed = collect_executed_tests()
    tc_rows = update_ts_tc_workbook(executed, build_label=args.build, env_label=args.env)
    update_e2e_summary_xlsx(executed, device_id=args.device)
    html_path = generate_html_report(tc_rows, executed, env_label=args.env, build_label=args.build)

    print(f"\nSelesai!")
    print(f"- Total eksekusi otomatis ter-parse: {len(executed)}")
    print(f"- Excel TS/TC diperbarui: {TS_TC_XLSX}")
    print(f"- Laporan QA HTML dibuat: {html_path}")


if __name__ == "__main__":
    main()
