<!-- Copy of the Remember the Whippet spec, kept in sync with the Claude Doc:
     https://claude.ai/artifact/8NoMGA8jinLiGnZhuW3Hx3  (doc wins if they differ) -->

# RTM replacement app plan

 · 

## Goal

Build a native iOS app in SwiftUI that replaces Remember The Milk (RTM) for my own use. It covers only the features I use today. It has its own name and design and does not copy RTM's branding.

Working name: Remember the Whippet (RTW)

## Features in scope

These seven features cover everything I use in RTM today.

| Feature | What it does |
| --- | --- |
| Due views | Four built-in lists at the top of the sidebar: Due today, Due tomorrow, Due this week and All tasks. Due today is the main screen when the app opens. Each shows a count. Due today includes overdue tasks, below today's tasks within each priority. |
| Smart Add | Type one line and the parser fills in due date, priority, tags and repeat. Chips show what it understood as you type. |
| Due dates and priorities | Natural-language dates and priority 1, 2, 3 or none. |
| Tags | Any number of tags per task. There are no lists: tags and smart lists do that job. Tasks with no tags still show in the due views and All tasks. Each tag has a colour and an optional emoji (see Visual design). |
| Repeating tasks | Fixed schedule ("every") or relative to completion ("after"). Completing a task creates the next one. |
| Subtasks and notes | Subtasks are a simple checklist on the parent task: each item is a line of text with a tick, with no due date, priority or tags of its own. The task list shows checklist progress on the task’s card, such as 3/7. Any number of notes per task. |
| Smart lists and search | Saved queries shown like lists, plus a search bar using the same query language. |
| Completed-task log | Every completed task is added to the Completed tab of my Google Sheet. |

**App icon badge.** The red badge on the app icon shows how many incomplete tasks are due today or overdue, the same count as the Due today list. This needs badge permission only, with no alerts or sounds. The badge updates whenever a task changes. To roll over at midnight while the app is closed, the app schedules a silent local notification for 00:00 that carries only the new day's count (tasks due that day plus everything still overdue). I believe that works on current iOS, but it needs testing.

**Completed-task log.** Each completion is added as a row to the Completed tab of the Google Sheet (see Google Sheet: backup, Claude’s view and Inbox). Each row holds the completion date and time, task name, due date, priority, tags (plain names) and repeat rule. A row is only sent once the Undo window has passed, so an undone completion never reaches the log. If the sheet can’t be reached, for example when offline, rows wait in the app and are sent once it is back. This replaces the CSV files in an iCloud Drive folder.

## Features left out

These stay out of version 1. Any of them can come back later.
- 

Reminders and notifications
- 

Lists (tags and smart lists cover them)
- 

Sharing and shared lists
- 

Locations
- 

Time estimates
- 

Attachments
- 

Integrations (Gmail, calendar feeds, email-in)
- 

Themes

## Smart Add syntax

One line holds the task name plus optional tokens, in any order. Example: `Pay window cleaner ^fri !2 #home #money *every month`.

| Token | Meaning | Examples |
| --- | --- | --- |
| ^ | Due date, optional time | ^today, ^tomorrow, ^fri, ^3 jan, ^in 2 weeks, ^mon 9am |
| ! | Priority | !1, !2, !3 |
| # | Tag (new tags are created) | #work, #shopping |
| * | Repeat rule (see Repeat rules) | *daily, *every 2 weeks, *after 3 days |

Rules:
- 

Dates are read in UK format (day before month) and in the phone's time zone.
- 

A weekday means the next one, so `^fri` on a Friday means today.
- 

Unknown tokens stay in the task name, so nothing typed is lost.
- 

Chips under the field show what was parsed. Tapping a chip removes it.
- 

`RTM me to X` keeps its current meaning: due today, priority 2.

New tags: a `#name` that doesn't match an existing tag asks before creating it, since it might be a typo. I keep a small list of tags.

## Repeat rules

