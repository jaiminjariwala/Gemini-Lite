import React,{useEffect,useState} from 'react';
import {getCommonBounds,sceneCoordsToViewportCoords} from '@excalidraw/excalidraw';
import {selectionContext,askPosition} from './selection.mjs';
import {selectedService} from './service-popover.mjs';
import googleIcon from '../../Sources/GeminiLite/Resources/ProviderIcons/google.png';
export function SelectionAsk({editor,inspectionID,revision,onAsk,epoch}){
 const [context,setContext]=useState(null),[opened,setOpened]=useState(false),[prompt,setPrompt]=useState('');
 useEffect(()=>{setOpened(false);setPrompt('');},[epoch]);
 useEffect(()=>{
  if(!editor)return;
  const refresh=()=>{
   const state=editor.getAppState();if(state.editingTextElement)return;
   const elements=editor.getSceneElements();
   const ids=inspectionID ? {} : state.selectedElementIds;
   if(!inspectionID && selectedService(elements,ids)){setContext(null);return;}
   const value=selectionContext(elements,ids,inspectionID);
   if(!value){setContext(null);return;}
   if(inspectionID){setContext(value.selection);return;}
   const [left,top,right,bottom]=getCommonBounds(value.elements);
   const a=sceneCoordsToViewportCoords({sceneX:left,sceneY:top},state),b=sceneCoordsToViewportCoords({sceneX:right,sceneY:bottom},state);
   setContext({...value.selection,position:askPosition({left:a.x,top:a.y,right:b.x,bottom:b.y},{width:innerWidth,height:innerHeight})});
  };
  refresh();window.addEventListener('diagram-scene-changed',refresh);window.addEventListener('resize',refresh);
  return()=>{window.removeEventListener('diagram-scene-changed',refresh);window.removeEventListener('resize',refresh);};
 },[editor,epoch,inspectionID]);
 useEffect(()=>{const key=e=>{if(e.key==='Escape'&&opened){setOpened(false);e.stopPropagation();}};window.addEventListener('keydown',key,true);return()=>window.removeEventListener('keydown',key,true);},[opened]);
 if(!context)return null;
 const submit=e=>{e.preventDefault();const question=prompt.trim();if(!question)return;onAsk({type:'askSelection',revision:revision(),prompt:question,selection:{elementIDs:context.elementIDs,summary:context.summary}});setOpened(false);setPrompt('');};
 return <div className={`selection-ask flow-controls${inspectionID ? " selection-ask-inline" : ""}`} style={context.position} onPointerDown={e=>e.stopPropagation()} onWheel={e=>e.stopPropagation()}>
  {!opened?<button type="button" onClick={()=>setOpened(true)} aria-label="Ask Gemini Lite about selection"><img src={googleIcon} alt="" aria-hidden="true"/><span>Ask Gemini Lite</span></button>:
  <form onSubmit={submit} aria-label="Ask about selected elements">
   <div className="selection-composer"><textarea autoFocus rows={1} value={prompt} maxLength={4000} placeholder="What should change here?" aria-label="Change requested for selection" onChange={e=>{setPrompt(e.target.value);e.target.style.height='32px';e.target.style.height=Math.min(160,Math.max(32,e.target.scrollHeight))+'px';}} onKeyDown={e=>{e.stopPropagation();if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();if(prompt.trim())submit(e);}}}/><button type="submit" disabled={!prompt.trim()} aria-label="Send selection follow-up"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 21V3M5 10l7-7 7 7" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"/></svg></button></div>
  </form>}
 </div>;
}
