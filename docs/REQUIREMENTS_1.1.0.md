# Rachael’s Timeclock 1.1.0 · Requirements review

**December 16, 2026 · Personal app · Build 15 · Local release verification**

**The signed Android APK and portable Windows ZIP passed the local release checks.** The final single-sheet Excel export was retested on both platforms. No personal installation was upgraded, no workbook was sent and no release was published. See the [verification summary](VERIFICATION_1.1.0.md) and [upgrade steps](USER_GUIDE.md).

[View the employer timesheet](../release/1.1.0/Previews/combined-1.png) · [Open the synthetic workbook](../release/1.1.0/Samples/combined.xlsx) · [View the app screens](../release/1.1.0/Screenshots)

## What her boss receives

**Reports → Export Timesheet → Preview Timesheet → Save a Copy** produces one Excel worksheet named **Timesheet** using the current defaults. The four columns are **Date**, **Time worked**, **Time details** and **Business miles**. Each detail begins with that item’s contribution. Included time contributes zero. For example, the December 6 sample has 3:15:32 of recorded work and 0:42:00 for 21 texts, giving 3:57:32. The overlapping call and included emails add nothing. Weekly rows are off. The sample printed on one US Letter page. A long period can use multiple printed pages on that same worksheet.

| Pay-period value | Expected | App and saved Excel files |
|---|---:|---:|
| Recorded work | 5:15:32 | 5:15:32 |
| Additional activity | 20:06:00 | 20:06:00 |
| Total time worked | **25:21:32** | **25:21:32** |
| Business miles | **44.6** | **44.6** |

**Changes from the original requests**

- Your approved screenshot replaces the original five daily columns. The recorded and additional amounts remain in the summary. Single-sheet output replaces the three-tab recommendation. Optional formats are under **Other formats**. No supporting, correction, mileage or schedule tab is attached to the regular employer file.
- The original briefs asked to keep the previous default for existing installations. I applied your later single-sheet direction to users without an explicit saved preference, including the 1.0.8 test installation. Their next export defaults to one sheet with weekly subtotals off. Explicit saved options and previous workbooks are preserved. The original format is still available.
- A temporary report range does not change payroll settings. Without confirmed recurrence, the app can identify known dates and flag uncovered activity. It cannot infer which unknown dates belong together.
- The app stores a trip note and optional odometer readings. It has no separate origin and destination fields. The employer sheet shows business miles. Trip notes require an optional report choice.

## Test record

| Check | Result and scope |
|---|---|
| Baseline | Clean personal main at d5790330841ad29d68e12af04c85f8f5fce50216, matching origin when work began. Baseline 35/35, static analysis and original workbook checks passed. |
| Final source | 58/58 Flutter tests passed with exit code 0. Analysis found no issues. Git whitespace checks passed. Earlier 51-test suites passed both serially and concurrently. The last seven tests expanded UI and workbook coverage. |
| Earlier failures and fixes | Earlier attempts found off-screen test controls, a compile error in a discarded detail layout, a save-path assumption and a 48/51 run with two missing UI targets and one incorrect submission rejection. Those tests passed on rerun after corrections. Later UI tests required scrolling to lazy controls and retaining the optional-format panel state. The comments hint now has its own line. Windows capture and dialog helpers were adjusted for GPU rendering, hidden extensions and a previous synthetic file with the same name. |
| Submission correction | The original comparison reinserted a presentation field in a different JSON position. The current comparison rebuilds the snapshot with the saved weekly setting. The new test verifies an unchanged timesheet can be marked submitted after that preference changes, without altering its bytes. |
| Independent spreadsheet checks | Both Python verifiers passed. Recomputed 318 formula results across 38 generated workbooks. Checked typed dates, numeric hours and mileage, day-by-day credits, formula-like text, all eight pay frequencies and both weekly choices. Also checked the native Android and Windows copies separately. |
| Printed result | LibreOffice Calc opened the XLSX files and rendered them to PDF. The approved employer sample retained the same image hash as the earlier one-sheet review. The Android and Windows previews matched each other pixel for pixel, including Page 1 of 1. Long layouts were checked separately. No physical printer or desktop Microsoft Excel was available. |
| Android | Installed the signed APK over 1.0.8 build 14 on a dedicated Android 17 emulator. Build 15 retained application ID, signing identity and first-install time. The entire populated SQLite file matched on launch and restart. Integrity and foreign keys passed. Downloads matched the archived bytes. The share chooser opened and was cancelled. |
| Windows | The extracted x64 ZIP opened twice against an isolated 1.0.8 profile. The entire database matched across restarts. Tested preview and export from the package. Separately, native Flutter integration exercised Save a Copy, opening the saved file in Calc, submission after a weekly preference change, and restoring both old and new backups. |
| Data preservation | The Android fixture included 19 work rows, four mileage rows, a correction, a caregiver, a shift, preferences, two old revisions and a submitted report. Export added only period, report and revision data. Both old revision rows remained identical, including snapshots and workbook bytes. Windows also recorded backup activity. No report was sent externally. |

