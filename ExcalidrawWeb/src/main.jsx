import React, { useState, useEffect, useLayoutEffect } from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, convertToExcalidrawElements, exportToBlob, restoreElements, CaptureUpdateAction, sceneCoordsToViewportCoords } from '@excalidraw/excalidraw';
import '@excalidraw/excalidraw/index.css';
import './style.css';
import { skeletonForGraph, safeAppState, filesForGraph } from './scene.mjs';
import {upgradeServiceImages} from './icon-upgrade.mjs';
import {editedGraph,managedElementIDs} from './arrange.mjs';
import {restyleDiagram} from './diagram-style.mjs';
import {upgradeInterfaceContainers} from './interface.mjs';
import { SelectionAsk } from './SelectionAsk.jsx';
import { FlowPlayer } from './FlowPlayer.jsx';
import { placeServicePopover, selectedService } from './service-popover.mjs';

let api, loading = true, timer, png = null, revision = 0, lastNotify = 0, mode = 'editor', selectedDetail = null, updateDetail, dismissedDetail = null, detailRevision = 0, pointerDown = false, pointerDragged = false, updateEpoch, loadGeneration=0;
const post = payload => window.webkit?.messageHandlers?.nativeCanvas?.postMessage(payload);
window.addEventListener('error', e => post({type:'error', message: e.message}));
window.addEventListener('unhandledrejection', e => post({type:'error', message: String(e.reason?.message || e.reason)}));
const toElements = async graph => convertToExcalidrawElements(await skeletonForGraph(graph), {regenerateIds:false});
async function preview(elements, files = {}) {
  if (!elements.some(e => !e.isDeleted)) return null;
  const noteIDs=new Set(elements.filter(e=>e.customData?.noteFor).map(e=>e.id));
  const overview=elements.filter(e=>!noteIDs.has(e.id)&&!noteIDs.has(e.containerId)&&!['gemini-task','gemini-task-text','gemini-constraints','gemini-constraints-text'].includes(e.id)&&!e.id.startsWith('gemini-note-')&&!e.customData?.noteFor&&!e.groupIds?.some(id=>id==='task-header'||id==='constraints-header')&&!e.containerId?.startsWith('gemini-note-'));
  const blob = await exportToBlob({ elements:overview.length?overview:elements, files, appState: { viewBackgroundColor: '#ffffff', exportBackground: true, exportWithDarkMode: false }, mimeType: 'image/png', getDimensions:(width,height)=>{const scale=Math.min(2,3200/Math.max(width,height));return {width:Math.round(width*scale),height:Math.round(height*scale),scale};}, exportPadding: 20 });
  return await new Promise(resolve => { const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.readAsDataURL(blob); });
}
function sceneJSON() {
  return JSON.stringify({ type:'excalidraw', version:2, renderVersion:12, source:'Gemini Lite', elements:api.getSceneElements(), appState:safeAppState(api.getAppState()), files:api.getFiles() });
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
    const generation=++loadGeneration;
    loading = true;
    try {
    revision = payload.revision; mode = payload.mode || 'editor'; png = null;
    const saved = payload.scene ? JSON.parse(payload.scene) : null;
    const files = saved ? {...saved.files} : filesForGraph(payload.graph);
    let elements = saved ? restoreElements(saved.elements, null) : await toElements(payload.graph);
    elements=upgradeServiceImages(elements,files);
    if(!saved||!saved.renderVersion||saved.renderVersion<11)elements=restyleDiagram(elements);
    if(saved&&(!saved.renderVersion||saved.renderVersion<12))elements=upgradeInterfaceContainers(elements);
    if(generation!==loadGeneration)return "superseded";
    selectedDetail = null; dismissedDetail = null; updateDetail?.(null);
    // Export loads the scene fonts before dimensions and the editor cache are built.
    png = await preview(elements, files);
    elements = restoreElements(elements, null, {refreshDimensions:true, repairBindings:true});
    if(generation!==loadGeneration)return "superseded";
    api.resetScene();
    api.addFiles(Object.values(files));
    api.updateScene({elements, appState:{...(saved?.appState || {}), theme:payload.theme || 'light', viewBackgroundColor: saved?.appState?.viewBackgroundColor || '#ffffff', viewModeEnabled: mode === 'preview', zenModeEnabled: mode === 'preview'}, captureUpdate:CaptureUpdateAction.NEVER});
    api.history.clear();
    await new Promise(resolve => setTimeout(resolve, 60));
    api.refresh();
    if (!saved || mode === 'preview') api.scrollToContent(elements, {fitToContent:true, viewportZoomFactor: mode === 'preview' ? 0.98 : 0.94, animate:false});
    if(!saved&&mode==='editor'){
      const state=api.getAppState();
      // Big diagrams remain explorable at a readable scale instead of fitting
      // every service into a tiny, illegible overview.
      if(state.zoom.value<0.6){
        const blocks=elements.filter(e=>e.id===e.customData?.codexNodeID);
        const first=blocks[0];if(first)api.updateScene({appState:{zoom:{value:0.6},scrollX:30/0.6-Math.min(...blocks.map(e=>e.x)),scrollY:100/0.6-first.y},captureUpdate:CaptureUpdateAction.NEVER});
      }
    }
    if(generation!==loadGeneration)return "superseded";
    loading = false;updateEpoch?.(n=>n+1);
    if (mode === 'preview') {
      const image = await preview(elements, files);
      post({type:'thumbnail', image, revision});
    } else { await publish(true); }
    return "loaded";
    } finally { if(generation===loadGeneration)loading=false; }
  },
  async arrange() {
    if(!api||loading)return;
    const old=api.getSceneElements(),graph=editedGraph(old);if(!graph.nodes.length)return;
    const elements=await toElements(graph),managed=managedElementIDs(old);
    for(const edge of graph.edges){managed.add(edge.id);managed.add(`${edge.id}-label`);for(const text of old.filter(e=>e.containerId===edge.id))managed.add(text.id);}
    // Keep freehand annotations, notes and header content; only rearrange the
    // managed graph. Excalidraw's undo history retains the previous positions.
    const priorFlows=old.find(e=>e.id==='gemini-task')?.customData?.diagramFlows;
    const task=elements.find(e=>e.id==='gemini-task');if(task&&priorFlows)task.customData.diagramFlows=priorFlows;
    const headerIDs=new Set(['gemini-task','gemini-task-text','gemini-constraints','gemini-constraints-text']);
    const next=[...elements.filter(e=>!headerIDs.has(e.id)),...old.filter(e=>!managed.has(e.id))];
    api.addFiles(Object.values(filesForGraph(graph)));
    api.updateScene({elements:next,appState:{selectedElementIds:{}},captureUpdate:CaptureUpdateAction.IMMEDIATELY});
    api.scrollToContent(next,{fitToContent:true,viewportZoomFactor:0.9,animate:false});
    updateEpoch?.(n=>n+1);await publish(true);
  },
  async flush() { clearTimeout(timer); return await publish(true); },
  setTheme(theme) { if (api && mode === 'editor') api.updateScene({appState:{theme},captureUpdate:CaptureUpdateAction.NEVER}); },
  // Used by the integration tests to inspect the same API the native bridge uses.
  elements() { return api?.getSceneElements(); }
};
function showServiceDetails(elements, state, force = false) {
  const service = selectedService(elements,state.selectedElementIds)
    || (selectedDetail && !Object.values(state.selectedElementIds||{}).some(Boolean) ? selectedService(elements,{[selectedDetail.codexNodeID]:true}) : null);
  if (pointerDown || pointerDragged) return;
  if (!service) { dismissedDetail = null; if(selectedDetail) { selectedDetail=null;updateDetail?.(null); } return; }
  if (dismissedDetail === service.codexNodeID && !force) return;
  dismissedDetail = null;
  const anchor = sceneCoordsToViewportCoords(service.anchor,state);
  const toBox=box=>{
    const a=sceneCoordsToViewportCoords({sceneX:box.left,sceneY:box.top},state),b=sceneCoordsToViewportCoords({sceneX:box.right,sceneY:box.bottom},state);
    return {left:a.x,top:a.y,right:b.x,bottom:b.y};
  };
  const viewportBounds=toBox(service.bounds),highlight=toBox(service.highlight);
  if(highlight.right<0||highlight.bottom<0||highlight.left>window.innerWidth||highlight.top>window.innerHeight){selectedDetail=null;updateDetail?.(null);return;}
  const measuredHeight = selectedDetail?.codexNodeID === service.codexNodeID ? document.querySelector('.service-detail')?.getBoundingClientRect().height : undefined;
  const position = placeServicePopover(anchor,{width:window.innerWidth,height:window.innerHeight},measuredHeight,viewportBounds);
  const next = {...service,...position,viewportAnchor:anchor,viewportBounds,highlight};
  if (!selectedDetail || selectedDetail.codexNodeID!==next.codexNodeID || Math.abs(selectedDetail.left-next.left)>0.5 || Math.abs(selectedDetail.top-next.top)>0.5 || selectedDetail.responsibilities!==next.responsibilities || JSON.stringify(selectedDetail.highlight)!==JSON.stringify(next.highlight)) {
    selectedDetail=next;updateDetail?.(next);
  }
  // Inspection has its own icon-only ring. Clear Excalidraw's automatic group
  // selection so it cannot outline the icon, caption, and parent as one block.
  if(Object.values(state.selectedElementIds||{}).some(Boolean))api.updateScene({appState:{selectedElementIds:{},selectedGroupIds:{}},captureUpdate:CaptureUpdateAction.NEVER});
}
function App() {
  const [editor, setEditor] = useState(null);
  const [epoch,setEpoch]=useState(0);updateEpoch=setEpoch;
  const [detail, setDetail] = useState(null); updateDetail = setDetail;
  useLayoutEffect(()=>{
    if(!detail)return;
    const element=document.querySelector('.service-detail'); if(!element)return;
    const height=element.getBoundingClientRect().height;
    const position=placeServicePopover(detail.viewportAnchor,{width:window.innerWidth,height:window.innerHeight},height,detail.viewportBounds);
    if(Math.abs(detail.top-position.top)>0.5||Math.abs(detail.left-position.left)>0.5||detail.maxHeight!==position.maxHeight){
      const next={...detail,...position};selectedDetail=next;setDetail(next);
    }
  },[detail]);
  const closeDetail = () => { detailRevision++; dismissedDetail = selectedDetail?.codexNodeID; selectedDetail=null;setDetail(null); };
  useEffect(()=>{
    let start;
    const down=event=>{if(event.target.closest?.('.service-detail,.flow-controls'))return;if(selectedDetail)closeDetail();start={x:event.clientX,y:event.clientY};pointerDown=true;pointerDragged=false;};
    const move=event=>{if(!pointerDown||!start)return;if(Math.hypot(event.clientX-start.x,event.clientY-start.y)>5){pointerDragged=true;if(selectedDetail)closeDetail();}};
    const up=()=>{pointerDown=false;start=null;};
    const wheel=event=>{if(!event.target.closest?.('.service-detail,.flow-controls')&&selectedDetail)closeDetail();};
    window.addEventListener('pointerdown',down,true);window.addEventListener('pointermove',move,true);window.addEventListener('pointerup',up,true);window.addEventListener('wheel',wheel,true);
    return()=>{window.removeEventListener('pointerdown',down,true);window.removeEventListener('pointermove',move,true);window.removeEventListener('pointerup',up,true);window.removeEventListener('wheel',wheel,true);};
  },[]);
  useEffect(()=>{
    const close = event => { if(document.querySelector('.selection-ask form'))return; if(event.key==='Escape' && selectedDetail) { event.stopImmediatePropagation(); closeDetail(); } };
    window.addEventListener('keydown',close,true);return()=>window.removeEventListener('keydown',close,true);
  },[]);
  return <><Excalidraw
    excalidrawAPI={value => { if (api === value) return; api = value; setEditor(value); post({type:'ready'}); }}
    onChange={(elements, state) => {
      if (!loading && mode === 'editor') {showServiceDetails(elements,state);window.dispatchEvent(new Event('diagram-scene-changed'));}
      if (!api || loading || mode !== 'editor') return;
      if (performance.now() - lastNotify > 100) { lastNotify = performance.now(); void publish(false); }
      clearTimeout(timer); timer = setTimeout(() => void publish(true).catch(e => post({type:'error',message:e.message})), 700);
    }}
    onPointerUp={()=>{const current=detailRevision;requestAnimationFrame(()=>{if(!pointerDragged && current===detailRevision && api && !loading && mode==='editor')showServiceDetails(api.getSceneElements(),api.getAppState(),true);});}}
    UIOptions={{canvasActions:{loadScene:false, saveToActiveFile:false, export:false, saveAsImage:true, toggleTheme:false}}}
    initialData={{appState:{viewBackgroundColor:'#ffffff',currentItemFontFamily:1,currentItemStrokeColor:'#1e1e1e',currentItemBackgroundColor:'#a5d8ff',currentItemFillStyle:'solid',currentItemRoughness:0.65}}}
  />{mode==='editor'&&<SelectionAsk editor={editor} inspection={()=>selectedDetail?.codexNodeID} revision={()=>revision} onAsk={post} epoch={epoch}/>} {mode==='editor'&&<button className="arrange-diagram flow-controls" aria-label="Arrange diagram" onClick={()=>void window.nativeCanvas.arrange().catch(e=>post({type:'error',message:e.message}))}>Arrange</button>}{mode === 'editor' && <FlowPlayer editor={editor} epoch={epoch}/>} {mode === 'editor' && detail && <div className="service-selection-ring" aria-hidden="true" style={{left:detail.highlight.left-4,top:detail.highlight.top-4,width:detail.highlight.right-detail.highlight.left+8,height:detail.highlight.bottom-detail.highlight.top+8}}/>}{mode === 'editor' && detail && <aside className="service-detail" role="dialog" aria-label="Why this service is used" style={{left:detail.left,top:detail.top,maxHeight:detail.maxHeight}} onPointerDown={event=>event.stopPropagation()} onWheel={event=>event.stopPropagation()}>
    <header><div><strong>{detail.title || detail.service}</strong><span>{detail.service}</span></div><button type="button" aria-label="Close service explanation" onClick={closeDetail}>×</button></header>
    <div className="service-detail-scroll" tabIndex={0}><p>{detail.responsibilities || 'No explanation was included with this diagram. Ask Gemini why this service is needed.'}</p></div>
  </aside>}</>;
}
createRoot(document.getElementById('root')).render(<App/>);
