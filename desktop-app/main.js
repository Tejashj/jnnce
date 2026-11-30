/**
 * PharmaLead AI - Electron 45 Desktop Operations Application
 *
 * - Embeds Manager Command Center UI (http://localhost:3000 in dev, or built static
 *   UI / local operations reconciliation console fallback when Next.js is not booted).
 * - Monitors live health of FastAPI (:8000) and Next.js (:3000) and pushes status to UI.
 * - Watches a configurable local Dropzone folder (default ~/PharmaLead_Dropzone)
 *   via `chokidar` for hospital CSVs, Excel stockist sheets, and visiting card/invoice images.
 * - Supports one-click seeding of `sample_dropzone/` demo files into the watched folder.
 * - Listens to backend/Firestore live alerts and triggers native Windows/macOS notifications.
 */

const fs = require("fs");
const os = require("os");
const path = require("path");
const { app, BrowserWindow, Notification, dialog, ipcMain } = require("electron");
const chokidar = require("chokidar");

const {
  classifyDropzoneFile,
  parseDropzoneSpreadsheet,
} = require("./dropzoneParser");

const API_BASE_URL = process.env.PHARMALEAD_API_URL || "http://localhost:8000";
const WEB_DEV_URL = process.env.PHARMALEAD_WEB_URL || "http://localhost:3000";
const DEFAULT_DROPZONE = path.join(os.homedir(), "PharmaLead_Dropzone");
const SAMPLE_DROPZONE_DIR = path.join(__dirname, "sample_dropzone");

let mainWindow = null;
let reconciliationWindow = null;
let watcher = null;
let currentDropzoneDir = DEFAULT_DROPZONE;

const reconciliationState = {
  dropzoneDir: DEFAULT_DROPZONE,
  watcherActive: false,
  processedFiles: [],
  malformedRows: [],
  recentAlerts: [],
};

const serviceStatus = {
  backendOnline: false,
  webOnline: false,
  apiUrl: API_BASE_URL,
  webUrl: WEB_DEV_URL,
  checkedAt: null,
};

const seenAlertIds = new Set();
const recentEventTimestamps = new Map();
let alertPollTimer = null;

function ensureDir(dirPath) {
  if (!fs.existsSync(dirPath)) {
    fs.mkdirSync(dirPath, { recursive: true });
  }
}

function broadcastToWindows(channel, payload) {
  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send(channel, payload);
  }
  if (reconciliationWindow && !reconciliationWindow.isDestroyed()) {
    reconciliationWindow.webContents.send(channel, payload);
  }
}

function showNativeNotification(title, body, alertPayload = null) {
  if (Notification.isSupported()) {
    const notif = new Notification({
      title,
      body,
      urgency: "critical",
    });
    notif.show();
  }
  if (alertPayload) {
    reconciliationState.recentAlerts.unshift(alertPayload);
    reconciliationState.recentAlerts = reconciliationState.recentAlerts.slice(0, 25);
    broadcastToWindows("alerts:live-event", alertPayload);
  }
}

async function isUrlReachable(url, timeoutMs = 1500) {
  try {
    const resp = await fetch(url, { signal: AbortSignal.timeout(timeoutMs) });
    return resp.ok || resp.status < 500;
  } catch {
    return false;
  }
}

async function checkServicesHealth() {
  const [backendOnline, webOnline] = await Promise.all([
    isUrlReachable(`${API_BASE_URL}/health`),
    isUrlReachable(WEB_DEV_URL),
  ]);
  serviceStatus.backendOnline = backendOnline;
  serviceStatus.webOnline = webOnline;
  serviceStatus.checkedAt = new Date().toISOString();
  broadcastToWindows("services:status", serviceStatus);
  return serviceStatus;
}

async function uploadCleanBatch(cleanRows) {
  const response = await fetch(`${API_BASE_URL}/api/leads/ingest-batch`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ leads: cleanRows }),
  });
  if (!response.ok) {
    const errText = await response.text();
    throw new Error(`Batch ingest failed (${response.status}): ${errText}`);
  }
  return response.json();
}

async function uploadOcrImage(filePath) {
  const buffer = fs.readFileSync(filePath);
  const fileName = path.basename(filePath);
  const ext = path.extname(fileName).toLowerCase();
  const mime = ext === ".png" ? "image/png" : "image/jpeg";

  const formData = new FormData();
  formData.append("file", new Blob([buffer], { type: mime }), fileName);

  const response = await fetch(`${API_BASE_URL}/api/leads/ingest-ocr`, {
    method: "POST",
    body: formData,
  });
  if (!response.ok) {
    const errText = await response.text();
    throw new Error(`OCR ingest failed (${response.status}): ${errText}`);
  }
  return response.json();
}

