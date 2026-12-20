/**
 * Remember the Whippet: the Google Sheet's side of the sync.
 *
 * The app is the only caller. It sends a full copy of its data ("sync"), collects new Inbox
 * rows ("inbox", then "ack"), and reads its copy back ("restore"). Claude never calls this
 * script: it reads the tabs and adds Inbox rows with the Google Sheets connector.
 *
 * Setup, once:
 *   1. Run setUp() from the editor. It makes the tabs and a secret key, and shows the key.
 *   2. Deploy > New deployment > Web app. Execute as: Me. Who has access: Anyone.
 *   3. In the app: Settings > Google Sheet, paste the web app URL and the key.
 */

const TABS = {
  tasks: 'Tasks',
  completed: 'Completed',
  tags: 'Tags',
  smartLists: 'Smart lists',
  inbox: 'Inbox',
  sync: 'Sync',
};
const INBOX_HEADER = ['Added', 'Task', 'Status', 'Collected', 'ID'];
const SYNC_HEADER = ['Last sync', 'App', 'Tasks'];

function setUp() {
  const props = PropertiesService.getScriptProperties();
  let key = props.getProperty('SECRET');
  if (!key) {
    key = Utilities.getUuid();
    props.setProperty('SECRET', key);
  }
  inboxSheet_();
  sheet_(TABS.sync, SYNC_HEADER);
  const msg = 'Secret key for the app: ' + key;
  Logger.log(msg);
  try { SpreadsheetApp.getUi().alert(msg); } catch (e) { /* run from the editor without a UI */ }
}

function doPost(e) {
  let req;
  try {
    req = JSON.parse(e.postData.contents);
  } catch (err) {
    return reply_({ ok: false, error: 'Unreadable request' });
  }
  const secret = PropertiesService.getScriptProperties().getProperty('SECRET');
  if (!secret || req.key !== secret) return reply_({ ok: false, error: 'Wrong key' });

  const lock = LockService.getScriptLock();
  if (!lock.tryLock(30000)) return reply_({ ok: false, error: 'The sheet is busy. Try again.' });
  try {
    switch (req.action) {
      case 'sync': return reply_(sync_(req));
      case 'inbox': return reply_(inbox_());
      case 'ack': return reply_(ack_(req.ids || []));
      case 'restore': return reply_(restore_());
      default: return reply_({ ok: false, error: 'Unknown action' });
    }
  } catch (err) {
    return reply_({ ok: false, error: String(err) });
  } finally {
    lock.releaseLock();
  }
}

function reply_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

/** A tab with this name, made if missing, with its header row set and frozen. */
function sheet_(name, header) {
  const ss = SpreadsheetApp.getActive();
  let s = ss.getSheetByName(name);
  if (!s) s = ss.insertSheet(name);
  if (header) {
    if (s.getMaxColumns() < header.length) s.insertColumnsAfter(s.getMaxColumns(), header.length - s.getMaxColumns());
    s.getRange(1, 1, 1, header.length).setValues([header]).setFontWeight('bold');
    s.setFrozenRows(1);
  }
  return s;
}

/** Writes rows as plain text, so nothing becomes a date, a number or a formula. */
function writeRows_(s, startRow, rows, width) {
  if (!rows.length) return;
  const range = s.getRange(startRow, 1, rows.length, width);
  range.setNumberFormat('@');
  range.setValues(rows.map(r => r.map(v => (v === null || v === undefined) ? '' : String(v))));
}

/** Replaces a tab's rows with the app's copy. */
function replaceTab_(name, table) {
  const s = sheet_(name, table.header);
  const last = s.getLastRow();
  if (last > 1) s.getRange(2, 1, last - 1, s.getMaxColumns()).clearContent();
  writeRows_(s, 2, table.rows, table.header.length);
}

function sync_(req) {
  replaceTab_(TABS.tasks, req.tasks);
  replaceTab_(TABS.tags, req.tags);
  replaceTab_(TABS.smartLists, req.smartLists);

  // Completed is only ever added to. A row already there (same ID) is not added twice.
  const c = sheet_(TABS.completed, req.completed.header);
  const idCol = req.completed.header.indexOf('ID');
  const have = new Set();
  if (c.getLastRow() > 1 && idCol >= 0) {
    c.getRange(2, idCol + 1, c.getLastRow() - 1, 1).getValues().forEach(r => have.add(String(r[0])));
  }
  const fresh = req.completed.rows.filter(r => !have.has(String(r[idCol])));
  writeRows_(c, c.getLastRow() + 1, fresh, req.completed.header.length);

  const s = sheet_(TABS.sync, SYNC_HEADER);
  writeRows_(s, 2, [[req.syncedAt, req.app, req.tasks.rows.length]], SYNC_HEADER.length);
  inboxSheet_();
  return { ok: true, completedAdded: fresh.length };
}

function inboxSheet_() {
  const ss = SpreadsheetApp.getActive();
  return ss.getSheetByName(TABS.inbox) || sheet_(TABS.inbox, INBOX_HEADER);
}

/** New Inbox rows: a task, and a status that is empty or "new". Gives each an ID the first time. */
function inbox_() {
  const s = inboxSheet_();
  const n = s.getLastRow() - 1;
  if (n < 1) return { ok: true, rows: [] };
  const values = s.getRange(2, 1, n, INBOX_HEADER.length).getValues();
  const rows = [];
  values.forEach((r, i) => {
    const line = String(r[1]).trim();
    const status = String(r[2]).trim().toLowerCase();
    if (!line || (status && status !== 'new')) return;
    let id = String(r[4]).trim();
    if (!id) {
      id = Utilities.getUuid();
      s.getRange(i + 2, 5).setNumberFormat('@').setValue(id);
    }
    if (!status) s.getRange(i + 2, 3).setValue('new');
    // When Claude added the row, so the app can count ^tomorrow and similar from then.
    // A typed "yyyy-MM-dd HH:mm" may have become a date in the sheet; send that with its offset.
    const a = r[0];
    const added = a instanceof Date
      ? Utilities.formatDate(a, Session.getScriptTimeZone(), "yyyy-MM-dd'T'HH:mm:ssXXX")
      : String(a).trim();
    rows.push({ id: id, line: line, added: added });
  });
  return { ok: true, rows: rows };
}

/** Marks collected rows, keeping them as a record. */
function ack_(ids) {
  const s = inboxSheet_();
  const n = s.getLastRow() - 1;
  if (n < 1 || !ids.length) return { ok: true };
  const want = new Set(ids.map(String));
  const now = Utilities.formatDate(new Date(), Session.getScriptTimeZone(), 'yyyy-MM-dd HH:mm');
  s.getRange(2, 5, n, 1).getValues().forEach((r, i) => {
    if (want.has(String(r[0]))) s.getRange(i + 2, 3, 1, 2).setNumberFormat('@').setValues([['collected', now]]);
  });
  return { ok: true };
}

/** The JSON column of a tab: the full records the app stored there. */
function jsonColumn_(name) {
  const s = SpreadsheetApp.getActive().getSheetByName(name);
  if (!s || s.getLastRow() < 2) return [];
  const header = s.getRange(1, 1, 1, s.getLastColumn()).getValues()[0];
  const col = header.indexOf('JSON');
  if (col < 0) return [];
  return s.getRange(2, col + 1, s.getLastRow() - 1, 1).getValues().map(r => String(r[0])).filter(v => v);
}

function restore_() {
  return {
    ok: true,
    tasks: jsonColumn_(TABS.tasks),
    tags: jsonColumn_(TABS.tags),
    smartLists: jsonColumn_(TABS.smartLists),
  };
}
