import {diagramColors} from './diagram-style.mjs';
import {nodeTitle} from './flows.mjs';
const palette={...Object.fromEntries(Object.entries(diagramColors).map(([name,hex])=>[hex,name])),'#a5d8ff':'blue','#b2f2bb':'green','#ffec99':'yellow','#ffc9c9':'pink','#d0bfff':'purple','#ffd8a8':'orange','#f1f3f5':'neutral'};
export function editedGraph(elements){
 const live=elements.filter(e=>!e.isDeleted),bases=live.filter(e=>e.id===e.customData?.codexNodeID),containers=live.filter(e=>e.id===e.customData?.codexGroupID);
 const ids=new Set([...bases,...containers].map(e=>e.id));
 const groups=containers.map(e=>({id:e.id,title:live.find(t=>t.id===`${e.id}-heading`)?.text||'Group',parentID:e.customData.parentID,color:palette[e.backgroundColor]||'neutral'}));
 const nodes=bases.map(e=>({id:e.id,title:nodeTitle(live,e.id),service:live.find(t=>t.id===`${e.id}-service`)?.text||e.customData.service||'',detail:e.customData.responsibilities||'',parentID:e.customData.parentID,shape:e.type==='ellipse'?'ellipse':e.type==='diamond'?'diamond':'roundedRectangle',color:palette[e.backgroundColor]||'blue',x:0,y:0}));
 const edges=live.filter(e=>e.type==='arrow'&&ids.has(e.startBinding?.elementId)&&ids.has(e.endBinding?.elementId)).map(e=>({id:e.id,source:e.startBinding.elementId,target:e.endBinding.elementId,label:live.find(t=>t.id===`${e.id}-label`||t.containerId===e.id)?.text||''}));
 const flows=live.find(e=>e.id==='gemini-task')?.customData?.diagramFlows||[];
 return {presentation:live.find(e=>e.id==='gemini-task')?.customData?.presentation,title:live.find(e=>e.id==='gemini-task-text')?.text.replace(/^Task: /,'')||'Architecture',nodes,groups,edges,flows,constraints:[],notes:[]};
}
export function managedElementIDs(elements){
 const bases=new Set(elements.filter(e=>e.customData?.codexNodeID||e.customData?.codexGroupID||e.customData?.codexEdgeID).map(e=>e.id));
 const edgeIDs=new Set(elements.filter(e=>e.customData?.codexEdgeID).map(e=>e.id));
 for(const e of elements)if(bases.has(e.containerId)||[...edgeIDs].some(id=>e.id===`${id}-label`))bases.add(e.id);
 return bases;
}
