// The bridge of shared/web/screen.js in Electron: window.winopHost.report(m) sends the page's report to main.js
'use strict';
const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('winopHost', { report: m => ipcRenderer.send('winop-report', m) });
