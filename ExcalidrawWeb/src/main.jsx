import React, { useState, useEffect, useLayoutEffect, useRef } from 'react';
import { createRoot } from 'react-dom/client';
import { Excalidraw, convertToExcalidrawElements, exportToBlob, restoreElements, CaptureUpdateAction, sceneCoordsToViewportCoords } from '@excalidraw/excalidraw';
import '@excalidraw/excalidraw/index.css';
import './style.css';
import { skeletonForGraph, safeAppState, filesForGraph, serviceFor, fitTaskHeader, withProviderCard } from './scene.mjs';
import { revealStages } from './diagram-reveal.mjs';
import {upgradeServiceImages} from './icon-upgrade.mjs';
import {restyleDiagram} from './diagram-style.mjs';
import {upgradeInterfaceContainers} from './interface.mjs';
import { CanvasHeaderProvider } from './CanvasHeaderProvider.jsx';
import { selectionPreview } from './selection-preview.mjs';
import { AreaAsk } from './AreaAsk.jsx';
import { serviceAt, insideService, placeServicePopover, selectedService } from './service-popover.mjs';
import { googleCloudPricing } from './google-cloud-pricing.mjs';
import { PricingDetails } from './PricingDetails.jsx';

const renderVersion = 15;
let api, updateCloudVariants, loading = true, timer, png = null, revision = 0, lastNotify = 0, mode = 'editor', selectedDetail = null, updateDetail, dismissedDetail = null, detailRevision = 0, pointerDown = false, pointerDragged = false, updateEpoch, loadGeneration=0;
const post = payload => window.webkit?.messageHandlers?.nativeCanvas?.postMessage(payload);
window.addEventListener('error', e => post({type:'error', message: e.message}));
window.addEventListener('unhandledrejection', e => post({type:'error', message: String(e.reason?.message || e.reason)}));
const toElements = async graph => convertToExcalidrawElements(await skeletonForGraph(graph), {regenerateIds:false});
async function preview(elements, files = {}) {
  if (!elements.some(e => !e.isDeleted)) return null;
  const noteIDs=new Set(elements.filter(e=>e.customData?.noteFor).map(e=>e.id));
  const overview=elements.filter(e=>!noteIDs.has(e.id)&&!noteIDs.has(e.containerId)&&!['gemini-task','gemini-task-text','gemini-constraints','gemini-constraints-text'].includes(e.id)&&!e.id.startsWith('gemini-note-')&&!e.customData?.noteFor&&!e.groupIds?.some(id=>id==='task-header'||id==='constraints-header'||id==='provider-header')&&!e.containerId?.startsWith('gemini-note-'));
  const blob = await exportToBlob({ elements:overview.length?overview:elements, files, appState: { viewBackgroundColor: '#ffffff', exportBackground: true, exportWithDarkMode: false }, mimeType: 'image/png', getDimensions:(width,height)=>{const scale=Math.min(2,3200/Math.max(width,height));return {width:Math.round(width*scale),height:Math.round(height*scale),scale};}, exportPadding: 20 });
  return await new Promise(resolve => { const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.readAsDataURL(blob); });
}
function sceneJSON() {
  return JSON.stringify({ type:'excalidraw', version:2, renderVersion, source:'Gemini Lite', elements:api.getSceneElements(), appState:safeAppState(api.getAppState()), files:api.getFiles() });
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
    updateCloudVariants?.([]);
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
    if (!saved || (saved.renderVersion ?? 0) < renderVersion) elements = fitTaskHeader(elements, (payload.cloudVariants?.length ?? 0) > 1 ? 28 : 0);
    if(generation!==loadGeneration)return "superseded";
    const variant = payload.graph.cloudVariant ?? payload.cloudVariants?.find(option => option.selected);
    const previous = elements;
    if (!saved || (saved.renderVersion ?? 0) < 15) {
      elements = withProviderCard(elements, variant, items => convertToExcalidrawElements(items, {regenerateIds:false}));
    }
    const addedCard = previous !== elements;
    api.resetScene();
    api.addFiles(Object.values(files));
    const stages = mode === 'preview' && !saved && !payload.reduceMotion && !matchMedia('(prefers-reduced-motion: reduce)').matches
      ? revealStages(elements, payload.graph) : [elements];
    api.updateScene({elements: stages[0], appState:{...(saved?.appState || {}), theme:payload.theme || 'light', viewBackgroundColor: saved?.appState?.viewBackgroundColor || '#ffffff', viewModeEnabled: mode === 'preview', zenModeEnabled: mode === 'preview'}, captureUpdate:CaptureUpdateAction.NEVER});
    api.history.clear();
    await new Promise(resolve => setTimeout(resolve, 60));
    if(generation!==loadGeneration)return "superseded";
    api.refresh();
    if (!saved || addedCard || mode === 'preview') api.scrollToContent(elements, {fitToContent:true, viewportZoomFactor: mode === 'preview' ? 0.98 : 0.94, animate:false});
    if(!saved&&mode==='editor'){
      const state=api.getAppState();
      // Big diagrams remain explorable at a readable scale instead of fitting
      // every service into a tiny, illegible overview.
      if(state.zoom.value<0.6){
        const blocks=elements.filter(e=>e.id===e.customData?.codexNodeID);
        const first=blocks[0];if(first)api.updateScene({appState:{zoom:{value:0.6},scrollX:30/0.6-Math.min(...blocks.map(e=>e.x)),scrollY:100/0.6-(addedCard ? elements.find(e=>e.id==='gemini-task').y : first.y)},captureUpdate:CaptureUpdateAction.NEVER});
      }
    }
    for (const stage of stages.slice(1)) {
      await new Promise(resolve => setTimeout(resolve, 95));
      if (generation !== loadGeneration) return "superseded";
      api.updateScene({elements: stage, captureUpdate: CaptureUpdateAction.NEVER});
    }
    if(generation!==loadGeneration)return "superseded";
    updateCloudVariants?.(payload.cloudVariants ?? []);
    loading = false;updateEpoch?.(n=>n+1);
    if (mode === 'preview') {
      const image = png ?? await preview(elements, files);
      post({type:'thumbnail', image, revision});
    } else { await publish(true); }
    return "loaded";
    } finally { if(generation===loadGeneration)loading=false; }
  },
  async flush() { clearTimeout(timer); return await publish(true); },
  setTheme(theme) { if (api && mode === 'editor') api.updateScene({appState:{theme},captureUpdate:CaptureUpdateAction.NEVER}); },
  // Used by the integration tests to inspect the same API the native bridge uses.
  elements() { return api?.getSceneElements(); }
};
function servicePopoverViewport() {
  return {
    width: window.innerWidth,
    height: window.innerHeight,
    bottomInset: document.querySelector('.excalidraw--mobile') ? 102 : 58
  };
}
function showServiceDetails(elements, state, selection, force = false) {
  const service = selection
    || (selectedDetail && !Object.values(state.selectedElementIds||{}).some(Boolean) ? selectedService(elements,{[selectedDetail.codexNodeID]:true},selectedDetail.part) : null);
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
  const position = placeServicePopover(anchor,servicePopoverViewport(),measuredHeight,viewportBounds);
  const next = {...service,...position,viewportAnchor:anchor,viewportBounds,highlight};
  if (!selectedDetail || selectedDetail.codexNodeID!==next.codexNodeID || Math.abs(selectedDetail.left-next.left)>0.5 || Math.abs(selectedDetail.top-next.top)>0.5 || selectedDetail.responsibilities!==next.responsibilities || JSON.stringify(selectedDetail.highlight)!==JSON.stringify(next.highlight)) {
    selectedDetail=next;updateDetail?.(next);
  }
  // Inspection draws its own target ring. Clear Excalidraw's automatic group
  // selection so it cannot outline the icon, caption, and parent as one block.
  if(Object.values(state.selectedElementIds||{}).some(Boolean))api.updateScene({appState:{selectedElementIds:{},selectedGroupIds:{}},captureUpdate:CaptureUpdateAction.NEVER});
}
function priceFor(service) {
  return googleCloudPricing(service.serviceKey || serviceFor(service).key);
}

