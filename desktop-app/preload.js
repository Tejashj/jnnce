const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("pharmaDesktop", {
  selectDropzoneFolder: () => ipcRenderer.invoke("dropzone:select-folder"),
  getDropzoneStatus: () => ipcRenderer.invoke("dropzone:get-status"),
  seedSampleFiles: () => ipcRenderer.invoke("dropzone:seed-samples"),
  reprocessDropzoneFile: (filePath) => ipcRenderer.invoke("dropzone:reprocess-file", filePath),
  openCommandCenter: () => ipcRenderer.invoke("app:open-command-center"),
  openReconciliationDrawer: () => ipcRenderer.invoke("app:open-reconciliation"),
  checkServiceHealth: () => ipcRenderer.invoke("app:check-services"),
  triggerTestNotification: () => ipcRenderer.invoke("alerts:test-notification"),
  onReconciliationUpdate: (callback) => {
    const handler = (_event, payload) => callback(payload);
    ipcRenderer.on("dropzone:reconciliation", handler);
    return () => ipcRenderer.removeListener("dropzone:reconciliation", handler);
  },
  onAlertNotification: (callback) => {
    const handler = (_event, payload) => callback(payload);
    ipcRenderer.on("alerts:live-event", handler);
    return () => ipcRenderer.removeListener("alerts:live-event", handler);
  },
  onServiceStatusUpdate: (callback) => {
    const handler = (_event, payload) => callback(payload);
    ipcRenderer.on("services:status", handler);
    return () => ipcRenderer.removeListener("services:status", handler);
  },
});
