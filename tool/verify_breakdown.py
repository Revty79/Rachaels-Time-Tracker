"""Read the app-generated breakdowns independently with openpyxl."""
from collections import defaultdict
from datetime import datetime, timedelta
from pathlib import Path

from verify_payroll import formulas
from verify_workbooks import load

ROOT = Path("build/qa/breakdown111")
TITLE = "Detailed Work Breakdown"


def check(path, expected):
    book, raw = load(path, [TITLE])
    sheet = book.active
    assert sheet.max_column == 4 and sheet.print_title_rows
    assert [c.value for c in sheet[10]] == ["Date", "Item", "Time Allotted", "Description"]
    assert sheet["B2"].value is None and TITLE in sheet["A2"].value
    assert sheet["B" + str(sheet.max_row)].value == "Total Time"
    assert sheet["C8"].number_format == "[h]:mm:ss"
    assert raw.active["C8"].value == f"=C{sheet.max_row}"
    assert sheet["C8"].value == sheet.cell(sheet.max_row, 3).value == expected
    assert sheet.cell(sheet.max_row, 3).number_format == "[h]:mm:ss"
    rows = []
    for day, item, duration, notes in list(sheet.rows)[10:-1]:
        if item.value == "Continued":
            assert duration.value is None and day.value is None
            continue
        assert isinstance(day.value, datetime) and isinstance(duration.value, timedelta)
        assert duration.number_format == "[h]:mm:ss"
        assert duration.value >= timedelta()
        assert notes.alignment.wrap_text
        rows.append((day.value, item.value, duration.value, notes.value))
    assert [r[0] for r in rows] == sorted(r[0] for r in rows)
    assert sum((r[2] for r in rows), timedelta()) == expected
    if rows:
        assert raw.active.cell(sheet.max_row, 3).value == f"=SUM(C11:C{sheet.max_row - 1})"
    assert formulas(path) == (2 if rows else 1)
    return sheet, rows


def sample(path):
    official, _ = load(ROOT / "regular.xlsx", ["Timesheet"])
    total = official.active["C8"].value
    assert total == timedelta(hours=25, minutes=21, seconds=32)
    sheet, rows = check(path, total)
    assert [sheet[c].value for c in ["B5", "B6", "B3"]] == [
        datetime(2026, 12, d) for d in (14, 17, 17)
    ]
    assert sheet["D5"].value == "Morgan Reed" and sheet["D6"].value == "Cedar Valley Services"
    assert len(rows) == 11
    by_day = defaultdict(timedelta)
    for day, _, credit, _ in rows:
        by_day[day] += credit
    assert by_day == {r[1]: r[2] for r in official.active.values if isinstance(r[1], datetime)}
    assert [r[2].total_seconds() for r in rows] == [
        360, 28800, 0, 1200, 14400, 10800, 0, 23400, 900, 3600, 7832
    ]
    assert "5 sent texts." in rows[0][3] and "0:09:00 already included" in rows[0][3]
    assert "Already included" in rows[2][3] and "10 received texts." in rows[3][3]
    assert "23:00–00:00" in rows[-2][3] and "00:00–02:10:32" in rows[-1][3]
    for text in ("PLANNED SHIFT", "TRIP NOTE", "DENIED", "DELETED", "subtotal", "mileage"):
        assert text not in str(list(sheet.values))
    print(f"PASS {path.name}, one sheet, four columns, 11 entries reconcile to 25:21:32.")


def main():
    sample(ROOT / "Detailed-Work-Breakdown.xlsx")
    draft, pending = check(ROOT / "draft.xlsx", timedelta())
    assert "DRAFT" in draft["A2"].value and "Needs review" in pending[0][3]
    assert not check(ROOT / "empty.xlsx", timedelta())[1]
    long, rows = check(ROOT / "long.xlsx", timedelta(hours=3))
    assert len(rows) == 90 and "".join(r[3] for r in list(long.values)[10:12]) == "W" * 1200
    assert any(str(r[3]).startswith("=1+2") for r in long.values)
    on, off = [check(ROOT / f"weekly-{flag}.xlsx", timedelta(seconds=91292))[1]
               for flag in ("true", "false")]
    assert on == off
    print("PASS draft, empty, long notes, literal text, pagination data and weekly settings.")


if __name__ == "__main__":
    main()
