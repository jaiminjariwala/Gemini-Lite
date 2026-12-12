import {foldedCandidates} from './compact.mjs';
import ELK from 'elkjs/lib/elk.bundled.js';
const elk=new ELK();
export function simplifyRoute(points){
 const clean=points.filter((p,i,a)=>!i||Math.hypot(p.x-a[i-1].x,p.y-a[i-1].y)>.1);
 return clean.filter((p,i,a)=>!i||i===a.length-1||Math.abs((p.x-a[i-1].x)*(a[i+1].y-p.y)-(p.y-a[i-1].y)*(a[i+1].x-p.x))>.1);
}
// Independent containers with only cross-container messages should stay aligned,
// rather than being staggered by a layered algorithm's cycle-breaking pass.
function independentContainers(graph,sizeFor,captionFor,headerHeight){
 const groups=graph.groups||[],entities=[...groups,...graph.nodes],byID=new Map(entities.map(n=>[n.id,n]));
 const rootID=id=>{let n=byID.get(id);while(n?.parentID)n=byID.get(n.parentID);return n?.id;};
 const roots=groups.filter(g=>!g.parentID);
 if(graph.direction==='down'||roots.length<2||graph.nodes.some(n=>!n.parentID)||graph.edges.some(e=>!graph.nodes.some(n=>n.id===e.source)||!graph.nodes.some(n=>n.id===e.target)||rootID(e.source)===rootID(e.target)))return null;
 function measure(group){
  const children=entities.filter(n=>n.parentID===group.id).map(n=>groups.some(g=>g.id===n.id)?measure(n):{...n,...sizeFor(n),caption:captionFor(n)?.height||0});
  const horizontal=group.direction==='right',gap=45;
  const width=72+(horizontal?children.reduce((v,n)=>v+n.width,0)+Math.max(0,children.length-1)*gap:Math.max(180,...children.map(n=>n.width)));
  const height=102+(horizontal?Math.max(80,...children.map(n=>n.height+(n.caption||0))):children.reduce((v,n)=>v+n.height+(n.caption||0),0)+Math.max(0,children.length-1)*gap);
  return {...group,width,height,children};
 }
 const containers=roots.map(measure),nodes=[],laidGroups=[];
 function place(box,x,y){
  laidGroups.push({...box,x,y});let cursor=0;
  for(const child of box.children){
   const horizontal=box.direction==='right';
   const cx=x+36+(horizontal?cursor:(box.width-72-child.width)/2),cy=y+62+(horizontal?0:cursor);
   if(child.children)place(child,cx,cy);else nodes.push({...child,x:cx,y:cy});
   cursor+=(horizontal?child.width:child.height+(child.caption||0))+45;
  }
 }
 let x=55;for(const box of containers){place(box,x,headerHeight+40);x+=box.width+180;}
 const nodeMap=new Map(nodes.map(n=>[n.id,n]));
 const edges=graph.edges.map(e=>{
  const a=nodeMap.get(e.source),b=nodeMap.get(e.target),right=a.x<b.x;
  const start={x:right?a.x+a.width:a.x,y:a.y+a.height/2},end={x:right?b.x:b.x+b.width,y:b.y+b.height/2};
  const mid=(start.x+end.x)/2;
  const points=simplifyRoute([start,{x:mid,y:start.y},{x:mid,y:end.y},end]);
  const width=Math.min(240,Math.max(45,e.label.length*11));
  return {...e,route:{points,label:e.label?{x:mid-width/2,y:(start.y+end.y)/2-40,width,height:28}:null}};
 });
 // Use this arrangement only when its direct corridors clear every unrelated node.
 for(const edge of edges)for(let i=1;i<edge.route.points.length;i++){
  const a=edge.route.points[i-1],b=edge.route.points[i];
  for(const node of nodes.filter(n=>n.id!==edge.source&&n.id!==edge.target)){
   if(Math.max(a.x,b.x)>node.x-12&&Math.min(a.x,b.x)<node.x+node.width+12&&Math.max(a.y,b.y)>node.y-12&&Math.min(a.y,b.y)<node.y+node.height+12)return null;
  }
 }
 return {width:x-180,height:Math.max(...containers.map(g=>g.height)),nodes,groups:laidGroups,edges};
}
export async function compoundLayout(graph,sizeFor,captionFor,headerHeight,preferredAxis){
 const independent=independentContainers(graph,sizeFor,captionFor,headerHeight);if(independent)return independent;
 const groups=graph.groups||[],groupIDs=new Set(groups.map(g=>g.id));
 async function candidate(direction,wrapped=false){
  const options={
   'elk.algorithm':'layered','elk.direction':direction,'elk.hierarchyHandling':'INCLUDE_CHILDREN','elk.edgeRouting':'ORTHOGONAL',
   'elk.layered.cycleBreaking.strategy':'GREEDY_MODEL_ORDER',
   'elk.layered.nodePlacement.favorStraightEdges':'true','elk.layered.unnecessaryBendpoints':'false',
   'elk.spacing.nodeNode':preferredAxis?'36':'46','elk.layered.spacing.nodeNodeBetweenLayers':preferredAxis?'36':'68','elk.spacing.edgeNode':'28','elk.spacing.edgeEdge':'22',
   'elk.spacing.portPort':'28','elk.spacing.labelNode':'18','elk.spacing.labelLabel':'20','elk.edgeLabels.inline':'false','elk.edgeLabels.placement':'CENTER',
   'elk.padding':'[top=42,left=24,bottom=28,right=24]',
   ...(wrapped?{'elk.layered.wrapping.strategy':'MULTI_EDGE','elk.aspectRatio':'1.35'}:{})
  };
  const byID=new Map();
  // The canvas draws group titles itself. An ELK label reserves an extra side lane.
  for (const group of groups) {
   byID.set(group.id, {id:group.id, children:[], layoutOptions:{
    ...options,
    'elk.layered.cycleBreaking.strategy':'GREEDY',
    'elk.direction':group.direction === 'down' ? 'DOWN' : group.direction === 'right' ? 'RIGHT' : direction,
    'elk.padding':'[top=64,left=24,bottom=28,right=24]',
    'elk.nodeSize.constraints':'[MINIMUM_SIZE]',
    'elk.nodeSize.minimum':`(${Math.max(100, group.title.length * 14 + 48)}, 110)`
   }});
  }
  for(const node of graph.nodes){
   const caption=captionFor(node);
   byID.set(node.id,{id:node.id,...sizeFor(node),labels:caption?[{text:caption.text,width:caption.width,height:caption.height}]:[],layoutOptions:{'elk.nodeLabels.placement':caption?.left!==undefined?'OUTSIDE H_LEFT V_BOTTOM':'OUTSIDE H_CENTER V_BOTTOM'}});
  }
  const root={id:'gemini-layout-root',children:[],edges:graph.edges.map(e=>({id:e.id,sources:[e.source],targets:[e.target],labels:e.label?[{text:e.label,width:Math.min(240,Math.max(45,e.label.length*11)),height:28}]:[]})),layoutOptions:options};
  for(const entity of [...groups,...graph.nodes]){
   const parent=entity.parentID&&groupIDs.has(entity.parentID)?byID.get(entity.parentID):root;
   parent.children.push(byID.get(entity.id));
  }
  const entities=new Map([...groups,...graph.nodes].map(n=>[n.id,n]));
  const order=[...groups,...graph.nodes].map(n=>n.id);
  const ancestry=id=>{const chain=[id];let parent=entities.get(id)?.parentID;while(parent){chain.unshift(parent);parent=entities.get(parent)?.parentID;}return chain;};
  const authoredPosition = new Map();
  if(preferredAxis) graph.nodes.forEach((node,index)=>{for(const id of ancestry(node.id))if(!authoredPosition.has(id))authoredPosition.set(id,index);});
  const position = id => authoredPosition.get(id) ?? order.indexOf(id);
  for(const edge of root.edges){
   const source=edge.sources[0],target=edge.targets[0],a=ancestry(source),b=ancestry(target);
   let common=0;while(common<Math.min(a.length,b.length)&&a[common]===b[common])common++;
   const parent=common?entities.get(a[common-1]):null;
   const axis=parent?.direction==='down'?'DOWN':parent?.direction==='right'?'RIGHT':direction;
   const forward=position(a[common]||source)<=position(b[common]||target);
   const sides=axis==='RIGHT'?(forward?['EAST','WEST']:['WEST','EAST']):(forward?['SOUTH','NORTH']:['NORTH','SOUTH']);
   for(const [index,id] of [source,target].entries()){
    const node=byID.get(id),portID=`${edge.id}:${index}`;
    node.layoutOptions['elk.portConstraints']='FIXED_SIDE';
    const side = sides[index] === 'SOUTH' && !node.children && captionFor(entities.get(id))
      ? (index === 0 ? 'EAST' : 'WEST') : sides[index];
    (node.ports||=[]).push({id:portID,width:0,height:0,layoutOptions:{'elk.port.side':side}});
    if(index===0)edge.sources=[portID];else edge.targets=[portID];
   }
  }
  const laid=await elk.layout(root),offsets=new Map(),nodeMap=new Map(),edgeMap=new Map();
  function collect(container,ox,oy){
   const x=ox+(container.x||0),y=oy+(container.y||0);offsets.set(container.id,{x,y});nodeMap.set(container.id,{...container,x,y});
   for(const child of container.children||[])collect(child,x,y);
  }
  collect(laid,55,headerHeight+40);
  function collectEdges(container){
   for(const edge of container.edges||[]){
    const offset=offsets.get(edge.container||container.id)||offsets.get(container.id);
    const section=edge.sections?.[0];if(!section)continue;
    const points=simplifyRoute([section.startPoint,...(section.bendPoints||[]),section.endPoint].map(p=>({x:p.x+offset.x,y:p.y+offset.y})));
    const label=edge.labels?.[0];
    edgeMap.set(edge.id,{points,label:label?{x:label.x+offset.x,y:label.y+offset.y,width:label.width,height:label.height}:null});
   }
   for(const child of container.children||[])collectEdges(child);
  }
  collectEdges(laid);
  return {width:laid.width,height:laid.height,nodes:graph.nodes.map(n=>({...n,...sizeFor(n),x:nodeMap.get(n.id).x,y:nodeMap.get(n.id).y})),groups:groups.map(g=>({...g,x:nodeMap.get(g.id).x,y:nodeMap.get(g.id).y,width:nodeMap.get(g.id).width,height:nodeMap.get(g.id).height})),edges:graph.edges.map(e=>({...e,route:edgeMap.get(e.id)}))};
 }
 if(preferredAxis)return candidate(preferredAxis);
 const down=await candidate('DOWN'),right=await candidate('RIGHT');
 const candidates=[down,right,...foldedCandidates(graph,sizeFor,captionFor,headerHeight)];
 if(!groups.length&&graph.nodes.length>=5){try{candidates.push(await candidate('RIGHT',true));}catch{/* Compound/port combinations may not support wrapping; keep valid layouts. */}}
 const score=g=>Math.max(g.width/1.35,g.height);
 return candidates.reduce((best,next)=>score(next)<score(best)?next:best);

}