async function handleDropzoneFile(filePath) {
  const now = Date.now();
  const lastSeen = recentEventTimestamps.get(filePath) || 0;
  if (now - lastSeen < 1000) {
    return;
  }
  recentEventTimestamps.set(filePath, now);

  const fileName = path.basename(filePath);
  const kind = classifyDropzoneFile(filePath);
  if (kind === "unsupported") {
    return;
  }

  const record = {
    filePath,
    fileName,
    kind,
    timestamp: new Date().toISOString(),
    uploadedCount: 0,
    malformedCount: 0,
    status: "Processing",
    error: null,
  };

  try {
    if (kind === "ocr_image") {
      await uploadOcrImage(filePath);
      record.uploadedCount = 1;
      record.status = "Uploaded (OCR)";
      showNativeNotification(
        "Dropzone OCR Lead Ingested",
        `Processed image '${fileName}' via FastAPI OCR pipeline.`
      );
    } else {
      const { cleanRows, malformedRows } = parseDropzoneSpreadsheet(filePath);
      record.malformedCount = malformedRows.length;

      if (malformedRows.length > 0) {
        reconciliationState.malformedRows = [
          ...malformedRows,
          ...reconciliationState.malformedRows,
        ].slice(0, 100);
        showNativeNotification(
          "Dropzone Reconciliation Required",
          `${malformedRows.length} malformed row(s) flagged in '${fileName}'.`
        );
      }

      if (cleanRows.length > 0) {
        await uploadCleanBatch(cleanRows);
        record.uploadedCount = cleanRows.length;
        record.status =
          malformedRows.length > 0 ? "Partial Upload (Review Malformed)" : "Uploaded";
      } else {
        record.status = "Blocked (All Rows Malformed)";
      }
    }
  } catch (err) {
    record.status = "Upload Failed";
    record.error = err.message;
  }

  reconciliationState.processedFiles.unshift(record);
  reconciliationState.processedFiles = reconciliationState.processedFiles.slice(0, 50);
  broadcastToWindows("dropzone:reconciliation", reconciliationState);
}

function startDropzoneWatcher(folderPath) {
  ensureDir(folderPath);
  currentDropzoneDir = folderPath;
  reconciliationState.dropzoneDir = folderPath;

  if (watcher) {
    watcher.close();
  }

  watcher = chokidar.watch(folderPath, {
    ignoreInitial: true,
    depth: 1,
    awaitWriteFinish: {
      stabilityThreshold: 400,
      pollInterval: 100,
    },
  });

  watcher.on("add", (filePath) => {
    handleDropzoneFile(filePath);
  });
  watcher.on("change", (filePath) => {
    handleDropzoneFile(filePath);
  });

  reconciliationState.watcherActive = true;
  broadcastToWindows("dropzone:reconciliation", reconciliationState);
}

async function pollLiveAlerts() {
  await checkServicesHealth();
  if (!serviceStatus.backendOnline) {
    return;
  }
  try {
    const resp = await fetch(`${API_BASE_URL}/api/dashboard/telemetry`);
    if (!resp.ok) {
      return;
    }
    const telemetry = await resp.json();
    const alerts = telemetry.live_alerts || [];

    for (const alert of alerts) {
      const alertId = alert.alert_id || `${alert.alert_category}_${alert.created_at}`;
      if (seenAlertIds.has(alertId)) {
        continue;
      }
      seenAlertIds.add(alertId);

      const category = alert.alert_category || "SYSTEM_ALERT";
      let title = "PharmaLead Live Alert";
      if (category === "SLA_ALERT") {
        title = "SLA Breach Alert";
      } else if (category === "ADR_ESCALATION") {
        title = "Urgent ADR Escalation";
      } else if (category === "PHARMACY_STOCKOUT") {
        title = "Pharmacy Stockout Surge (2 km Radar)";
      } else if (category === "COMPLIANCE_REVIEW") {
        title = "UCPMP / Schedule-J Compliance Block";
      }

      const body =
        alert.message ||
        alert.reported_symptoms ||
        `${alert.pharmacy_name || "Field event"} (${alert.severity || "High"})`;
      showNativeNotification(title, body, alert);
    }
  } catch {
    // Backend unreachable; retry on next poll
  }
}