## How to read the tables

Each row uses one requested status. Closely related requirements share a row only where the evidence and status agree. **Implemented and tested** refers to the stated test or direct inspection. **Implemented but not yet tested** means code exists without a specific check of that behavior. **In progress** means partial coverage, a remaining issue or pending delivery. **Not implemented** also marks original instructions intentionally superseded by your later direction. These rows are identified explicitly.

The tables group related requirements into 141 checks. **135 implemented and tested**, **2 implemented but not yet tested**, **0 in progress** and **4 not implemented as originally written**. Three of those four are superseded defaults or columns. The fourth concerns trip locations, which the original prompt requested only where recorded. The two untested items are desktop Microsoft Excel rendering and hardware authentication. The counts include superseded requirements and should not be read as a release percentage.

## A · Pay Period and Usability Overhaul

### A1–A2 · Investigation and pay-period rules

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Check latest personal repository and establish a baseline before changes | Implemented and tested | Baseline above. No commercial branch changes. |
| Review storage, preferences, date calculations, Home, reporting, history, scheduling, review and backups | Implemented and tested | Identified the saved-range override, implicit fortnight, weekly presentation coupling, and reminders limited to existing reports. Reviewed existing backup and revision behavior. |
| Centralize pay-period calculations | Implemented and tested | Payroll rules use civil dates. Settings, Home, History, mileage and Reports consume the same date lookup. Old 14-day snapshots retain their interpretation. |
| Daily, weekly and every two weeks | Implemented and tested | Automated 1, 7 and 14-day cases across year changes and missed periods. |
| Twice monthly and monthly | Implemented and tested | Boundary tests cover variable-length periods and month ends. |
| Custom fixed lengths | Implemented and tested | 17-day examples and rejection of invalid lengths. Existing 1–366 day range limit remains. |
| Custom monthly boundaries and more than two starts | Implemented and tested | Tests covered 6 and 12, plus 1, 6, 12 and 31. The Android preview reproduced December 12–January 5, January 6–11, January 12–February 5 and February 6–11. |
| Short months and leap years | Implemented and tested | Use the last day or skip a nonexistent start. Tested 28, 29, 30 and 31-day months. Skipping carries the previous period through to the next valid start. |
| Reject invalid dates, collisions, overlaps and gaps | Implemented and tested | Invalid February 29, duplicate starts, month-end collisions, irregular gaps and overlaps, zero length and changes inside an existing period were rejected. |
| Nonrecurring dates in advance, stop at exhaustion | Implemented and tested | Two consecutive unequal intervals tested. Lookup returned no period after the last. A later extension preserved earlier dates. |
| Visible expired-schedule warning and correction flow | Implemented and tested | An expired schedule warned on Home. The test extended the explicit dates and checked the prior periods and next uncovered day. |
| Manual selection and exact date range | Implemented and tested | A custom December 16–31 range left stored dates unchanged. One-day and multi-day ranges supported. |
| Guided frequency, rules, effective date and confirmation | Implemented and tested | Widget test saved a biweekly schedule. Android showed all three steps and the monthly preview. |
| Preview current and six upcoming periods | Implemented and tested | Seven confirmed or calculable periods displayed for recurring rules. Finite schedules show only entered dates. |
| Protect historical and submitted periods | Implemented and tested | Boundary, earlier-date and submitted-range conflict tests passed. Replacing the initial selection requires confirmation. Prior revisions keep exact dates. |

