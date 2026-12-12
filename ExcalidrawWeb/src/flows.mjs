// Resolve against the edited scene, not the original model's coordinates or bindings.
export function liveConnections(elements) {
  const live=elements.filter(e=>!e.isDeleted), ids=new Set(live.map(e=>e.id));
  return live.filter(element => element.type === 'arrow').flatMap(element => {
    const source = element.startBinding?.elementId ?? element.customData?.source;
    const target = element.endBinding?.elementId ?? element.customData?.target;
    if (!ids.has(source) || !ids.has(target)) return [];
    return [{id: element.customData?.codexEdgeID || element.id, source, target, element}];
  });
}
export function nodeTitle(elements,id) {
  const live=elements.filter(e=>!e.isDeleted),node=live.find(e=>e.id===id);
  const bound=live.find(e=>e.type==='text'&&e.containerId===id);
  const caption=live.find(e=>e.type==='text'&&e.id===`${id}-title`);
  return bound?.text||caption?.text||node?.customData?.title||'Service';
}
export function availableFlows(elements, provided=[]) {
  const connections=liveConnections(elements),byID=new Map(connections.map(e=>[e.id,e]));
  if(provided.length)return provided.map(flow=>({...flow,suggested:false,valid:flow.steps.length>0&&flow.steps.every(step=>{const edge=byID.get(step.edgeID);return !!edge&&(!step.source||step.source===edge.source)&&(!step.target||step.target===edge.target);})}));
  // Old diagrams have no authored walkthrough. Suggest bounded graph paths and
  // label them as suggestions rather than inventing an execution order.
  const sources=[...new Set(connections.map(e=>e.source))];
  let roots=sources.filter(id=>!connections.some(e=>e.target===id));
  if(!roots.length)roots=sources.slice(0,1);
  const paths=[];
  function visit(id,path,seen){
    if(paths.length>=8)return;
    const next=connections.filter(e=>e.source===id&&!seen.has(e.target));
    if((!next.length||path.length>=24)&&path.length){paths.push(path);return;}
    for(const e of next)visit(e.target,[...path,e],new Set([...seen,e.target]));
  }
  for(const root of roots)visit(root,[],new Set([root]));
  return paths.map((path,index)=>({id:`suggested-${index}`,title:`${nodeTitle(elements,path[0].source)} → ${nodeTitle(elements,path.at(-1).target)}`,suggested:true,valid:true,steps:path.map(e=>({edgeID:e.id,explanation:`${nodeTitle(elements,e.source)} → ${nodeTitle(elements,e.target)}${elements.find(x=>!x.isDeleted&&x.id===`${e.element.id}-label`)?.text ? ': '+elements.find(x=>x.id===`${e.element.id}-label`).text : ''}.`}))}));
}
export function edgePath(element,transform) {
  const angle=element.angle||0,cx=element.x+element.width/2,cy=element.y+element.height/2;
  return (element.points||[]).map(([px,py])=>{
    const x=element.x+px,y=element.y+py,dx=x-cx,dy=y-cy;
    return transform({sceneX:cx+dx*Math.cos(angle)-dy*Math.sin(angle),sceneY:cy+dx*Math.sin(angle)+dy*Math.cos(angle)});
  });
}
export function pointAlong(points,progress) {
  if(!points.length)return {x:0,y:0};
  const lengths=points.slice(1).map((p,i)=>Math.hypot(p.x-points[i].x,p.y-points[i].y));
  let remaining=lengths.reduce((a,b)=>a+b,0)*Math.max(0,Math.min(1,progress));
  for(let i=0;i<lengths.length;i++){
    if(remaining<=lengths[i]&&lengths[i]>0){const t=remaining/lengths[i];return {x:points[i].x+(points[i+1].x-points[i].x)*t,y:points[i].y+(points[i+1].y-points[i].y)*t};}
    remaining-=lengths[i];
  }
  return points.at(-1);
}

export function smoothPath(points,rounded=false){
 if(!points.length)return '';
 let d=`M ${points[0].x} ${points[0].y}`;
 if(!rounded||points.length<3)return d+points.slice(1).map(p=>` L ${p.x} ${p.y}`).join('');
 // Catmull–Rom interpolation follows the same control-point convention used
 // by RoughJS for Excalidraw's rounded linear elements.
 for(let i=0;i<points.length-1;i++){
  const a=points[Math.max(0,i-1)],b=points[i],c=points[i+1],e=points[Math.min(points.length-1,i+2)];
  d+=` C ${b.x+(c.x-a.x)/6} ${b.y+(c.y-a.y)/6}, ${c.x-(e.x-b.x)/6} ${c.y-(e.y-b.y)/6}, ${c.x} ${c.y}`;
 }
 return d;
}
