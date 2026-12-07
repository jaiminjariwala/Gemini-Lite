import React, { useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, convertToExcalidrawElements, exportToBlob, restoreElements, CaptureUpdateAction } from '@excalidraw/excalidraw';
import '@excalidraw/excalidraw/index.css';
import './style.css';
import { skeletonForGraph, safeAppState, filesForGraph } from './scene.mjs';

let api, loading = true, timer, png = null, revision = 0, lastNotify = 0, mode = 'editor', selectedDetail = null, updateDetail;
const post = payload => window.webkit?.messageHandlers?.nativeCanvas?.postMessage(payload);
window.addEventListener('error', e => post({type:'error', message: e.message}));
window.addEventListener('unhandledrejection', e => post({type:'error', message: String(e.reason?.message || e.reason)}));
const toElements = graph => convertToExcalidrawElements(skeletonForGraph(graph), {regenerateIds:false});
async function preview(elements, files = {}) {
  if (!elements.some(e => !e.isDeleted)) return null;
  const blob = await exportToBlob({ elements, files, appState: { viewBackgroundColor: '#ffffff', exportBackground: true, exportWithDarkMode: false }, mimeType: 'image/png', maxWidthOrHeight: 1800, exportPadding: 20 });
  return await new Promise(resolve => { const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.readAsDataURL(blob); });
}
function sceneJSON() {
  return JSON.stringify({ type:'excalidraw', version:2, source:'Gemini Lite', elements:api.getSceneElements(), appState:safeAppState(api.getAppState()), files:api.getFiles() });
}
async function publish(includePreview = false) {
  if (!api || loading || mode !== 'editor') return null;
  if (includePreview) png = await preview(api.getSceneElements(), api.getFiles());
  const payload = {type:'changed', revision, json:sceneJSON(), previewPNG:png};
  post(payload); return JSON.stringify(payload);
}
window.nativeCanvas = {
  async load(raw) {
    const payload = typeof raw === 'string' ? JSON.parse(raw) : raw;
    if (!api) return;
    loading = true; revision = payload.revision; mode = payload.mode || 'editor'; png = null;
    const saved = payload.scene ? JSON.parse(payload.scene) : null;
    const files = saved?.files || filesForGraph(payload.graph);
    let elements = saved ? restoreElements(saved.elements, null) : toElements(payload.graph);
    selectedDetail = null; updateDetail?.(null);
    // Export loads the scene fonts before dimensions and the editor cache are built.
    png = await preview(elements, files);
    elements = restoreElements(elements, null, {refreshDimensions:true, repairBindings:true});
    api.resetScene();
    api.addFiles(Object.values(files));
    api.updateScene({elements, appState:{...(saved?.appState || {}), theme:payload.theme || 'light', viewBackgroundColor: saved?.appState?.viewBackgroundColor || '#ffffff', viewModeEnabled: mode === 'preview', zenModeEnabled: mode === 'preview'}, captureUpdate:CaptureUpdateAction.NEVER});
    api.history.clear();
    await new Promise(resolve => setTimeout(resolve, 60));
    api.refresh();
    if (!saved || mode === 'preview') api.scrollToContent(elements, {fitToContent:true, viewportZoomFactor: mode === 'preview' ? 0.98 : 0.94, animate:false});
    if (!saved && mode === 'editor' && elements.length) {
      const state = api.getAppState();
      if (state.zoom.value < 0.75) {
        const minX = Math.min(...elements.map(e => e.x)), minY = Math.min(...elements.map(e => e.y));
        const maxX = Math.max(...elements.map(e => e.x + e.width));
        const zoom = 0.75;
        const scrollX = maxX - minX < state.width / zoom ? (state.width / zoom - (maxX - minX)) / 2 - minX : 30 / zoom - minX;
        api.updateScene({appState:{zoom:{value:zoom},scrollX,scrollY:100/zoom-minY},captureUpdate:CaptureUpdateAction.NEVER});
      }
    }
    loading = false;
    if (mode === 'preview') {
      const image = await preview(elements, files);
      post({type:'thumbnail', image, revision});
    } else { await publish(true); }
    return "loaded";
  },
  async flush() { clearTimeout(timer); return await publish(true); },
  setTheme(theme) { if (api && mode === 'editor') api.updateScene({appState:{theme},captureUpdate:CaptureUpdateAction.NEVER}); },
  // Used by the integration tests to inspect the same API the native bridge uses.
  elements() { return api?.getSceneElements(); }
};
function App() {
  const [editor, setEditor] = useState(null);
  const [detail, setDetail] = useState(null); updateDetail = setDetail;
  return <><Excalidraw
    excalidrawAPI={value => { if (api === value) return; api = value; setEditor(value); post({type:'ready'}); }}
    onChange={(elements, state) => {
      const selected = elements.find(e => state.selectedElementIds?.[e.id] && e.customData?.codexNodeID);
      const next = selected?.customData || null;
      if (selectedDetail?.codexNodeID !== next?.codexNodeID) { selectedDetail = next; setDetail(next); }
      if (!api || loading || mode !== 'editor') return;
      if (performance.now() - lastNotify > 100) { lastNotify = performance.now(); void publish(false); }
      clearTimeout(timer); timer = setTimeout(() => void publish(true).catch(e => post({type:'error',message:e.message})), 700);
    }}
    UIOptions={{canvasActions:{loadScene:false, saveToActiveFile:false, export:false, saveAsImage:true, toggleTheme:false}}}
    initialData={{appState:{viewBackgroundColor:'#ffffff',currentItemFontFamily:1,currentItemStrokeColor:'#1e1e1e',currentItemBackgroundColor:'#a5d8ff',currentItemFillStyle:'solid',currentItemRoughness:0.65}}}
  />{mode === 'editor' && detail && <aside className="service-detail"><strong>{detail.title || detail.service}</strong><span>{detail.service}</span><p>{detail.responsibilities || 'Ask Gemini to explain this component or explore its internals.'}</p></aside>}</>;
}
createRoot(document.getElementById('root')).render(<App/>);
