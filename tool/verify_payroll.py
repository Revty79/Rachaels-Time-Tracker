"""Independent checks of the unmodified workbooks written by the app."""
from datetime import datetime, timedelta
from math import isclose
from pathlib import Path
import re
from openpyxl import load_workbook
from openpyxl.utils.cell import range_boundaries
from verify_workbooks import load, totals

root = Path("build/qa/personal110")
expected = [timedelta(seconds=n) for n in (18932, 72360, 91292)]


def number(value):
    if isinstance(value, timedelta):
        return value.total_seconds() / 86400
    if value is None:
        return 0
    assert isinstance(value, (int, float)), value
    return value


def formulas(path):
    values = load_workbook(path, data_only=True)
    raw = load_workbook(path)
    checks = 0
    for tab in raw:
        assert str(tab.page_setup.paperSize) == "1"
        assert tab.print_area and tab.page_setup.fitToWidth == 1
        for row in tab:
            for cell in row:
                if cell.data_type != 'f':
                    continue
                expr = cell.value[1:]
                refs = expr[4:-1].split(',') if expr.startswith('SUM(') else [expr]
                total = 0
                for ref in refs:
                    target = tab.title
                    if "!" in ref:
                        target, ref = ref.split("!")
                        target = target.strip("'")
                    assert re.fullmatch(r'[A-Z]+[0-9]+(:[A-Z]+[0-9]+)?', ref), expr
                    left, first, right, last = range_boundaries(ref)
                    for i in range(first, last + 1):
                        for j in range(left, right + 1):
                            assert (i, j, target) != (cell.row, cell.column, tab.title)
                            total += number(values[target].cell(i, j).value)
                cached = number(values[tab.title][cell.coordinate].value)
                assert isclose(total, cached, abs_tol=1e-10), (path, cell, total, cached)
                checks += 1
    return checks


def check_clean(path, weekly, combined=False, notes=True):
    tabs = ['Timesheet'] if combined else ['Timesheet', 'Activity Details', 'Mileage']
    wb, raw = load(path, tabs)
    sheet = wb['Timesheet']
    assert sheet.freeze_panes and sheet.print_title_rows
    assert sheet['C5'].value == datetime(2026, 12, 6)
    assert sheet['C6'].value == datetime(2026, 12, 19)
    assert [c.value for c in sheet[11][1:]] == ['Date','Time worked','Time details','Business miles']
    assert [sheet[c].value for c in ('E8','E9','C8','C9')] == [*expected,44.6]
    total = totals(sheet, 'Pay-period total')
    assert total[2] == expected[2] and total[4] == 44.6
    assert all(sheet[c].number_format == '[h]:mm:ss' for c in ('C8','E8','E9','C12'))
    days = [r for r in sheet.values if isinstance(r[1], datetime)]
    assert len(days) == 14 and sum((r[2] for r in days),timedelta()) == 91292 * timedelta(seconds=1)
    assert [r[1] for r in days] == [datetime(2026,12,6)+timedelta(days=i) for i in range(14)]
    weeks = [r for r in sheet.values if str(r[1]).endswith('subtotal')]
    assert [r[1] for r in weeks] == (['Partial week subtotal','Week subtotal','Partial week subtotal'] if weekly else [])
    assert isclose(sum(r[4] for r in days),44.6)
    assert '0:42:00    Received text × 21 at 0:02:00 each' in days[0][3]
    assert '0:00:00    Incoming call, Meetings   09:00–09:30   (already included)' in days[0][3]
    assert '0:06:00    Sent text × 5 at 0:03:00 each   (0:09:00 already included)' in days[1][3]
    assert '08:00–11:15:32' in days[0][3]
    if weeks:
        assert sum((r[2] for r in weeks), timedelta()) == expected[2]
        assert isclose(sum(r[4] for r in weeks), 44.6)
    assert 'Private' not in str([tuple(s.values) for s in wb])
    if not combined:
        detail = wb['Activity Details']
        assert [detail['C6'].value,detail['H6'].value,totals(detail,'Total')[8]] == expected
        items = [r for r in detail.values if isinstance(r[1],datetime)]
        for day in days:
            assert sum((r[8] for r in items if r[1]==day[1]),timedelta())==day[2]
        for basis, duration in zip(('Recorded','Estimated'),expected):
            assert sum((r[8] for r in items if r[6]==basis),timedelta())==duration
        batch = next(r for r in detail.values if r[2] == 'Received text')
        assert batch[5] == 21 and batch[7] == batch[8] == timedelta(minutes=42)
        partial = next(r for r in detail.values if r[9] == 'Partly included')
        assert partial[7] == timedelta(minutes=15) and partial[8] == timedelta(minutes=6)
        assert all(r[8] == timedelta() for r in detail.values if r[9] == 'Already included')
        assert sum(r[5] for r in detail.values if r[2] == 'Received text') == 21
        trips = wb['Mileage']
        assert totals(trips, 'Pay-period total')[5] == trips['F6'].value == 44.6
        assert trips['D8'].value == 23120 and trips['E8'].value == 23138.5
        assert trips['D9'].value is None and trips['E9'].value is None
        assert trips['C8'].value == ('Office to training center' if notes else None)
    assert raw['Timesheet']['C8'].data_type == 'f'