### A3–A4 · Rollover and workweeks

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Open, resume, midnight and missed periods | Implemented and tested | Home widget clock and lifecycle simulation, store reopen, Android cold launches and multiple missed starts. No real overnight device soak. |
| Fresh current period and retained records | Implemented and tested | Empty current period returned zero. Prior work, mileage, review states and earlier reminders survived. |
| Keep active clocks running and split at the actual boundary | Implemented and tested | A 23:30–01:00 clock credited 30 minutes then 60. Clock survived reopen. DST tests covered both 23 and 25-hour days. |
| Backdated work and mileage | Implemented and tested | Earlier dates entered later appeared in the correct range and submission reminders. |
| No automatic acceptance, denial, deletion or submission | Implemented and tested | Stored work and report states compared during rollover and upgrade. Submission remains a separate explicit action. |
| Pay period primary, scheduling and weekly summaries separate | Implemented and tested | Reports and History use pay periods. Calendar and Schedule retain week views. Tested partial weeks inside December 6–19. |
| Optional weekly subtotals with unchanged totals | Implemented and tested | Both settings passed across the applicable workbook layouts. Aggregate formulas use daily ranges or subtotal rows once. |
| Changing the workweek alone cannot move a configured pay period | Implemented and tested | Changed to a Wednesday workweek for all eight pay frequencies. Dates and record state stayed fixed with weekly subtotals on and off. |
| Default existing installations to the original weekly Excel format | Not implemented | Superseded by single-sheet direction for installations without saved choices. Compatibility format remains selectable. |
| Planned hours never count as personal time | Implemented and tested | The 120-hour isolation test is detailed under B11. |

### A5–A7 · Home, navigation and History

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Clock In, Clock Out, quick work entry and review | Implemented and tested | Existing clock, batch activity, mileage, daily review and editing tests passed. |
| Current period visible near the top, start and end, progress, separate today | Implemented and tested | Android Home showed day 11 of 14, December 6–19. Today showed 2:21:00 separately. |
| Accepted recorded, additional, combined and mileage totals | Implemented and tested | Home displayed all four reconciliation values above. |
| Review, active timer and outstanding submission counts | Implemented and tested | Dashboard and reminder tests covered previous work, live timers and unsaved periods. Review and timer counts cover outstanding records across dates. |
| Direct navigation from every important summary, minimize scrolling and expanded panels | Implemented and tested | Tested period, review, active timer and awaiting submission shortcuts. Extra report formats start collapsed. Smaller screens still scroll. |
| Previous, return to current, historical labels and isolation | Implemented and tested | History and Reports widget tests traversed older dates and returned without changing the schedule. |
| Next, date-list picker and find by work date | Implemented and tested | Traversed previous, next, list, work date and return to current in the UI test. |
| Temporary custom report dates separate from payroll setup | Implemented and tested | Reports uses temporary state. A widget assertion checked persisted dates. |
| Reports and History left open across midnight | Implemented and tested | On the signed emulator build, Reports crossed midnight into December 17. History advanced to December 18 with zero time. Returning to December 16 also refreshed the date. Only schedule preferences changed during configuration and rollover. |
| Today, Pay period and All history | Implemented and tested | Phone tests opened all three. A date opens the detailed record list. |
| Per-day recorded, additional, combined, mileage and review status | Implemented and tested | Android History showed the daily breakdown and accepted state. Daily records reconciled with Excel. |
| Edit, review and enter forgotten work on its work date | Implemented and tested | History and review tests plus backdated record tests passed. |
| Other work filter and date drill-down | Implemented and tested | Exercised on a narrow phone widget. |
| Accepted, Needs review, Work sessions, Communications and Mileage filter combinations | Implemented and tested | The widget test selected each filter, opened a matching date and verified the matching record. Summary totals cover the entire day. |

