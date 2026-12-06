const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('heidariDesktop', {
  isDesktop: true,
  platform: process.platform,
  print: () => ipcRenderer.send('heidari:print'),
  reconnect: () => ipcRenderer.send('heidari:reload-console')
});
