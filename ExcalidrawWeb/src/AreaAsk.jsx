import React,{useEffect,useRef,useState} from 'react';
import googleIcon from '../../Sources/GeminiLite/Resources/ProviderIcons/google.png';
import {selectionContext} from './selection.mjs';
import {getCommonBounds,sceneCoordsToViewportCoords} from '@excalidraw/excalidraw';
import {areaSelection,region} from './area-selection.mjs';

export function AreaAsk({editor,detail,active,toggle,onAsk,revision}){
  const drag=useRef(null);
  const [rect,setRect]=useState(null);
  const [selection,setSelection]=useState(null);
  const [prompt,setPrompt]=useState('');
  useEffect(()=>{
    if(!active){drag.current=null;setRect(null);setSelection(null);setPrompt('');return;}
    const escape=e=>{
      if(e.key==='Escape'){e.preventDefault();e.stopImmediatePropagation();toggle();}
    };
    window.addEventListener('keydown',escape,true);
    window.addEventListener('resize',toggle);
    return ()=>{
      window.removeEventListener('keydown',escape,true);
      window.removeEventListener('resize',toggle);
    };
  },[active,toggle]);

  function startAsking(){
    if(!active && editor){
      const state=editor.getAppState();
      const picked=selectionContext(editor.getSceneElements(),detail ? {} : state.selectedElementIds,detail?.codexNodeID);
      if(picked){
        const [x,y,r,b]=getCommonBounds(picked.elements);
        const viewport=(sceneX,sceneY)=>sceneCoordsToViewportCoords({sceneX,sceneY},state);
        const bounds=detail?.highlight ?? region(viewport(x,y),viewport(r,b));
        const sceneX=v=>Math.round((v-state.offsetLeft)/state.zoom.value-state.scrollX);
        const sceneY=v=>Math.round((v-state.offsetTop)/state.zoom.value-state.scrollY);
        setRect(bounds);
        setSelection({...picked.selection,area:[sceneX(bounds.left),sceneY(bounds.top),sceneX(bounds.right),sceneY(bounds.bottom)]});
      }
    }
    toggle();
  }
  function pick(e,finish){
    const state=editor.getAppState();
    const toScene=p=>({x:(p.x-state.offsetLeft)/state.zoom.value-state.scrollX,
      y:(p.y-state.offsetTop)/state.zoom.value-state.scrollY});
    const end={x:e.clientX,y:e.clientY};
    const start=drag.current?.start??end;
    const click=Math.hypot(start.x-end.x,start.y-end.y)<5;
    if(!click && !finish){setRect(region(start,end));return;}
    const result=areaSelection(editor.getSceneElements(),toScene(start),toScene(end),click);
    if(!result){
      if(finish){
        setRect(region(end,end));
        setSelection(areaSelection(editor.getSceneElements(),toScene(end),toScene(end),false).selection);
      }else setRect(null);
      return;
    }
    const b=result.bounds;
    const viewport=(sceneX,sceneY)=>sceneCoordsToViewportCoords({sceneX,sceneY},state);
    setRect(region(viewport(b.left,b.top),viewport(b.right,b.bottom)));
    if(finish)setSelection(result.selection);
  }
  function submit(e){
    e.preventDefault();
    if(!selection||!prompt.trim())return;
    onAsk({type:'askSelection',selection,prompt:prompt.trim(),revision});
    toggle();
  }
  const width=Math.min(326,innerWidth-24);
  const bottomLimit=innerHeight-(innerWidth<=680 ? 124 : 74);
  const above=rect && rect.bottom+124>bottomLimit && rect.top>=136;
  return <>
    <button className="area-toggle flow-controls" type="button"
      aria-pressed={active} onClick={startAsking}>
      <img src={googleIcon} alt="" aria-hidden="true"/>Ask Gemini Lite
    </button>
    {active && <div className="area-layer flow-controls" onWheel={e=>e.preventDefault()}
      onPointerDown={e=>{
        if(e.button!==0 || !e.isPrimary)return;
        e.preventDefault();
        e.currentTarget.setPointerCapture(e.pointerId);
        drag.current={id:e.pointerId,start:{x:e.clientX,y:e.clientY}};
        setSelection(null);pick(e,false);
      }}
      onPointerMove={e=>{if(!selection && (!drag.current||drag.current.id===e.pointerId))pick(e,false);}}
      onPointerLeave={()=>{if(!selection&&!drag.current)setRect(null);}}
      onPointerCancel={()=>{drag.current=null;setRect(null);}}
      onPointerUp={e=>{
        if(drag.current?.id!==e.pointerId)return;
        pick(e,true);drag.current=null;
      }}>
      {rect && <div className="area-highlight" style={{left:rect.left,top:rect.top,width:rect.right-rect.left,height:rect.bottom-rect.top}}/>}
      {selection && rect && <div className="selection-ask area-question" style={{width,
        left:Math.max(12,Math.min(rect.right+12,innerWidth-width-12)),
        top:above ? Math.min(bottomLimit,rect.top-12) : Math.max(12,Math.min(rect.bottom+12,bottomLimit-112)),
        transform:above ? 'translateY(-100%)' : undefined}}
        onPointerDown={e=>e.stopPropagation()}>
        <form onSubmit={submit} className="selection-composer">
          <textarea autoFocus rows={1} maxLength={4000} placeholder="What should change here?" aria-label="Ask about this area"
            value={prompt} onChange={e=>{setPrompt(e.target.value);e.target.style.height='32px';e.target.style.height=Math.min(96,e.target.scrollHeight)+'px';}}
            onKeyDown={e=>{e.stopPropagation();if(e.key==='Enter'&&!e.shiftKey&&!e.nativeEvent.isComposing)submit(e);}}/>
          <button type="submit" disabled={!prompt.trim()} aria-label="Send question">
            <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d="M12 21V3M5 10l7-7 7 7"/></svg>
          </button>
        </form>
      </div>}
    </div>}
  </>;
}