### A8–A9 · Closeout and review protection

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| In progress and Ready to submit | Implemented and tested | Current period seen on Android. Historical ready state asserted in the UI test. |
| Needs review, Submitted and Reopened for corrections | Implemented and tested | Open entries block submission. Store tests exercised submission, reopening and a new revision. |
| Review and active timer closeout summary | Implemented and tested | Preview displays counts and unresolved records. An unfinished clock produces a draft. |
| Remind about past work or miles without a saved report, skip empty periods | Implemented and tested | Three populated earlier periods detected with no report generated. Intervening empty periods omitted. Unmapped dates are flagged separately. |
| End-of-period reminder and explicit submission | Implemented and tested | In-app reminders link to Reports. Generated copies had no submission date until expressly marked in tests. |
| Distinguish preview, archive, save and mark submitted | Implemented and tested | Preview creates a revision, Save a Copy writes its bytes, and confirmation records submission. Both native save paths exercised. |
| Share or email handoff | Implemented and tested | Email or Share Timesheet opened the Android system chooser. Cancelled there. No recipient, transmission or email-client delivery tested. |
| Preserve original timesheet and supporting layouts | Implemented and tested | Original, supporting and original-plus-supporting exports verified. Employer defaults contain no correction sheet. |
| Private corrections as a separate export | Implemented and tested | Tested the separate UI route and generated the private workbook. The independent reader found Supporting work and Correction history, including a deletion. No private tabs on the employer copy. |
| Group saved reports and revisions by period | Implemented and tested | Two historic revisions survived. Reports displayed other periods. Exact-date revision identity tested. |
| Preserve submitted bytes and indicate later record changes | Implemented and tested | Old rows matched exactly. A historical mileage edit flagged the submission, and a reopened period generated revision 3. |
| Accepted, Needs review, Edit and Delete behavior | Implemented and tested | Review regression and UI tests passed. Deleted and denied records retained but excluded. |
| Accepted stays accepted across rollover, new work, clock-out, export, restart and payroll changes | Implemented and tested | Before/after work comparisons, restart, clock-out and 12-entry regression tests passed. |
| No repeat of prior mass acceptance | Implemented and tested | Personal 1.0.8 stays on schema 9. Direct v7 upgrade skipped the old repair. The former repair is exercised only by its historical test fixture. |
| Preserve decisions, classifications, notes, partial credits and audit trail | Implemented and tested | Round-trip, correction, review rollback and populated database comparisons passed. |

### A10–A13 · Settings, safety, testing and usability

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Individual settings without repeating setup | Implemented and tested | Pay-period configuration and reporting preferences opened and saved separately. |
| Personal information, Calendar and workweek, Communication time estimates and Appearance | Implemented and tested | Changed and reopened name, Wednesday workweek, text estimate and dark appearance independently. Persisted values and payroll dates checked. |
| Security, Backup and restore, Help and learning | Implemented and tested | Dedicated actions retained. PIN persistence, portable backup exclusion, restore and practice tour tested. |
| Device biometrics and Windows Hello | Implemented but not yet tested | Existing device authentication remains available where supported. No hardware authentication test. |
| Updated tour and isolated practice records | Implemented and tested | Tour entry, exit, resume and restart passed. Practice uses a separate store and rejects personal backups. |
| Verified safety copy before implementation and migration plan | Implemented and tested | Closed Windows database copied privately. Compared SHA-256 and checked integrity and foreign keys on the copy. Source file hash still matched during the audit. No live database was opened for testing. |
| Protect all stored work, messages, mileage, notes, statuses, selected dates, preferences, reports, caregiver shifts and backups | Implemented and tested | Android full-file equality and Windows comparisons above. Backup restore reproduced old and current revisions. |
| Avoid guessing recurrence and retain manual dates until confirmed | Implemented and tested | Existing exact dates stayed unchanged on both launches. The separate legacy anchor-only case keeps its old calculation until configured. |
| Transactional, repeatable and recoverable upgrade | Implemented and tested | No 1.0.8 schema change. Prior-version migration tests exercise rollback, retry and safety backup failures. Preference updates and restore use transactions. |
| Run baseline and expanded regression suite | Implemented and tested | 35 baseline tests and 58 current tests. Coverage by topic appears in A2–A9, B9–B16 and the test record. |
| Populated 1.0.8 upgrade and preservation | Implemented and tested | Actual previous Android APK and synthetic database built using 1.0.8 code. Compared every table and all bytes. Windows integration used a copied 1.0.8 profile. |
| Android and Windows usability, realistic mobile sizes | Implemented and tested | Tested 320×640, 360×720, 412×892 and 1152×720 layouts, the signed Android emulator and the extracted Windows app. Corrected the comments counter crowding the privacy hint. Windows Home, Reports, preparation and preview inspected. |
| Reduce taps and repetition, improve readability and accessibility | Implemented and tested | Exercised direct shortcuts, saved settings and collapsed options. Tested the privacy hint at 150% text size on a 320-pixel-wide view. No formal screen-reader or user study. |
| Accident prevention, confirmations and clear errors | Implemented and tested | Date validation, explicit confirmation, duplicate protection, stale-record guards, transaction failure and invalid restore tests. No new automatic approval or sending. |
| Identify significant recommendations before adding scope | Implemented and tested | Outstanding issues are recorded here. No additional features proposed for this review. |

