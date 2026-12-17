# Using Rachael’s Timeclock

## Updating from 1.0.8 or 1.1.0

1. On each device, open **Settings → Backup and restore → Create backup**. Save the file privately somewhere separate and accessible. Record your current dates, time, mileage and review count. A Windows backup covers only the Windows records.
2. On Android, open the signed **Rachael’s Timeclock 1.1.1** APK and choose **Update**. Stop if asked to uninstall or if Android rejects the update. Never clear app storage to make it work.
3. On Windows, close Timeclock, extract the whole 1.1.1 ZIP into a new folder and launch **RachaelsTimeclock.exe** under the same Windows account. Keep the DLLs and data folder next to the executable.
4. Check Home, History and your previously saved reports. If first-time setup appears unexpectedly, or records appear missing, stop and keep both the data and backup intact. A routine update needs no restore. Restoring replaces current records.

## Get started

New users enter a name, optional employer, first and last pay-period dates, communication estimates and appearance. Use the same start and end for a single day. Existing users retain saved dates. **Settings** lets you change one category and choose **Save settings**.

## Confirm your pay schedule

On Home, tap **Confirm pay schedule**, or open **Settings → Pay-period configuration**. Choose how often pay periods start, the rules for those starts and the first date the rule applies. Check the preview, choose **Save pay schedule** and confirm. No need to reenter a recurring schedule each payday.

- For a period that runs from December 12 to January 5, followed by January 6 to 11, choose **Other monthly start dates**, enter **6, 12**, and choose December 12 as the first start. Check the displayed dates against your employer’s calendar. More than two starts are supported.
- For missing dates such as February 31, choose the last day of the month or skip that start. Skipping extends the previous period until the next available start. If two starts would coincide, change the rule.
- For irregular dates, choose **Enter individual periods** and add consecutive ranges. Only entered dates appear. Use **Add payroll dates** when the schedule runs out.
- Choose **Keep saved dates and start…** to begin after the saved period. Future changes must start at a period boundary. Read the confirmation before replacing a manual selection. Schedule changes leave past reports and review decisions intact.

Home switches to the new period automatically. A running session continues and time is divided at midnight. **Today’s hours** covers today only. Tap **Current pay period** for the daily breakdown. The reminder for work outside a known schedule lets you check older dates without guessing their pay periods.

**History** offers Today, Pay period and All history. Choose a filter and tap a date to see matching entries. Summary figures cover the whole day. Use previous, next, the date list or **Find by work date** in History and Reports. **Return to current period** takes you back. Browsing leaves Home unchanged.

Try **Learn with practice records**, or open **Help and learning** from Settings later. The practice workspace has its own sample work, mileage, schedules and reports. Use **Exit practice** to return to your actual records. Practice exports display a practice label.

## Record and review work

- In **Timeclock**, tap **Clock In** when you begin and **Clock Out** when you finish. Closing the app leaves the timer running. Timeclock shows when you started and flags sessions that continue past midnight or reach 16 hours.
- If you already finished, tap **Edit open session**, enter the actual end date and time, and choose **Save session**. You can also correct the start time and leave the end blank to keep the timer running.
- **Today’s hours** updates as you work and shows the time credited to the current date. The daily total starts fresh at midnight. If Home prompts you to review an entry, open it and correct the time or confirm how much to count.
- Tap **Batch texts**, choose received or sent, and enter how many work texts you handled. Enter 1 for a single text. Choose how much was already counted and use **Undo** if the batch was entered by mistake.
- Use **Phone Call**, **Email**, or **Other Work** to record those activities.
- Use **Add forgotten work** to enter an interval or a duration. If you enter only a duration, specify whether any of it was already counted. Choose **Needs review** if you are unsure.
- Tap **Mileage** to record the distance or both odometer readings. Add travel time separately if it was work time.
- Open **History**, select a date, and tap an item to correct it or add notes. Clock-in and clock-out notes can be edited separately. Use the standard phone keyboard microphone if your device offers it. Leave out names or details about clients and the contents of messages.
- Use **Review My Day** to check your sessions, notes, communications and mileage. The final step previews what will count. **Complete review** accepts the date’s pending entries together, keeps any recorded overlap adjustments, and updates the total. Check durations without an overlap choice before accepting them because they count in full. Entries with missing or invalid times can be corrected from the final step. You can also select a date in **History** and tap **Review this day**.

### What needs attention

**Accepted** means you have verified the entry. For a duration, choose **Already included**, **Outside recorded time**, or **Partially included** to say how much to count. A later clock-out leaves that choice alone. If a newly added session covers time that was previously separate, use **Edit** to adjust that duration.