There are two kinds of repeat. When a repeating task is completed, the app creates the next occurrence and keeps the completed one in history.

| Kind | Next due date | Examples |
| --- | --- | --- |
| every | Next date on the fixed schedule after the current due date | *daily, *weekly, *every 2 weeks, *every month, *every mon, thu, *every month on the 1st, *every last fri |
| after | Completion date plus the interval | *after 3 days, *after 2 weeks, *after 1 month |

Rules:
- 

An overdue "every" task moves to the next date after its old due date, not after today. Missed dates catch up one at a time: a weekly task due Mon 7 Dec and completed Tue 15 Dec is next due Mon 14 Dec, so it stays overdue rather than jumping to Mon 21 Dec. That matches RTM, as far as I know (to check against an export).
- 

Rules are stored as structured data, close to iCalendar RRULE, so they can be shown, edited and tested.
- 

Postpone moves the current occurrence by one day without changing the rule.
- 

Subtasks and notes: when a task repeats, the checklist is copied with all ticks cleared. Notes stay on the completed task.

Decided: "every" tasks have no optional end (until a date, or a number of times).

## Smart list query language

Search and smart lists share one small query language. A smart list is a saved query with a name.

| Operator | Matches | Example |
| --- | --- | --- |
| due: | Due date or range | due:today, due:tomorrow, due:"this week", due:none |
| overdue | Incomplete and due before today | overdue |
| priority: | Priority | priority:1, priority:none |
| tag:none | Tasks with no tags | tag:none |
| tag: | Tag | tag:shopping |
| completed | Completed tasks (hidden by default) | completed AND due:"last week" |
| repeating | Has a repeat rule | repeating |
| has: | Has notes or subtasks | has:notes |
| free text | Words in the name or notes | window cleaner |

Combine with `AND`, `OR`, `NOT` and brackets. Plain words next to each other mean `AND`.

Starter smart lists:
- 

Due today: `due:today OR overdue`
- 

Due tomorrow: `due:tomorrow`
- 

Due this week: `due:"this week" OR overdue`

All tasks shows every task that isn't complete, including the next occurrence of each repeating task even when it is due in the future. These four are built in and can't be deleted. Other smart lists are my own.

**Sort order.** Every list sorts tasks by priority first (1, 2, 3, then none), then by due date with the latest first. So within each priority, tasks due today sit at the top, with yesterday's under them, then older ones. A task that has just fallen due always lands at the top of its priority group. Tasks with no due date come last within their priority. Name is the final tie-break. Due this week is the exception: it is grouped by day under day headings, earliest day first, and the sort order above applies within each day. Overdue tasks sit in an Overdue group at the top (my assumption about how RTM does it, to check). Due tomorrow shows only tasks due tomorrow, with no overdue tasks, so it previews what will be new tomorrow.

Decided: "this week" means the next 7 days from today.

## Data model

Five entities, stored with SwiftData and synced through CloudKit. CloudKit needs every relationship optional and has no unique constraints, so IDs are UUIDs and duplicates are merged in code.

| Entity | Fields | Relationships |
| --- | --- | --- |
| Task | id, name, due (date, optional), hasDueTime, priority (0 to 3), completedAt, postponeCount, checklist (items with text and done), createdAt, modifiedAt | tags, notes, repeat rule |
| Tag | id, name, colour, emoji (optional) | tasks |
| Note | id, body, createdAt | task |
| SmartList | id, name, query, sortOrder | none (the query is evaluated live) |
| RepeatRule | kind (every or after), frequency, interval, weekdays, monthDay, setPosition | task |

Subtasks are checklist items stored on the parent task, not separate tasks. Completed tasks are kept, not deleted.

## Visual design

The app looks plain and quiet: white cards on a light background, system font, one task per row, almost no chrome. Light and dark mode both follow the phone's setting.

[Mock-up in the doc: task list mock-up · Due today with four cards]