def daily_credits(sheet):
    days = []
    for row in sheet.values:
        if isinstance(row[1], datetime):
            days.append([row[2].total_seconds(), row[3] or '', row[4]])
        if row[1] == 'Continued' and row[3]:
            days[-1][1] += '\n' + row[3]
    for seconds, details, _ in days:
        credits = 0
        for line in details.splitlines():
            h, m, s = map(int, line.split()[0].split(':'))
            credits += 3600*h + 60*m + s
        assert credits == seconds, (details, seconds, credits)
    assert sum(d[0] for d in days) == sheet['C8'].value.total_seconds()
    assert isclose(sum(d[2] for d in days), sheet['C9'].value)


def check_frequencies():
    checks = 0
    start = datetime(2026, 12, 6)
    durations = [14252, 2160, 8460, 3600, 8460, 8460, 8460, 8460,
                 3600, 8460, 8460, 8460]
    for frequency, length in {'daily':1, 'weekly':7, 'biweekly':14, 'twice':6,
                             'monthly':31, 'fixed':17, 'calendar':6, 'irregular':9}.items():
        for enabled in [False, True]:
            path = root / f'matrix-{frequency}-{str(enabled).lower()}.xlsx'
            checks += formulas(path)
            wb, _ = load(path, ['Timesheet'])
            sheet = wb.active
            daily_credits(sheet)
            dates = [r[1] for r in sheet.values if isinstance(r[1], datetime)]
            assert dates == [start + timedelta(days=i) for i in range(length)]
            assert sheet['C5'].value == dates[0] and sheet['C6'].value == dates[-1]
            assert sheet['C8'].value == timedelta(seconds=sum(durations[:length]))
            assert sheet['C9'].value == (18.5 if length < 9 else 44.6)
            weeks = [r for r in sheet.values if str(r[1]).endswith('subtotal')]
            # Sunday start with a Wednesday workweek.
            boundaries = [0] + list(range(3, length, 7)) + [length]
            pairs = list(zip(boundaries, boundaries[1:])) if enabled else []
            assert len(weeks) == len(pairs)
            for (lo, hi), row in zip(pairs, weeks):
                assert row[1] == ('Week subtotal' if hi-lo == 7 else 'Partial week subtotal')
                assert row[2] == timedelta(seconds=sum(durations[lo:hi]))
    return checks


def main():
    count = 0
    for suffix in ['', '-weekly']:
        for layout in ['standard', 'both', 'supporting', 'clean', 'combined']:
            path = root / (layout+suffix+'.xlsx')
            count += formulas(path)
            if layout in ('clean','combined'):
                check_clean(path,bool(suffix),layout=='combined')
                continue
            wb = load_workbook(path,data_only=True)
            if layout != 'supporting':
                sheet = wb['Timesheet']
                total = totals(sheet,'Pay-period total')
                assert total[2:5] == expected and total[6] == 44.6
                assert sum(str(r[1]).endswith('subtotal') for r in sheet.values) == (3 if suffix else 0)
            if layout != 'standard':
                assert totals(wb['Supporting work'],'Pay-period total')[8:11] == [*expected[:2],44.6]
    for name in ('empty','privacy','isolation','caregivers','irregular','busy-clean','busy-combined'):
        path = root / (name+'.xlsx')
        count += formulas(path)
        wb = load_workbook(path,data_only=True)
        if name == 'caregivers':
            assert wb.sheetnames == ['Weekly schedule','Scheduled hours']
            continue
        row = totals(wb['Timesheet'],'Pay-period total')
        if name == 'isolation':
            assert [row[2],row[4]] == [timedelta(minutes=30),12.345]
            assert 'Area coverage' not in str([tuple(s.values) for s in wb])
        elif name.startswith('busy'):
            assert row[2] == timedelta(hours=5)
            assert sum(str(cell.value).count('Extended documentation') for r in wb['Timesheet'] for cell in r) == 300
        elif name == 'empty':
            assert [row[2],row[4]] == [timedelta(),0]
            assert len([r for r in wb['Timesheet'].values if isinstance(r[1],datetime)]) == 29
        elif name == 'privacy':
            assert wb['Mileage']['C8'].value is None
        elif name == 'irregular':
            assert [row[2],row[4]] == [timedelta(hours=16,minutes=42),26.1]
    path = root / 'employer.xlsx'
    check_clean(path,False,True)
    count += formulas(path)
    sheet = load_workbook(path).active
    assert next(c for r in sheet for c in r if c.value == '=1+2').data_type == 's'
    count += check_frequencies()
    for name in ['year','draft','private','categories']:
        path = root / (name+'.xlsx')
        count += formulas(path)
        wb = load_workbook(path, data_only=True)
        if name == 'private':
            assert wb.sheetnames == ['Supporting work','Correction history']
            assert 'Entry removed' in str(list(wb['Correction history'].values))
            continue
        assert wb.sheetnames == ['Timesheet']
        sheet = wb.active
        daily_credits(sheet)
        if name == 'year':
            assert sum(isinstance(r[1], datetime) for r in sheet.values) == 366
            assert sum(str(r[2]).count('W') for r in sheet.values) == 1200
        elif name == 'draft':
            assert 'DRAFT' in sheet['B2'].value and sheet['C8'].value == timedelta()
        else:
            assert 'Never export this' not in str(list(sheet.values))
    for name in ('combined', 'combined-weekly', 'busy-combined', 'irregular', 'empty', 'employer'):
        daily_credits(load_workbook(root / (name+'.xlsx'), data_only=True).active)
    print(f'PASS: {count} formula caches independently recomputed, all layouts and weekly options, privacy, mileage, schedule isolation, busy and empty periods.')


if __name__ == '__main__':
    main()