function createReconciliationWindow() {
  if (reconciliationWindow && !reconciliationWindow.isDestroyed()) {
    reconciliationWindow.focus();
    return;
  }

  reconciliationWindow = new BrowserWindow({
    width: 1040,
    height: 740,
    title: "PharmaLead Desktop Operations & Dropzone Reconciliation",
    backgroundColor: "#06090F",
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  reconciliationWindow.loadFile(path.join(__dirname, "operations.html"));
}

async function loadBestAvailableView(targetWindow) {
  const isDev = process.argv.includes("--dev") || process.env.NODE_ENV === "development";
  const prodStaticIndex = path.join(__dirname, "..", "web-app", "out", "index.html");

  if (isDev) {
    const webReady = await isUrlReachable(WEB_DEV_URL);
    if (webReady) {
      await targetWindow.loadURL(WEB_DEV_URL);
      return;
    }
  } else if (fs.existsSync(prodStaticIndex)) {
    await targetWindow.loadFile(prodStaticIndex);
    return;
  }

  await targetWindow.loadFile(path.join(__dirname, "operations.html"));
}

async function createMainWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 920,
    title: "PharmaLead AI — Manager Command Center",
    backgroundColor: "#06090F",
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  mainWindow.webContents.on("did-fail-load", async () => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      await mainWindow.loadFile(path.join(__dirname, "operations.html"));
    }
  });

  await loadBestAvailableView(mainWindow);
}

// IPC handlers
ipcMain.handle("dropzone:select-folder", async () => {
  const result = await dialog.showOpenDialog({
    title: "Select PharmaLead Dropzone Folder",
    defaultPath: currentDropzoneDir,
    properties: ["openDirectory", "createDirectory"],
  });
  if (!result.canceled && result.filePaths.length > 0) {
    startDropzoneWatcher(result.filePaths[0]);
  }
  return reconciliationState;
});

ipcMain.handle("dropzone:get-status", () => reconciliationState);

ipcMain.handle("dropzone:seed-samples", async () => {
  ensureDir(currentDropzoneDir);
  if (!fs.existsSync(SAMPLE_DROPZONE_DIR)) {
    return { seededFiles: [], error: "sample_dropzone folder not found." };
  }

  const files = fs.readdirSync(SAMPLE_DROPZONE_DIR);
  const seededFiles = [];
  for (const file of files) {
    const src = path.join(SAMPLE_DROPZONE_DIR, file);
    const dest = path.join(currentDropzoneDir, file);
    if (fs.statSync(src).isFile()) {
      if (fs.existsSync(dest)) {
        fs.unlinkSync(dest);
      }
      fs.copyFileSync(src, dest);
      seededFiles.push(file);
    }
  }
  return { seededFiles, dropzoneDir: currentDropzoneDir };
});

ipcMain.handle("dropzone:reprocess-file", async (_event, filePath) => {
  if (filePath && fs.existsSync(filePath)) {
    recentEventTimestamps.delete(filePath);
    await handleDropzoneFile(filePath);
  }
  return reconciliationState;
});

ipcMain.handle("app:check-services", () => checkServicesHealth());

ipcMain.handle("app:open-command-center", async () => {
  const status = await checkServicesHealth();
  if (!status.webOnline) {
    return { opened: false, status, message: "Next.js Command Center (:3000) is not running yet." };
  }
  if (mainWindow && !mainWindow.isDestroyed()) {
    await mainWindow.loadURL(WEB_DEV_URL);
  }
  return { opened: true, status };
});

ipcMain.handle("app:open-reconciliation", () => {
  createReconciliationWindow();
});

ipcMain.handle("alerts:test-notification", () => {
  const testAlert = {
    alert_id: `test_${Date.now()}`,
    alert_category: "SLA_ALERT",
    message: "Simulated 4-hour Hot Lead SLA threshold warning in Bengaluru_Central.",
    created_at: new Date().toISOString(),
  };
  showNativeNotification("PharmaLead SLA Alert", testAlert.message, testAlert);
  return testAlert;
});

app.whenReady().then(async () => {
  startDropzoneWatcher(DEFAULT_DROPZONE);
  await createMainWindow();
  alertPollTimer = setInterval(pollLiveAlerts, 5000);
  pollLiveAlerts();

  app.on("activate", () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createMainWindow();
    }
  });
});

app.on("window-all-closed", () => {
  if (watcher) {
    watcher.close();
  }
  if (alertPollTimer) {
    clearInterval(alertPollTimer);
  }
  if (process.platform !== "darwin") {
    app.quit();
  }
});