**Task cards.** Each task is a card with the name on the left and the due date right-aligned. A narrow colour flash on the card's left edge shows priority: red for 1, orange for 2, blue for 3, none for no priority. Due dates read as words where they can (Today, Tomorrow, Thu), and overdue dates are red. Tags show as small coloured chips under the name, only when a task has them.

**Swipe to complete.** Swipe a card right to mark it complete. A green tick shows as it slides, then the card leaves the list, and a short Undo toast appears. For a repeating task, the next occurrence takes its place. There is no swipe to postpone.

**Tag styles.** A Tags screen lets me edit each tag: rename it, pick a colour from the app palette below, and optionally pair it with one emoji. Chips show the emoji first, then the name, on the tag's colour, for example 🛒 shopping. The emoji is for display only: Smart Add, search and smart list queries use the plain name (`#shopping`, `tag:shopping`). A tag with no colour set shows grey.

**Colour palette.** One palette for the whole app. Priorities and status use fixed entries, and every entry is available for tags. A tag chip uses its colour as text on a 15% tint of the same colour. Backgrounds, cards and body text use the standard iOS system colours, so light and dark mode work without extra design.

| Colour | Hex | Fixed use |
| --- | --- | --- |
| Red | #E5484D | Priority 1, overdue dates |
| Orange | #F07A2B | Priority 2 |
| Amber | #E8B000 |  |
| Green | #3BA55C | Swipe-to-complete tick |
| Teal | #12A5A0 | App accent: buttons, selection, links |
| Blue | #3478F6 | Priority 3 |
| Indigo | #5B5BD6 |  |
| Purple | #9B51E0 |  |
| Pink | #E0569B |  |
| Brown | #A07050 |  |
| Grey | #8E8E93 | Default tag colour |

**App icon.** Option D, chosen: an original flat, front-on whippet face with a long narrow muzzle and folded rose ears. Two or three flat colours on a plain background, bold simple shapes, no gradients, readable at home-screen size. It is a new design, not modelled on RTM's cow logo or any other existing mark.

[Mock-up in the doc: icon options A to D · rough concepts, not final art]

This is a rough concept. Its colour is a placeholder, and it will be redrawn properly as final icon art.

## Mock-ups

These rough screens cover every feature in this doc, with the same example tasks throughout (today is Tue 15 Dec). Any feature added to the doc later gets a mock-up here too. Colours are placeholders for the palette above.

[Mock-up in the doc: mock-up · Smart Add and swipe to complete]

[Mock-up in the doc: mock-up · Due this week and task detail]

[Mock-up in the doc: mock-up · sidebar and tag editor]

