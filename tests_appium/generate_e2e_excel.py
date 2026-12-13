"""Export E2E test results (Espresso, Appium, Flutter integration_test) to Excel (.xlsx)."""
from __future__ import annotations

import json
import sys
from datetime import datetime
from pathlib import Path
from typing import Any

from openpyxl import Workbook
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT_DIR / "docs" / "HASIL_TESTING_E2E.xlsx"

HEADER_FILL = PatternFill(start_color="0F5E1B", end_color="0F5E1B", fill_type="solid")
HEADER_FONT = Font(color="FFFFFF", bold=True, size=11)
TITLE_FONT = Font(color="0F5E1B", bold=True, size=14)
SUB_FONT = Font(color="4B554B", size=10)
THIN_BORDER = Border(
    left=Side(style="thin", color="D0D7D0"),
    right=Side(style="thin", color="D0D7D0"),
    top=Side(style="thin", color="D0D7D0"),
    bottom=Side(style="thin", color="D0D7D0"),
)

STATUS_STYLES = {
    "PASS": (
        PatternFill(start_color="DDEBDC", end_color="DDEBDC", fill_type="solid"),
        Font(color="0F5E1B", bold=True),
    ),
    "FAIL": (
        PatternFill(start_color="F8DADA", end_color="F8DADA", fill_type="solid"),
        Font(color="D32F2F", bold=True),
    ),
    "BLOCKED": (
        PatternFill(start_color="FCEBCB", end_color="FCEBCB", fill_type="solid"),
        Font(color="B45309", bold=True),
    ),
}


def _auto_fit(ws) -> None:
    for col in ws.columns:
        max_len = 0
        col_letter = get_column_letter(col[0].column)
        for cell in col:
            val = str(cell.value or "")
            for line in val.splitlines():
                if len(line) > max_len:
                    max_len = len(line)
        ws.column_dimensions[col_letter].width = min(max(max_len + 4, 12), 54)


def export_excel(results: dict[str, Any], out_path: Path = DEFAULT_OUT) -> Path:
    wb = Workbook()

    # Sheet 1: Ringkasan
    ws_sum = wb.active
    ws_sum.title = "Ringkasan"
    ws_sum["A1"] = "Laporan Hasil Pengujian E2E — TiramSehat"
    ws_sum["A1"].font = TITLE_FONT
    ws_sum["A2"] = f"Tanggal Eksekusi: {results.get('executed_at', datetime.now().strftime('%Y-%m-%d %H:%M'))}"
    ws_sum["A2"].font = SUB_FONT
    ws_sum["A3"] = f"Perangkat Uji: {results.get('device', '-')}"
    ws_sum["A3"].font = SUB_FONT
    ws_sum["A4"] = f"Backend Target: {results.get('backend', '-')}"
    ws_sum["A4"].font = SUB_FONT

    cases = results.get("cases", [])
    bugs = results.get("bugs", [])

    sum_headers = ["Tool Testing", "Total Skenario", "PASS", "FAIL", "BLOCKED", "Keterangan"]
    ws_sum.append([])
    ws_sum.append(sum_headers)
    header_row = ws_sum.max_row
    for col_idx in range(1, len(sum_headers) + 1):
        c = ws_sum.cell(row=header_row, column=col_idx)
        c.fill = HEADER_FILL
        c.font = HEADER_FONT
        c.border = THIN_BORDER
        c.alignment = Alignment(horizontal="center", vertical="center")

    base_tools = ["Espresso", "Appium", "Flutter integration_test"]
    extra_tools = []
    for c in cases:
        t = c.get("tool")
        if t and t not in base_tools and t not in extra_tools:
            extra_tools.append(t)
    tools = base_tools + extra_tools
    for tool in tools:
        t_cases = [c for c in cases if c.get("tool") == tool]
        p = sum(1 for c in t_cases if c.get("status") == "PASS")
        f = sum(1 for c in t_cases if c.get("status") == "FAIL")
        b = sum(1 for c in t_cases if c.get("status") == "BLOCKED")
        note = next((c.get("note", "") for c in t_cases if c.get("status") != "PASS"), "Semua skenario lulus")
        if not t_cases:
            note = "Belum dieksekusi"
        ws_sum.append([tool, len(t_cases), p, f, b, note])
        for col_idx in range(1, 7):
            cell = ws_sum.cell(row=ws_sum.max_row, column=col_idx)
            cell.border = THIN_BORDER
            cell.alignment = Alignment(
                horizontal="center" if 2 <= col_idx <= 5 else "left",
                vertical="center",
            )
    _auto_fit(ws_sum)

    # Sheet 2: Hasil Test Case
    ws_tc = wb.create_sheet("Hasil Test Case")
    tc_headers = [
        "No",
        "ID Test Case",
        "Tool",
        "Modul / Fitur",
        "Skenario Uji",
        "Status",
        "Durasi (detik)",
        "Catatan / Output",
    ]
    ws_tc.append(tc_headers)
    for col_idx in range(1, len(tc_headers) + 1):
        c = ws_tc.cell(row=1, column=col_idx)
        c.fill = HEADER_FILL
        c.font = HEADER_FONT
        c.border = THIN_BORDER
        c.alignment = Alignment(horizontal="center", vertical="center")

    for idx, item in enumerate(cases, start=1):
        status = str(item.get("status", "BLOCKED")).upper()
        ws_tc.append([
            idx,
            item.get("id", f"TC-{idx:02d}"),
            item.get("tool", "-"),
            item.get("module", "-"),
            item.get("scenario", "-"),
            status,
            item.get("duration_s", 0),
            item.get("note", ""),
        ])
        r = ws_tc.max_row
        for col_idx in range(1, len(tc_headers) + 1):
            cell = ws_tc.cell(row=r, column=col_idx)
            cell.border = THIN_BORDER
            cell.alignment = Alignment(
                horizontal="center" if col_idx in (1, 2, 6, 7) else "left",
                vertical="top",
                wrap_text=True,
            )
            if col_idx == 6 and status in STATUS_STYLES:
                fill, font = STATUS_STYLES[status]
                cell.fill = fill
                cell.font = font
    _auto_fit(ws_tc)

    # Sheet 3: Log Bug
    ws_bug = wb.create_sheet("Log Bug")
    bug_headers = [
        "ID Bug",
        "Tanggal",
        "Fitur / Layar",
        "Severity",
        "Tool Penemu",
        "Ringkasan Bug",
        "Status",
    ]
    ws_bug.append(bug_headers)
    for col_idx in range(1, len(bug_headers) + 1):
        c = ws_bug.cell(row=1, column=col_idx)
        c.fill = HEADER_FILL
        c.font = HEADER_FONT
        c.border = THIN_BORDER
        c.alignment = Alignment(horizontal="center", vertical="center")

    for b in bugs:
        ws_bug.append([
            b.get("id", "-"),
            b.get("date", "-"),
            b.get("feature", "-"),
            b.get("severity", "-"),
            b.get("tool", "-"),
            b.get("summary", "-"),
            b.get("status", "Open"),
        ])
        r = ws_bug.max_row
        for col_idx in range(1, len(bug_headers) + 1):
            cell = ws_bug.cell(row=r, column=col_idx)
            cell.border = THIN_BORDER
            cell.alignment = Alignment(vertical="top", wrap_text=True)
    _auto_fit(ws_bug)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    wb.save(out_path)
    return out_path


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: python generate_e2e_excel.py <results.json>")
        sys.exit(1)
    data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    saved = export_excel(data)
    print(f"Saved Excel report: {saved}")