## B · Excel Reporting Overhaul

### B1–B3 · Purpose, investigation and primary sheet

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Readable employer timesheet with immediate period totals and supporting explanations | Implemented and tested | Reviewed the one-page rendered sample against the approved layout. Both native copies reopened in an independent reader. |
| Investigate snapshot, Excel templates, daily and weekly math, credited work, counts, mileage, notes, revisions, print and privacy | Implemented and tested | Reviewed report_data, xlsx, work, mileage, schedule export and the saved revision flow. Found recurring-date assumptions, interrupted weekly totals, crowded detail and print scaling problems. Kept the existing allocation engine. |
| Timesheet title, employee, employer, begin and end dates, generation date and revision | Implemented and tested | Confirmed on the rendered first page and device copies. |
| Draft status where applicable | Implemented and tested | Unresolved and active work flagged. Legacy pending workbook and draft submission checks passed. |
| Visual draft banner on the new single-sheet template | Implemented and tested | Opened the single-sheet draft with pending work. DRAFT appeared in the title and excluded time contributed zero. |
| Four pay-period totals with total time most prominent and no unearned approval wording | Implemented and tested | Header and footer checked in Calc. The approval area is blank for a signature. |
| Original daily columns separating recorded, additional and total hours | Not implemented | Replaced at your direction. Only Time worked is a daily duration column. |
| Approved four-column daily breakdown, weekday, every date, chronological order and final total | Implemented and tested | Exactly 14 dates in the sample including two zero-work days. Date, Time worked, Time details, Business miles. |
| Daily source of credited time without intermediate subtotals | Implemented and tested | Verified actual lines for recorded sessions, quantities and rates, zero credits and partial credits. Weekly rows absent from the default. |

### B4–B6 · Supporting data and format choices

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Activity Details available separately, in chronological order | Implemented and tested | Available only with the optional extra-tab workbook. Dates, activity and category, times, quantity, basis, duration, time counted and allocation rendered. |
| Counts and credits understandable per communication batch | Implemented and tested | 21 received texts at two minutes give 42 minutes. Five sent texts at three minutes give 15 raw minutes, six credited, nine already included. |
| Clock starts and ends, recorded versus estimated, raw versus credited and fully included work | Implemented and tested | Tests compare credit per day with Timesheet. The 09:00–09:30 call inside a clock session added zero. |
| Employer-safe descriptions of calls, texts, email, documentation, work travel, meetings and other recorded work | Implemented and tested | Reviewed representative activity rows and public category labels. Internal notes stayed out. Custom category labels and employee comments are visible to recipients. |
| Every category and timing variant, including a live scheduling timer in the new format | Implemented and tested | All built-in work categories exercised. Checked clock, manual, timed task, communication quantities, partially included, fully included and overnight activity, including a four-second scheduling timer. Excluded private note text. |
| Do not include private correction history, internal work notes, deleted or denied work by default | Implemented and tested | Checked workbook sheet list, synthetic private text, denied/deleted rows, allocation and mileage tests. |
| Optional Mileage worksheet, date, purpose, odometer, actual trip miles and prominent total | Implemented and tested | Verified 23,120 to 23,138.5 and a 26.1-mile direct entry. Purpose column empty unless trip notes are explicitly included. No fabricated readings. |
| Dedicated starting and ending location columns | Not implemented | No separate locations are recorded by the personal app. No new fields or invented values were added. |
| Mileage reconciles exactly and never creates work time | Implemented and tested | 44.6 across the sample and 12.345 in the isolation test. Mileage-only periods also tested. |
| Three-sheet clean workbook as the recommended default | Not implemented | Superseded by your approved single-sheet instruction. The original proposal can still be selected as Timesheet with extra tabs. |
| Combined report on one worksheet | Implemented and tested | Timesheet for employer is the default. Both saved copies contain one tab, with wrapped detail, time and mileage. Weekly subtotals are off unless enabled. |
| Optional original, detailed supporting and original-plus-supporting formats | Implemented and tested | Exercised with weekly options on and off where applicable. Work notes limited to explicitly selected supporting formats. |
| Separate private correction workflow and on-screen switching among all alternative formats | Implemented and tested | Exercised the private screen and all alternative report options. The format selector stays expanded during changes. Opening these screens alone generated no revision. |
| Preview the chosen layout and keep explicit saved choices | Implemented and tested | Android preview showed One sheet for your employer, weekly setting, period and figures. Existing archives retained original format identifiers. |