[Mock-up in the doc: mock-up · Tags list and editing a task's tags, checklist and notes]

[Mock-up in the doc: mock-up · Due tomorrow and All tasks]

[Mock-up in the doc: mock-up · search and Settings]

[Mock-up in the doc: mock-up · saving and editing a smart list]

[Mock-up in the doc: mock-up · app icon badge and completed-task log]

## Google Sheet: backup, Claude’s view and Inbox

A Google Sheet in Tilly’s Drive holds a full copy of my tasks. Claude reads it to see what is due, upcoming and done, and adds tasks to its Inbox tab. With Google Sheets’ version history it is also my backup.

| Tab | Holds | Written by |
| --- | --- | --- |
| Tasks | Every task, open and completed: name, due date, priority, tags, repeat, checklist, notes, status and ids | The app, a full copy each sync |
| Completed | One row per completion: date and time, name, due date, priority, tags, repeat | The app, rows only added |
| Tags | Name, colour, emoji | The app |
| Smart lists | Name, query, order | The app |
| Inbox | Time added, task in Smart Add syntax, status (new or collected), time collected | Claude adds rows; the app marks them collected |
| Sync | Last sync time and app version | The app |

**How the app connects.** An Apps Script attached to the sheet, published as a web app, is the only thing the app talks to, so the app needs no Google sign-in. In Settings I paste the script’s web address and a secret key once. The app keeps them in the iPhone Keychain, never in the code. Anyone with both could read my tasks.

**Writing.** About 10 seconds after a change, and when the app opens or goes to the background, the app sends a full copy of everything. The script replaces the Tasks, Tags and Smart lists tabs and adds new completions to Completed. If the phone is offline, it tries again later.

**Inbox.** Claude adds a row to the Inbox tab with the task in Smart Add syntax, for example `Feed the dog ^today *after 1 day`, so it can set the due date, priority, tags and repeat. A line with no due date is due on the day Claude added the row, not the day the app collects it. When the app opens or I pull to refresh, it collects new rows as Inbox tasks, then tells the script which rows it took, and the script marks them collected. Inbox tasks stay out of every view and the badge until I confirm them. An Inbox section sits at the top of Due today, with an Inbox entry in the sidebar. I tap a task to edit it, Confirm moves it into my tasks, and Confirm all moves every one.

**Claude’s side.** Claude uses the Google Sheets connector to read the tabs and add Inbox rows. It never calls the script.

**Backup and restore.** Google Sheets keeps version history (File › Version history), so an earlier state can be got back. Restore from sheet in Settings rebuilds the app from the Tasks, Tags and Smart lists tabs, only after I confirm. The copy is as fresh as the last sync.

[Mock-up in the doc: mock-up · Inbox on Due today and the Google Sheet in Settings]

To check while building: how often Google saves a version, and Apps Script’s usage limits (believed far above one person’s use). Publishing the script is a one-off step I do by hand.

## Architecture

The app is SwiftUI with SwiftData, synced through CloudKit in my private iCloud database. There is no server and no subscription.

[Mock-up in the doc: architecture · iPhone app, CloudKit, two ways for Claude to add tasks]

The highlighted core package holds the riskiest logic and has no UI, so it can be unit tested before the app exists. Installs go through TestFlight.

## Build and delivery

To start with, I install builds on my phone by hand from Xcode. The automated pipeline further down comes later. Either way, I never read code: I review each feature by trying it in the Preview app.

**Two apps.** Remember the Whippet is my daily app with my real tasks. RTW Preview is a separate copy with its own name, a differently coloured icon and its own storage filled with sample tasks. It installs alongside Remember the Whippet, so a buggy preview can’t touch my real list. A button in Preview copies my real tasks in for testing, one way only. I believe both apps would share my real iCloud data unless Preview gets its own storage container; to confirm.

[Mock-up in the doc: mock-up · Todo List and Todo Preview installed side by side]

**Manual for now.**
- 

I keep refining the spec in this doc, from anywhere. Claude keeps a copy in the repo as `docs/spec.md` and updates it whenever the spec changes.
- 

Claude Code on the Mac mini writes each feature in the app’s repo there. It uses Xcode’s MCP server (Xcode 26.3 or later, turned on in Xcode > Settings > Intelligence) to build the app and run the tests in the simulator, and fixes any errors before it’s done. Xcode doesn’t need to be open (tested 19 Dec): only the Mac mini awake with the Claude desktop app running.
- 

Claude Code commits straight to main and pushes. The commit message holds the plain-words checklist: which part of the spec it covers and what to try.
- 

Whenever I want, I pick the RTW Preview scheme in Xcode, select my iPhone and press Run (⌘R), then try the checklist.
- 

When I’m happy, I pick the Remember the Whippet scheme and press ⌘R to update my daily app. If something’s wrong, I tell Claude Code and the fix is another commit.

To confirm: how long a build installed this way keeps working before it needs reinstalling. I believe it’s about a year with a paid developer account.

### Later: automated pipeline

[Mock-up in the doc: build and delivery · spec to phone in six steps, with the TestFlight update]

- 

**Code.** The app lives in a GitHub repo. Claude Code on the Mac mini writes each feature and opens one pull request per feature.
- 

**Check.** Before opening the PR, Claude builds the app, runs the tests and takes simulator screenshots on the Mac mini through Xcode’s MCP server (Xcode 26.3 or later, turned on in Xcode > Settings > Intelligence).
- 

**Preview build.** Xcode Cloud builds each PR as RTW Preview and sends it to an internal TestFlight group, so I try the real app before anything merges.
- 

**PR description.** A checklist in plain words, with no code to read: which part of the spec it covers, with links to the matching mock-ups; what to try on the phone; the simulator screenshots; and test results as pass or fail lines.
- 

**My review.** I work through the checklist on my phone. If it’s right, I approve on GitHub or tell Claude “ship it” and Claude merges. If not, I tell Claude what’s wrong and the next preview build fixes it.
- 

**Ship.** Merging to main starts the release build in Xcode Cloud, which reaches my phone through TestFlight as a normal update. The Apple Developer Program includes 25 Xcode Cloud compute hours a month, which should cover this app.
- 

**Protecting my data.** Any change to how tasks are stored needs an automated test showing existing tasks survive the update. That test must pass before a preview build goes out.

To confirm: that Xcode Cloud can send pull request builds to internal TestFlight, whether internal TestFlight builds skip App Review, how long each build lasts before it expires, and how TestFlight’s automatic updates setting behaves.

## Decisions made while building

These choices were made while building milestones 1 to 4. Where one differs from the plan above, the app follows this table.

| Milestone | Area | Decision |
| --- | --- | --- |
| 1 | Core logic | The core logic lives in the app’s own code, not a separate Swift package. It has the same unit tests and is simpler to set up in Xcode. |
| 2 | Two apps | Bundle IDs are eu.paulrobinson.rememberthewhippet and eu.paulrobinson.rememberthewhippet.preview. Home-screen names are RTW and RTW Preview. |
| 2 | Two apps | RTW Preview keeps its data apart by using its own iCloud container, so it can never touch my real tasks. |
| 2 | Data model | A task’s repeat rule and checklist are stored as JSON on the task, so their shape can grow without a data migration. |
| 2 | Sync | Tasks sync when the app opens or comes to the front. There is no background sync yet. |
| 2 | Builds | Pressing Run in Xcode installs the release build without the debugger, so the app runs at full speed. Tests still use the debug build. |
| 2 | RTM import | RTM’s export is a JSON file. The import is in Settings. By default it brings in open tasks only (119 in my export). “Include completed tasks” adds the history (about 16,000 tasks). “Clear existing tasks first” is for the switch-over import. This answers the Completed history open decision. |
| 2 | RTM import | RTM’s own Inbox and Sent lists don’t become tags; any other list does. Tags take the nearest palette colour. Notes go on the open task in their series. |
| 2 | RTM import | Smart lists are translated into the query language, for example dueBefore:tomorrow becomes (due:today OR overdue). A repeat RTW can’t represent comes in without a repeat, and the import summary names it. |
| 3 | Smart Add | Smart Add opens from + as a sheet at half height, so the list stays visible behind it. |
| 3 | Smart Add | When a line holds tags that don’t exist yet, one question covers them all: Create and add, or Edit the line. |
| 3 | Tags | The Tags screen opens from the sidebar (Tags › Edit tags), not from Settings. It shows how many open tasks use each tag. |
| 3 | Tags | A tag name is one lower-case word and not just numbers. Renaming a tag to a name already in use is refused. Deleting a tag takes it off its tasks; the tasks stay. |
| 3 | Tags | The emoji field keeps one emoji; typing another replaces it. |
| 3 | Task detail | A task’s tags, checklist and notes are all edited on the task screen. See the mock-up of the Tags list and task editing. |
| 3 | Swipe to complete | The Undo toast shows for about 4 seconds. |
| 4 | Smart lists | Smart lists sit in the sidebar under the built-in views, each with its count. Each has Edit and Delete in its menu, and swiping one left in the sidebar deletes it. Deleting a smart list never touches tasks. |
| 4 | Search | Search opens from the sidebar or the magnifying glass. It shows the number of matches, says when completed tasks are hidden, and explains a query it can’t read. Save as smart list asks for a name. |
| 4 | Lists | Every list shows its task count under its title. |
| 4 | Completed-task log | Dates in the CSV look like 2026-12-15 13:42, so Numbers and Excel read them as dates. Tags are separated by spaces. A row is written 6 seconds after a completion, once the Undo toast has gone. |
| 4 | Completed-task log | Each app keeps its own folder choice on each device, so RTW Preview logs only if I pick a folder for it too. After a failed write, rows wait until the next completion or the next time the app opens. Stop logging in Settings turns it off. |
| 4 | RTW Preview | The sample data includes the two smart lists from the mock-ups: Top priority and No due date. |
| After 4 | Installing | I use Remember the Whippet for real from 19 Dec 2026, installed from Xcode, and keep doing so. There is no TestFlight or App Store build, since the app is only for me and will keep changing. My tasks stay in iCloud’s development store, so they never need moving. This replaces the TestFlight build and the fresh RTM import in milestone 5, and the automated pipeline needs a new plan without TestFlight. |

## Open decisions
- 

**How Claude adds tasks.** "RTM me to X" works today by driving RTM's website in Chrome, so it breaks when RTM goes. Options:
- 

A small web page using CloudKit JS on my private database. Claude keeps adding tasks from Chrome with Smart Add. My preferred option, but it needs a check that CloudKit JS sign-in works in Chrome.
- 

An App Intent that accepts a Smart Add line, run through Shortcuts or Siri. This needs my phone, so Claude can't use it on its own.

Decided: the Google Sheet route, with tasks landing in an Inbox in the app first (see Google Sheet: backup, Claude’s view and Inbox).
- 

**Migrating from RTM.** I believe RTM can export my data, but I haven't checked that or what format it uses. Check what the export includes (lists, tags, repeats, subtasks, notes, completed history), then write a one-off importer. Each RTM list becomes a tag.
- 

**Completed history.** Import all completed tasks, or only open ones?
- 

**App name.**
- 

**Minimum iOS version.** Proposed: the current release only, since it's just for my phone.
- 

**Mac app later?** SwiftUI and CloudKit make this cheap, but it's out of scope for version 1.

## Milestones

Each milestone ends with something I can try on my phone, except the first, which ends with passing tests.
- 

**Core logic.** Smart Add parser, date handling, repeat rules and query engine, in a Swift package with unit tests.
- 

**Basic app.** Data model, CloudKit sync, due views, All tasks, task detail, complete and postpone. The RTM importer is built here too, so I work with real data from the start. Both apps, Remember the Whippet and RTW Preview, are set up here, and builds go to my phone by hand from Xcode. The automated pipeline comes after milestone 5.
- 

**Smart Add bar.** Live parsing chips, tags with colours and emoji, subtasks, notes and swipe to complete.
- 

**Smart lists and search.** Saved queries, the search bar, repeats running end to end, the completed-task log.
- 

**Switch over.** a fresh RTM import that clears all test data and loads my live tasks one last time before I use the app for real, the route for Claude to add tasks, TestFlight build. Run both apps side by side for two weeks, then cancel RTM.

### Extra feature: add tasks by voice through Claude

I say a task to Claude voice when I remember it, and it lands in the app.
- 

Claude adds a row to a Google Sheet inbox: the task in Smart Add syntax (for example `Buy coffee ^today !2`) and the time added.
- 

An Apps Script on the Sheet, published as a web app with a secret key, returns new rows and clears them, so the app needs no Google sign-in. On launch and on refresh, the app calls it, reads new rows, parses each with the Smart Add parser, adds them to the Inbox, and marks those rows collected.
- 

Later option: a small connector for the app so Claude adds tasks directly, with no Sheet in between.

[Mock-up in the doc: mock-up · adding a task by voice through the Sheet inbox]