**Needs review** keeps an entry out of working time until you resolve it. Open an activity and choose **Accept** to use its saved allocation, or **Edit** to correct it. A duration with no allocation counts in full on acceptance. Choose **Needs review** to return an accepted entry to the list. **Delete** asks for confirmation and keeps the correction history.

Home shows the date of each unresolved activity, including earlier days. **Reviewed today** applies to today. Optional summaries are under **Today’s activity**. Schedule and pay-period reminders have their own actions.

## Build a caregiver schedule

Open **Schedule → Caregivers** and add a display name and color. Select a date, tap **Add shift**, and choose times and a caregiver. A shift ending earlier on the clock than it starts continues into the next day. Unassigned shifts remain visible. If you repeat shifts or copy a week, read the preview before saving. Copies of shifts assigned to inactive caregivers appear as unassigned. An overnight shift contributes planned hours on each day it touches. Tap a saved shift to reassign, change, copy or cancel it.

Tap **Start Scheduling Work** to time your own work. Tap **Stop Scheduling Work** when you finish, then add an optional note. If you are also clocked in, overlapping time counts once. Planned caregiver shifts stay in Schedule. Select a date in the week you want, then use **Export Weekly Schedule** at the top of Schedule. Review the dates and choose **Save a Copy** to save the separate Excel schedule.

## Prepare and share a timesheet

1. Open **Reports** and check the dates. **Awaiting submission** includes past periods with work or mileage even if you never generated a file. **Custom report dates** changes only this report.
2. Choose **Export Timesheet**. Check time worked, mileage, outstanding items and active timers. Resolve open entries before submitting. A draft can be previewed. Add employee comments only if suitable for the employer.
3. Tap **Preview Timesheet**. This saves a revision in Reports. Expand **Daily timesheet** to check the details.
4. **Save a Copy** writes the Excel file to your chosen folder. On Windows, **Open in spreadsheet app** opens the saved copy. **Email or Share Timesheet** opens your sharing options. Choose the recipient and send from your mail app.
5. Only after sending, use **Mark as Submitted** and confirm. If records change later, check the archived original, choose **Reopen for corrections** and prepare a new revision. Older files stay under **Saved reports** or **Reports from other periods**.

### Reading the employer sheet

The default **Timesheet for employer** has one tab. At the top are period time, mileage, recorded time and additional time. The daily columns are Date, Time worked, Time details and Business miles. Each detail starts with its contribution to the total. For example, 21 texts at two minutes each contribute **0:42:00**. Already included activities show zero extra time. A partial entry shows the amount counted and the portion already included. Mileage is separate from work time.

To restore the old view, use **Settings → Reporting preferences → Original timesheet**, turn on **Include weekly subtotals** and save. The week starts under **Calendar and workweek**. Changing it leaves payroll dates intact.

**Other formats** offers supporting reports and the older workbook. Supporting reports can include internal notes. The extra-tab workbook can include trip notes if you opt in. Check all labels, notes and comments before sharing. Keep the separate **Private correction report** private.

## Export a detailed work breakdown

In **Reports**, check the same dates you would use for a timesheet. Tap **Export Detailed Breakdown** to preview and archive a separate one-sheet Excel file. Each line shows the date, activity, time counted and description. Overnight sessions split at midnight. A zero beside an included activity means its time is already counted elsewhere. Mileage stays on the regular timesheet.

**Check your work and clock notes before sharing.** Use **Save a Copy** or **Email or Share Breakdown**. Resolve open timers or entries needing review and export again if you see Draft. Open a previous copy by choosing **Detailed Work Breakdown** under **Saved reports** or **Reports from other periods**. A breakdown never submits or reopens the timesheet.

## Back up and restore

The previous historical review adjustment is never repeated. Version 1.1.1 includes saved breakdowns in backups and accepts older personal backups. Keep a separate pre-update copy and avoid opening upgraded records with an older app. A pre-update backup shown for an earlier upgrade is a historical copy. Create a fresh backup before replacing any records.

1. Open **Settings → Backup and restore → Create backup**.
2. Save the file somewhere you can access if your phone is lost. Backups are unencrypted and can contain private notes and reports.
3. To recover records, choose **Restore from a file**, select a backup, and check the date and record counts. Confirm only when you want to replace the current workspace.
4. The app saves a safety copy before replacement. Use **Save the safety copy** if you need to keep or restore the previous records. Keep a separate copy if you expect to restore more than once.

Use **Settings → Security · App lock** to set a six-digit PIN and optionally enable biometrics on a supported phone or Windows Hello on a Windows computer. PIN and biometric settings belong to the current installation. If you forget the PIN and cannot use device authentication, an independently saved backup can be restored into a fresh installation.