### B7–B9 · Weekly options, design and Excel correctness

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Include weekly subtotals option, partial weeks and continuous view | Implemented and tested | Settings switch tested. The 14-day sample with Monday weeks produced partial, full and partial subtotals. Default had none. |
| Weekly rows never change the pay-period result | Implemented and tested | Both settings matched to the second and thousandth of a mile at the precision of the fixtures. The final formula never sums daily and weekly rows together. |
| Workbook coverage for every supported pay frequency | Implemented and tested | All eight payroll rules exported with weekly subtotals on and off. Sixteen files checked independently for dates and totals, including partial weeks. |
| Professional title, readable font, consistent colors, contrast, alignment and emphasized totals | Implemented and tested | Inspected Calc print renders for the five requested sample types. Approved sheet uses Calibri with a larger combined total. |
| Row shading, spacing, wrapped explanations, restrained merging, narrow daily table and frozen headings | Implemented and tested | Verified visible samples, sheet structure, panes and repeating headings. No data-table merges needed on the employer sheet. |
| No clipping, overlap or extra pages across extreme inputs | Implemented and tested | Inspected sample and stress pages. Across all rendered pages, extracted text stayed within page bounds, with no blank pages or overflow markers. All 366 dates, 1,200 unbroken characters and 300 verbose credits survived. Physical printer rendering may vary. |
| Real dates, numeric elapsed durations, numeric mileage and retained precision | Implemented and tested | Independent reader verified dates, numeric values and [h]:mm:ss formatting. The sample remains 25:21:32 beyond 24 hours. |
| Correct summary, subtotal and bottom formulas with accurate cached results | Implemented and tested | 318 independent checks plus device files. Numeric daily credit comes from the app. Formulas aggregate it. No optional decimal-hours conversion. |
| Employee text stored as text | Implemented and tested | A comment beginning with =1+2 reopened as a string. The QA file named employer.xlsx contains this test. Use combined.xlsx for the clean sample. |
| Excel-compatible application verification | Implemented and tested | LibreOffice Calc rendered the files. openpyxl read raw formulas and cached data independently. |
| Microsoft Excel desktop-specific rendering | Implemented but not yet tested | No Microsoft Excel application or printer-driver acceptance was performed. |

### B10–B11 · Calculations and schedule isolation

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Same accepted records and overlap logic as the application | Implemented and tested | ReportSnapshot uses the existing calculate and creditedIntervals path. The workbook consumes daily totals and allocations. |
| Accepted correct, pending excluded, denied and deleted excluded | Implemented and tested | Review tests and mixed-work fixtures matched before and after generation. Pending drafts do not finalize. |
| Overlapping sessions, included estimates, partial allocations and recorded plus additional equals combined | Implemented and tested | Union, counted and included examples reconciled. Parsed detail contributions equal each daily numeric value. |
| Overnight and backdated work across dates and periods | Implemented and tested | Midnight, DST, missed starts, earlier activity and custom reports verified. A session ending at midnight avoids an extra day. |
| No duplicate mileage or work mutations | Implemented and tested | Work comparisons and platform databases confirmed only intended archive writes. No default sharing of trip notes. |
| Schedule Maker stays a planning tool, no caregiver payroll or timecards | Implemented and tested | Separate schedule tables and export. Personal reports load personal records. The scheduler does not generate work or mileage from assigned shifts. |
| 120-hour scenario including Rachael, actual 30 minutes and known miles | Implemented and tested | 12 ten-hour shifts, 40 hours assigned to Rachael. Personal payroll stayed 0:30:00 and 12.345 miles after creation, editing, reassignment and deletion. Comparison included the full personal snapshot. |
| Scheduling work counts only as separately recorded personal time | Implemented and tested | Fixture used 30 minutes of personal Scheduling work. Existing schedule and work tests cover personal work records. Planned hours remained excluded. |
| Press Start Scheduling Work and Stop Scheduling Work and then export the single sheet | Implemented and tested | Used both buttons on Android. The next single-sheet revision added 0:00:04 of personal time, reaching 25:21:36 and 44.6 miles. Scheduled shifts contributed zero. |
| Separate caregiver workbook | Implemented and tested | Weekly schedule plus Scheduled hours, no personal payroll sheet. The example displays one week of the two-week isolation fixture. |

