# Apps Script for the RTW tasks sheet

`Code.gs` runs inside the **RTW tasks** Google Sheet in Tilly's Drive. The app is its only caller:

| Action | What it does |
| --- | --- |
| `sync` | Replaces the Tasks, Tags and Smart lists tabs with the app's copy, adds new rows to Completed (never twice), updates Sync |
| `inbox` | Returns Inbox rows whose status is empty or `new`, giving each an ID the first time |
| `ack` | Marks those rows `collected` with the time |
| `restore` | Returns the JSON column of Tasks, Tags and Smart lists |

Every request carries the secret key; a wrong key is refused.

## Setting it up (once)

1. Open the **RTW tasks** sheet, then **Extensions › Apps Script**.
2. Replace the contents of `Code.gs` with this folder's `Code.gs`, and save (⌘S).
3. Pick `setUp` in the function menu and press **Run**. Allow access when asked (Tilly's account). It shows the secret key; copy it.
4. **Deploy › New deployment**, type **Web app**. Execute as: **Me**. Who has access: **Anyone**. Press **Deploy** and copy the web app URL (ends in `/exec`).
5. In Remember the Whippet: **Settings › Google Sheet**, paste the URL, press Return, then the key, press Return.
6. Pull down on Due today, or press **Sync now**. The Tasks tab fills in.

## After changing Code.gs

Paste the new code, save, then **Deploy › Manage deployments ›** edit the deployment › **Version: New version** › **Deploy**. The URL stays the same.

## For Claude: adding a task

Add a row to the **Inbox** tab: column A the time added, column B the task in Smart Add syntax, for example `Feed the dog ^today *after 1 day #home !2`. Leave Status, Collected and ID empty. The app collects it into its Inbox the next time it opens or is refreshed.
