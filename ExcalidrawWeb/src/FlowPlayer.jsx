import React,{useState,useEffect,useRef,useMemo} from 'react';
import {sceneCoordsToViewportCoords} from '@excalidraw/excalidraw';
import {availableFlows,liveConnections,edgePath,pointAlong,nodeTitle,smoothPath} from './flows.mjs';
export function FlowPlayer({editor,epoch}) {
  const [open,setOpen]=useState(false),[flowID,setFlowID]=useState(null),[step,setStep]=useState(0),[playing,setPlaying]=useState(false),[progress,setProgress]=useState(0),[sceneVersion,redraw]=useState(0);
  const progressRef=useRef(0),pathRef=useRef(null);
  useEffect(()=>{setOpen(false);setPlaying(false);setStep(0);setProgress(0);progressRef.current=0;},[epoch]);
  useEffect(()=>{const refresh=()=>redraw(n=>n+1);window.addEventListener('diagram-scene-changed',refresh);return()=>window.removeEventListener('diagram-scene-changed',refresh);},[]);
  const {elements,flows}=useMemo(()=>{
    const elements=editor?.getSceneElements()||[];
    const provided=elements.find(e=>!e.isDeleted&&e.id==='gemini-task')?.customData?.diagramFlows||[];
    return {elements,flows:availableFlows(elements,provided)};
  },[editor,epoch,sceneVersion]);
  const flow=flows.find(f=>f.id===flowID)||flows[0];
  const current=flow?.steps[step],connection=liveConnections(elements).find(e=>e.id===current?.edgeID);
  const valid=flow?.valid&&!!connection;
  useEffect(()=>{if(!valid)setPlaying(false);},[valid]);
  useEffect(()=>{
    if(!playing||!valid)return;
    let frame,last;
    const tick=now=>{
      if(document.hidden){last=now;frame=requestAnimationFrame(tick);return;}
      if(last!==undefined)progressRef.current+=Math.min(now-last,100)/2200;
      last=now;
      if(progressRef.current>=1.15){
        progressRef.current=0;setProgress(0);
        if(step+1>=flow.steps.length){setProgress(1);progressRef.current=1;setPlaying(false);return;}
        setStep(s=>s+1);return;
      }
      setProgress(Math.min(1,progressRef.current));frame=requestAnimationFrame(tick);
    };
    frame=requestAnimationFrame(tick);return()=>cancelAnimationFrame(frame);
  },[playing,valid,step,flow?.id,flow?.steps.length]);
  useEffect(()=>{if(!open)return;const key=e=>{if(e.key==='Escape'){setOpen(false);setPlaying(false);}};window.addEventListener('keydown',key);return()=>window.removeEventListener('keydown',key);},[open]);
  function go(index){setPlaying(false);progressRef.current=0;setProgress(0);setStep(index);}
  function play(){if(!valid)return;if(!playing&&step===flow.steps.length-1&&progress>=1)go(0);setPlaying(p=>!p);}
  const state=editor?.getAppState(),points=connection&&state?edgePath(connection.element,p=>sceneCoordsToViewportCoords(p,state)):[];
  const pathData=smoothPath(points,!!connection?.element.roundness);
  let marker=pointAlong(points,progress);
  if(pathRef.current&&pathRef.current.getAttribute('d')===pathData){const p=pathRef.current.getPointAtLength(pathRef.current.getTotalLength()*progress);marker={x:p.x,y:p.y};}
  return <>
    {open&&valid&&<svg className="flow-overlay" aria-hidden="true"><path ref={pathRef} d={pathData} fill="none" stroke="#315bc9" strokeWidth="3" strokeLinejoin="round" strokeLinecap="round"/><circle cx={marker.x} cy={marker.y} r="7" fill="#315bc9" stroke="white" strokeWidth="2"/></svg>}
    {!open&&flows.length>0&&<button className="flow-launch flow-controls" onClick={()=>{setOpen(true);setFlowID(flow?.id);go(0);}}>▷ Flows <span>{flows.length}</span></button>}
    {open&&<section className="flow-player flow-controls" aria-label="Flow walkthrough" onPointerDown={e=>e.stopPropagation()} onWheel={e=>e.stopPropagation()}>
      <header><select aria-label="Choose flow" value={flow?.id||''} onChange={e=>{setFlowID(e.target.value);go(0);}}>{flows.map(f=><option key={f.id} value={f.id}>{f.title}</option>)}</select><button aria-label="Close flow" onClick={()=>{setOpen(false);setPlaying(false);}}>×</button></header>
      <div className="flow-caption"><span>{flow?.suggested?'Suggested path · diagram only':'Design walkthrough · diagram only'}</span><strong>{valid?`${nodeTitle(elements,connection.source)} → ${nodeTitle(elements,connection.target)}`:'This flow needs updating'}</strong><p>{valid?current.explanation:'A connection used by this flow was removed or disconnected. Update the diagram to regenerate the walkthrough.'}</p></div>
      <footer><div><button aria-label="Previous flow step" disabled={!valid||step===0} onClick={()=>go(step-1)}>←</button><button aria-label={playing?'Pause flow':'Play flow'} disabled={!valid} onClick={play}>{playing?'Ⅱ':'▷'}</button><button aria-label="Next flow step" disabled={!valid||step+1>=flow.steps.length} onClick={()=>go(step+1)}>→</button></div><span aria-live="polite">{step+1} / {flow?.steps.length||0}</span><button aria-label="Fit diagram" onClick={()=>editor.scrollToContent(elements,{fitToContent:true,viewportZoomFactor:0.8,animate:false})}>Fit</button></footer>
    </section>}
  </>;
}