### B12–B14 · Printing, archives and preview

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| US Letter, orientation, margins, print area, one-page width, repeated headers and page numbers | Implemented and tested | Checked page setup and Calc output. The tested payroll sample printed landscape on one page. The optional trip sheet printed portrait. |
| Long reports span pages readably, preserve signatures and avoid unnecessary breaks | Implemented and tested | Calc produced 14 pages for the 366-day example, 20 for a busy day and 55 for its optional detailed workbook. Repeating headings, continuation text and signature lines inspected. The ordinary employer sample stayed one page. |
| Preserve report IDs, period dates, revisions, submission status, snapshots, workbook bytes and corrections | Implemented and tested | Compared original revision rows after upgrade and export, plus backup restore and correction tests. Existing files are read from their archived bytes. |
| Apply templates only to new revisions, never auto-submit, reopen for corrections | Implemented and tested | Draft state checked on save. Reopening and creating a later revision did not change the original. Submission requires explicit confirmation. |
| Before generation or sharing show dates, all four totals, issues, selected format and weekly setting | Implemented and tested | Verified in the Android preparation and preview captures. Draft guard and open record tests passed. |
| Review the generated file before sending where practical | Implemented and tested | Native Save a Copy files matched the stored bytes. Opened externally in Calc. The in-app preview is a summary and daily details, not a rendering of Excel pages. |
| Launch a spreadsheet application from the Windows preview button | Implemented and tested | The Windows integration test pressed Open in spreadsheet app and confirmed the saved file opened in LibreOffice Calc. |

### B15–B16 · Regression tests, samples and visual checks

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Workbook creation, optional employer and supporting layouts, weekly toggles and totals | Implemented and tested | Five employer/support layouts exercised in both modes. The separate private correction export is addressed under B6. |
| Individual details, message quantities, mileage, accepted, pending, denied, deleted, overlapping and partially included time | Implemented and tested | Independent workbook checks plus the underlying review and allocation tests passed. |
| Overnight, custom and irregular periods, leap year and month-end | Implemented and tested | Calendar boundary tests and date-specific generated workbooks passed. Nine-day example yielded 16:42:00 and 26.1 miles. |
| Over 24 hours, empty dates, long labels and large activity volume | Implemented and tested | 25:21:32 remained elapsed time. Empty February 2028 retained 29 dates. 300 one-minute entries retained all labels and totaled five hours. |
| Archived reports unchanged, backup and restore, Android and Windows exports | Implemented and tested | Platform evidence and database comparisons above. Native builds and final package qualification are separate. |
| Required schedule isolation and numerical reconciliation | Implemented and tested | Both exact test scenarios passed, including recorded, additional, combined and mileage figures, credited detail and supported totals. |
| Create, open and visually inspect five synthetic samples | Implemented and tested | Calc-rendered [one sheet](../release/1.1.0/Previews/combined-1.png), [optional clean workbook](../release/1.1.0/Previews/clean-1.png), [weekly subtotals](../release/1.1.0/Previews/clean-weekly-1.png), [irregular dates](../release/1.1.0/Previews/irregular-1.png) and [caregiver schedule](../release/1.1.0/Previews/caregivers-1.png) inspected. Supporting activity, mileage and scheduled-hours pages reviewed separately. |
| Verify final single-sheet export after the latest changes | Implemented and tested | Retested after all fixes using the signed APK and extracted Windows app. The saved workbook on each platform matched its own archived bytes. Default copies had one worksheet, four daily columns, no weekly rows and no private tabs. |

## A14 and B17 · Delivery checklist

