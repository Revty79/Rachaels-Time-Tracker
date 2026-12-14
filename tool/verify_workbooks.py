"""Verify Dart-generated sample workbooks with a separate Excel reader."""
from collections import Counter
from datetime import datetime, timedelta
from pathlib import Path
from zipfile import ZipFile

from openpyxl import load_workbook


def load(path, tabs):
    with ZipFile(path) as package:
        assert package.testzip() is None
        assert not any("vbaProject" in name or "externalLinks/" in name for name in package.namelist())
        for part in package.namelist():
            if part.endswith(".rels"):
                assert b'TargetMode="External"' not in package.read(part)
    cached = load_workbook(path, data_only=True)
    formulas = load_workbook(path, data_only=False)
    assert cached.sheetnames == tabs
    for sheet in cached:
        assert not sheet.sheet_view.showGridLines
        assert sheet.page_setup.fitToWidth == 1
        assert sheet.print_area
        assert not any(cell.data_type == "e" for row in sheet for cell in row)
    return cached, formulas


def totals(sheet, label):
    return next(list(row) for row in sheet.values if row[1] == label)


def check_employer_wording(workbook, first, last=None):
    for sheet in workbook:
        period = totals(sheet, "Pay period begins")
        assert period[2] == first
        assert period[4:6] == ["Pay period ends", last or first + timedelta(days=13)]
        for row in sheet.values:
            assert all("estimated" not in str(value).casefold() for value in row)


def main():
    output = Path("build/qa")
    standard, formula = load(output / "standard.xlsx", ["Timesheet", "Activity summary"])
    supporting, _ = load(output / "supporting.xlsx", ["Timesheet", "Activity summary", "Supporting work"])
    for workbook in (standard, supporting):
        check_employer_wording(workbook, datetime(2026, 12, 9))
    day_rows = [row for row in standard["Timesheet"].values if isinstance(row[1], datetime)]
    assert [row[1] for row in day_rows] == [datetime(2026, 12, 9) + timedelta(days=i) for i in range(14)]
    predicted_actual = [7200] * 14
    predicted_actual[0] += 900
    predicted_actual[3] += 1800
    predicted_actual[6] += 600
    predicted_actual[7] += 600
    predicted_estimate = [0] * 14
    predicted_estimate[2] = 1140
    assert [r[2].total_seconds() for r in day_rows] == predicted_actual
    assert [r[3].total_seconds() for r in day_rows] == predicted_estimate
    assert [r[4].total_seconds() for r in day_rows] == [a + b for a, b in zip(predicted_actual, predicted_estimate)]
    assert [r[6] for r in day_rows] == [20] + [0] * 13
    assert "Clocked 09:00–11:00 (2:00)" in day_rows[0][5]
    assert "Calls 0:15" in day_rows[0][5]
    assert "Texts received (6) 0:14" in day_rows[2][5]
    assert "Emails received" not in day_rows[2][5]
    activity = next(row for row in standard["Activity summary"].values if row[1] == day_rows[2][1])
    assert activity[2:6] == (6, 1, 1, 1)
    weeks = [r for r in standard["Timesheet"].values if isinstance(r[1], str) and r[1].endswith("workweek subtotal")]
    weeks += [r for r in standard["Timesheet"].values if r[1] == "Workweek subtotal"]
    assert Counter(r[2].total_seconds() for r in weeks) == Counter(sum(predicted_actual[a:b]) for a, b in [(0, 5), (5, 12), (12, 14)])
    total = totals(standard["Timesheet"], "Pay-period total")
    assert total[2:5] == [timedelta(seconds=104700), timedelta(seconds=1140), timedelta(seconds=105840)]
    assert total[6] == 20
    formula_total = totals(formula["Timesheet"], "Pay-period total")
    assert all(isinstance(formula_total[i], str) and formula_total[i].startswith("=SUM(") for i in (2, 3, 4, 6))
    detail = supporting["Supporting work"]
    total_detail = totals(detail, "Pay-period total")
    assert total_detail[8:11] == [total[2], total[3], total[6]]
    raw = list(detail.values)
    texts = [row for row in raw if row[1] == day_rows[2][1] and row[2] == "Received text"]
    assert sum(row[5] for row in texts) == 6
    assert sum((row[9] for row in texts), timedelta()) == timedelta(minutes=14)
    assert any(isinstance(row[-1], str) and "Updated overnight coverage summary" in row[-1] for row in raw)
    assert not any("Updated overnight coverage summary" in str(row) for sheet in standard for row in sheet.values)
    for name, extra in (("pending", 0), ("reviewed", 5400)):
        book, formulas = load(output / f"{name}.xlsx", ["Timesheet", "Activity summary", "Supporting work"])
        actual = timedelta(seconds=4020)
        additional = timedelta(seconds=extra)
        assert totals(book["Timesheet"], "Pay-period total")[2:5] == [actual, additional, actual + additional]
        details = [row for row in book["Supporting work"].values if isinstance(row[1], datetime)]
        assert len(details) == 13
        assert sum((row[8] for row in details), timedelta()) == actual
        assert sum((row[9] for row in details), timedelta()) == additional
        assert sum(row[11] == "Needs review" for row in details) == (12 if name == "pending" else 0)
        assert totals(book["Supporting work"], "Pay-period total")[8:10] == [actual, additional]
        assert totals(formulas["Supporting work"], "Pay-period total")[9].startswith("=SUM(")
        summary = next(row for row in book["Activity summary"].values if isinstance(row[1], datetime))
        assert summary[2:6] == (18, 18, 0, 0)
    print("PASS: 12 pending batches, then 2 h 37 m credited once, matching detail and summary.")
    schedule_path = output / "schedule.xlsx"
    if schedule_path.exists():
        schedule, _ = load(schedule_path, ["Weekly schedule", "Scheduled hours"])
        assert "Unassigned" in [str(cell.value) for row in schedule["Weekly schedule"] for cell in row]
        planned = {row[1]: row[9] for row in schedule["Scheduled hours"].values
                   if row[1] in ("Alex QA", "Robin edited", "Unassigned")}
        assert planned == {"Alex QA": timedelta(hours=2), "Robin edited": timedelta(hours=6),
                           "Unassigned": timedelta(hours=2)}
        rows = [row for row in schedule["Weekly schedule"].values if row[1] == "Robin edited"]
        assert len(rows) == 2
        assert all(row[3] - row[2] == timedelta(days=1) and row[6] == timedelta(hours=3)
                   for row in rows)
        print("PASS: weekly schedule dates, overnight hours, caregiver totals and unassigned coverage.")
    custom_path = output / "custom_period.xlsx"
    if custom_path.exists():
        custom, _ = load(custom_path, ["Timesheet", "Activity summary", "Supporting work"])
        first, last = datetime(2026, 12, 16), datetime(2026, 12, 31)
        check_employer_wording(custom, first, last)
        days = [row for row in custom["Timesheet"].values if isinstance(row[1], datetime)]
        assert [row[1] for row in days] == [first + timedelta(days=i) for i in range(16)]
        period_total = totals(custom["Timesheet"], "Pay-period total")
        assert period_total[2:5] == [timedelta(minutes=30), timedelta(), timedelta(minutes=30)]
        assert period_total[6] == 4.2
        assert totals(custom["Supporting work"], "Pay-period total")[8:11] == [period_total[2], period_total[3], period_total[6]]
        print("PASS: exact December 16–31 workbook dates, last-day activity and supporting totals.")
    print("PASS: workbook structure, formulas, 14 daily figures, week totals, time precision, mileage and supporting detail.")


if __name__ == "__main__":
    main()