function App() {
  const editorSurface = useRef(null);
  const [editor, setEditor] = useState(null);
  const [epoch,setEpoch]=useState(0);updateEpoch=setEpoch;
  const [detail, setDetail] = useState(null); updateDetail = setDetail;
  const [asking,setAsking]=useState(false);
  useEffect(()=>setAsking(false),[epoch]);
  const [toolsVisible, setToolsVisible] = useState(true);
  const [cloudVariants, setCloudVariants] = useState([]);
  updateCloudVariants = setCloudVariants;
  useLayoutEffect(()=>{
    if(!detail)return;
    const element=document.querySelector('.service-detail'); if(!element)return;
    const place = () => {
      const height=element.getBoundingClientRect().height;
      const position=placeServicePopover(detail.viewportAnchor,servicePopoverViewport(),height,detail.viewportBounds);
      if(Math.abs(detail.top-position.top)>0.5||Math.abs(detail.left-position.left)>0.5||detail.maxHeight!==position.maxHeight){
        const next={...detail,...position};selectedDetail=next;setDetail(next);
      }
    };
    place();
    const observer = new ResizeObserver(place);
    observer.observe(element);
    return () => observer.disconnect();
  },[detail]);
  const closeDetail = () => { detailRevision++; dismissedDetail = selectedDetail?.codexNodeID; selectedDetail=null;setDetail(null); };
  useEffect(()=>{
    let start, hit;
    const isControl = target => target.closest?.('.service-detail,.flow-controls,.App-menu_top__left,.main-menu-trigger,.dropdown-menu');
    const down = event => {
      if (isControl(event.target)) return;
      start = {x: event.clientX, y: event.clientY};
      hit = null;
      if (api && !loading && mode==='editor' && event.target.tagName==='CANVAS' &&
          event.button===0 && !event.shiftKey && !event.metaKey && !event.ctrlKey && !event.altKey) {
        const state=api.getAppState();
        if(state.activeTool.type==='selection' && !state.editingTextElement) {
          hit=serviceAt(api.getSceneElements(), {
            x:(start.x-state.offsetLeft)/state.zoom.value-state.scrollX,
            y:(start.y-state.offsetTop)/state.zoom.value-state.scrollY
          });
        }
      }
      editorSurface.current?.toggleAttribute('data-service-press',!!hit);
      pointerDown = true;
      pointerDragged = false;
      if (selectedDetail && !insideService(selectedDetail.viewportBounds, start)) closeDetail();
    };
    const move = event => {
      if (pointerDown && start && Math.hypot(event.clientX - start.x, event.clientY - start.y) > 5) {
        pointerDragged = true;
        if (selectedDetail) closeDetail();
      }
    };
    const up=event=>{
      const target=hit;
      hit=null;
      pointerDown=false;
      start=null;
      const generation=loadGeneration;
      if(target && !pointerDragged && event.type==='pointerup') {
        const ticket=++detailRevision;
        requestAnimationFrame(()=>{
          if(ticket===detailRevision && generation===loadGeneration && api && !loading && !pointerDown)
            showServiceDetails(api.getSceneElements(),api.getAppState(),target,true);
          if(!pointerDown)editorSurface.current?.removeAttribute('data-service-press');
        });
      } else editorSurface.current?.removeAttribute('data-service-press');
    };
    window.addEventListener('pointercancel',up,true);
    const wheel=event=>{if(!isControl(event.target)&&selectedDetail)closeDetail();};
    window.addEventListener('pointerdown',down,true);window.addEventListener('pointermove',move,true);window.addEventListener('pointerup',up,true);window.addEventListener('wheel',wheel,true);
    return()=>{
      window.removeEventListener('pointerdown',down,true);
      window.removeEventListener('pointermove',move,true);
      window.removeEventListener('pointerup',up,true);
      window.removeEventListener('pointercancel',up,true);
      window.removeEventListener('wheel',wheel,true);
    };

  },[]);
  useEffect(()=>{
    const close = event => { if(document.querySelector('.selection-ask form, .dropdown-menu'))return; if(event.key==='Escape' && selectedDetail) { event.stopImmediatePropagation(); closeDetail(); } };
    window.addEventListener('keydown',close,true);return()=>window.removeEventListener('keydown',close,true);
  },[]);
  async function sendSelection(message) {
    const generation=loadGeneration;
    let previewPNG;
    try {
      previewPNG=await selectionPreview(editor,message.selection);
    } catch {
      // An unavailable image must never suppress the follow-up itself.
    }
    if(generation===loadGeneration && message.revision===revision)
      post({...message,previewPNG:previewPNG??null});
  }
  const pinnedPricing = detail && priceFor(detail);
  return <><div ref={editorSurface} className="diagram-editor" data-tools-visible={toolsVisible}><Excalidraw
    excalidrawAPI={value => { if (api === value) return; api = value; setEditor(value); post({type:'ready'}); }}
    onChange={(elements, state) => {
      const inspecting = !loading && mode === 'editor';
      const selection = inspecting ? selectedService(elements, state.selectedElementIds) : null;
      // Excalidraw briefly selects the native group before the inspection
      // popover replaces it. Keep that temporary selection's panel offscreen.
      editorSurface.current?.toggleAttribute('data-inspecting-service', !!selection && !pointerDragged);
      if (!api || !inspecting) return;
      showServiceDetails(elements, state, selection);
      window.dispatchEvent(new Event('diagram-scene-changed'));
      if (performance.now() - lastNotify > 100) { lastNotify = performance.now(); void publish(false); }
      clearTimeout(timer); timer = setTimeout(() => void publish(true).catch(e => post({type:'error',message:e.message})), 700);
    }}
    onPointerUp={() => {
      if(editorSurface.current?.hasAttribute('data-service-press'))return;
      const current = detailRevision;
      requestAnimationFrame(() => {
        if (pointerDragged || current !== detailRevision || !api || loading || mode !== 'editor') return;
        const elements = api.getSceneElements();
        const state = api.getAppState();
        showServiceDetails(elements, state, selectedService(elements, state.selectedElementIds), true);
      });
    }}
    UIOptions={{canvasActions:{loadScene:false, saveToActiveFile:false, export:false, saveAsImage:true, toggleTheme:false}}}
    initialData={{appState:{viewBackgroundColor:'#ffffff',currentItemFontFamily:1,currentItemStrokeColor:'#1e1e1e',currentItemBackgroundColor:'#a5d8ff',currentItemFillStyle:'solid',currentItemRoughness:0.65}}}
  /></div>
  {mode === 'editor' && <>
    <CanvasHeaderProvider key={epoch} editor={editor} options={cloudVariants} onSelect={id=>post({type:'selectCloudVariant',id,revision})}/>
    <button type="button" className="canvas-tools-toggle flow-controls" data-expanded={toolsVisible}
      aria-label={toolsVisible ? 'Hide canvas menu' : 'Show canvas menu'} aria-expanded={toolsVisible}
      title={toolsVisible ? 'Hide canvas menu' : 'Show canvas menu'} onClick={() => setToolsVisible(value => !value)}>
      <svg width="14" height="14" viewBox="0 0 16 16" fill="none" aria-hidden="true">
        <rect x="1.75" y="2.75" width="12.5" height="10.5" rx="1.5" stroke="currentColor" strokeWidth="1.25"/>
        <path d="M6 3v10" stroke="currentColor" strokeWidth="1.25"/>
        {toolsVisible && <path d="m10.5 6-2 2 2 2" stroke="currentColor" strokeWidth="1.25" strokeLinecap="round" strokeLinejoin="round"/>}
      </svg>
    </button>
    <AreaAsk key={epoch} editor={editor} detail={detail} active={asking} revision={revision} onAsk={sendSelection}
      toggle={()=>{
        closeDetail();
        if(!asking)editor?.updateScene({appState:{selectedElementIds:{},selectedGroupIds:{}},captureUpdate:CaptureUpdateAction.NEVER});
        setAsking(value=>!value);
      }}/>
    {detail && <>
      <div className="service-selection-ring" aria-hidden="true" style={{left:detail.highlight.left-4,top:detail.highlight.top-4,width:detail.highlight.right-detail.highlight.left+8,height:detail.highlight.bottom-detail.highlight.top+8}}/>
      <aside className="service-detail" role="dialog" aria-label="Why this service is used" style={{left:detail.left,top:detail.top,maxHeight:detail.maxHeight}} onPointerDown={event=>event.stopPropagation()} onWheel={event=>event.stopPropagation()}>
        <header>
          <div>
            <strong>{detail.title || detail.service}</strong>
            {detail.title && detail.title !== detail.service && <span className="service-name">{detail.service}</span>}
          </div>
          <button className="service-detail-close" type="button" aria-label="Close service explanation" onClick={closeDetail}>×</button>
        </header>
        <div className="service-detail-scroll" tabIndex={0}>
          <p className="service-description">{detail.responsibilities || 'Ask Gemini Lite why this service is needed.'}</p>
          {pinnedPricing && <details className="pinned-pricing" key={detail.codexNodeID}>
            <summary>Pricing</summary>
            <PricingDetails pricing={pinnedPricing} onOpenLink={url=>post({type:'openPricing',url})}/>
          </details>}
        </div>
      </aside>
    </>}
  </>}</>;
}
createRoot(document.getElementById('root')).render(<App/>);