| Requirement | Status | Evidence or remaining work |
|---|---|---|
| Version and build | Implemented and tested | 1.1.0+15 in pubspec, 1.1.0 in the app. APK inspection confirmed build 15 after 14. |
| Investigation, implementation summary, deviations and open limitations | Implemented and tested | Recorded in this review against all 14 and 17 sections. |
| Modified file list | Implemented and tested | See inventory below. |
| Migration and recovery approach | Implemented and tested | See storage notes below. No 1.0.8 data rewrite needed. |
| Automated test and independent workbook results | Implemented and tested | Exit codes and scope recorded above. Local test paths below. |
| Android upgrade and export results | Implemented and tested | Populated emulator upgrade, restart, save and exact old-row comparisons passed on the final signed package. |
| Final Android APK and verification | Implemented and tested | Signed local build 15 installed over the populated build 14 emulator, retained the same installation identity and survived restart. Rechecked exported bytes and midnight changes. |
| Windows application export results | Implemented and tested | Native integration test on the corrected source passed, including archive comparison and backup restore. |
| Windows x64 portable package and verification | Implemented and tested | Checked ZIP integrity, extracted executable and app.so against the build, launched twice in a separate Windows profile directory and checked database hashes and screens. |
| Sample workbooks and rendered previews | Implemented and tested | Local samples are listed below. They are synthetic test evidence and separate from the employer’s one-sheet file. |
| Screenshots of major screens | Implemented and tested | Release screenshots cover Home, Reports, export, preview, History, Schedule, Settings, payroll setup, rollover and the Windows save result. |
| User documentation, reporting instructions and safe upgrade guide | Implemented and tested | Updated README, the user guide and database notes. Checked the guide inside the Windows ZIP against the working copy. |
| Release integrity decision | Implemented and tested | Final local packages verified. No unresolved payroll mismatch, lost record or overwritten archive in these checks. Installation on personal devices and publication were outside this verification. |

## Storage and recovery notes

Version 1.0.8 and 1.1.0 use SQLite schema 9. The upgrade does not rebuild personal tables. Confirmed rule history and report options use the existing preferences payload. Rules change at a validated period boundary. A saved manual range stays available. The older anchor-only fallback applies only to installations without exact dates. Historical workbook bytes and snapshots remain attached to their original revision IDs. The old mass acceptance is disabled in normal opens. The historical repair test opts in explicitly. Restore validates the backup and workspace, writes a safety copy and replaces data transactionally.

**Before upgrading**, first create and privately retain a backup on each actual device through Settings → Backup and restore → Create backup. A Windows safety copy does not protect the phone. Use Update over the same signed Android app or extract a new Windows folder under the same account. Keep app data in place. Stop if Android requests uninstall or an existing installation unexpectedly opens first-time setup. Compare periods, totals, review counts and saved reports before confirming any recurring schedule. Routine updates do not require a restore. Restore replaces newer data, so preserve current records first.

## Source and evidence inventory

| Area | Files relative to the repository |
|---|---|
| Schedule and workbook engine added | lib/payroll.dart, lib/payroll_ui.dart, lib/payroll_workbook.dart |
| Data and review changes | lib/store.dart, lib/work.dart, lib/review_migration.dart, lib/backup.dart, lib/backup_ui.dart |
| Navigation, settings and practice | lib/main.dart, lib/dashboard.dart, lib/work_ui.dart, lib/mileage_ui.dart, lib/guidance.dart, lib/practice.dart |
| Reporting | lib/report_data.dart, lib/report_ui.dart, lib/xlsx.dart, lib/schedule_export.dart |
| Build | pubspec.yaml |
| Existing tests updated | test/dashboard_test.dart, test/report_test.dart, test/review_upgrade_test.dart, test/widget_test.dart |
| New verification | test/payroll_fixture.dart, test/payroll_test.dart, test/payroll_ui_test.dart, test/closeout_ui_test.dart, tool/verify_payroll.py |
| Guides and review | README.md, docs/USER_GUIDE.md, docs/DATABASE.md, docs/REQUIREMENTS_1.1.0.md, docs/VERIFICATION_1.1.0.md |

The [review materials](../release/1.1.0) include screenshots, workbook examples and print previews with fictional data. The native test helpers and test databases stay outside the release. Local logs under build include baseline110.log, full110c.log, full110d.log, full110e.log, deliver-all.log, analyze-deliver.log, apkdeliver110.log, windowsdeliver110.log and qa/personal110/win-release.log. A clean build may remove those logs.
