import {interfaceElements,containedUI} from './interface.mjs';
import {diagramStyle,nodeFill,groupFill} from './diagram-style.mjs';
import {compoundLayout} from './layout.mjs';
import { serviceFiles } from './service-icons.mjs';

const W = 220, H = 96;
export function nodeSize(node) {
 if(serviceFor(node).cloud)return {width:96,height:96};
 if(node.shape==='circle')return {width:130,height:130};
 if(node.shape==='ellipse')return {width:190,height:80};
 if(node.shape==='diamond')return {width:210,height:145};
 return {width:W,height:H};
}
function captionFor(node){
 const service=serviceFor(node);
 if(service.cloud){const title=wrap(node.title,22,2),extra=node.title.toLowerCase()!==service.name.toLowerCase();return {text:title+(extra?' '+service.name:''),width:Math.min(230,Math.max(140,...title.split('\n').map(t=>t.length*13),extra?service.name.length*10:0)),height:title.split('\n').length*30+(extra?36:18)};}
 if(service.key!=='client'&&node.title.toLowerCase()!==service.name.toLowerCase())return {text:service.name,left:12,width:Math.min(260,Math.max(64,...wrap(service.name,26,2).split('\n').map(t=>t.length*10))),height:wrap(service.name,26,2).split('\n').length*22+12};
 return null;
}
const definitions = [
  [/\bgcs\b|google cloud storage|gcp.*storage|^cloud storage$/i,'gcp-storage','Cloud Storage'],
  [/cloud run/i,'gcp-run','Cloud Run'],
  [/cloud sql/i,'gcp-sql','Cloud SQL'],
  [/compute engine/i,'gcp-compute','Compute Engine'],
  [/bigquery/i,'gcp-bigquery','BigQuery'],
  [/\bs3\b|simple storage/i, 's3', 'Amazon S3'],
  [/lambda/i, 'lambda', 'AWS Lambda'],
  [/\bec2\b/i, 'ec2', 'Amazon EC2'],
  [/aws.*api gateway|amazon.*api gateway|api gateway.*aws/i, 'apigateway', 'API Gateway'],
  [/cloudfront/i, 'cloudfront', 'CloudFront'],
  [/dynamodb/i, 'dynamodb', 'DynamoDB'],
  [/\brds\b/i, 'rds', 'Amazon RDS'],
  [/elasticache/i, 'redis', 'ElastiCache'],
  [/\bsqs\b|simple queue/i, 'sqs', 'Amazon SQS'],
  [/kinesis/i, 'kinesis', 'Kinesis']
];
export function serviceFor(node) {
  const found = definitions.find(([pattern]) => pattern.test(node.service));
  if (found) return { key: found[1], name: found[2], file: serviceFiles[found[1]], cloud:true };
  const text = `${node.title} ${node.service}`;
  const kind = /database|postgres|mysql|mongo|cassandra|redis|cache/i.test(text) ? 'database'
    : /storage|bucket/i.test(text) ? 'storage' : /client|browser|mobile|web app/i.test(text) ? 'client'
    : /cdn|delivery|network/i.test(text) ? 'network' : /queue|event|kafka/i.test(text) ? 'queue' : 'service';
  return { key: kind, name: node.service, file: genericFile(kind) };
}
function genericFile(kind) {
  const shapes = {
    database: '<ellipse cx="32" cy="15" rx="20" ry="8"/><path d="M12 15v34c0 11 40 11 40 0V15M12 32c0 11 40 11 40 0"/>',
    storage: '<path d="M13 15h38l-5 37H18z"/><ellipse cx="32" cy="15" rx="19" ry="7"/><path d="M23 29q9 14 18 0"/>',
    client: '<rect x="7" y="10" width="50" height="35" rx="4"/><path d="M32 45v10M20 55h24"/>',
    network: '<circle cx="32" cy="32" r="24"/><ellipse cx="32" cy="32" rx="10" ry="24"/><path d="M9 23h46M9 41h46"/>',
    queue: '<rect x="8" y="14" width="48" height="36" rx="5"/><path d="M18 25h28M18 33h28M18 41h17"/>',
    service: '<rect x="10" y="9" width="44" height="46" rx="8"/><path d="m26 23-8 9 8 9m12-18 8 9-8 9"/>'
  };
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><g fill="none" stroke="#526a84" stroke-width="3" stroke-linecap="round" stroke-linejoin="round">${shapes[kind]}</g></svg>`;
  return { id: `gemini-generic-${kind}`, dataURL: `data:image/svg+xml,${encodeURIComponent(svg)}`, mimeType: 'image/svg+xml', created: 1, lastRetrieved: 1 };
}
export function filesForGraph(graph) {
  if(graph?.presentation==='wireframe')return {};
  return Object.fromEntries((graph?.nodes || []).map(node => { const file = serviceFor(node).file; return [file.id, file]; }));
}
function wrap(text, width, maxLines = 3) {
  const words = String(text || '').replace(/\s+/g, ' ').trim().split(' '), lines = [];
  for (const word of words) {
    if (!lines.length || lines.at(-1).length + word.length + 1 > width) lines.push(word);
    else lines[lines.length - 1] += ' ' + word;
  }
  if (lines.length > maxLines) { lines.length = maxLines; lines[maxLines - 1] = lines.at(-1).slice(0, width - 1) + '…'; }
  return lines.join('\n');
}
function headerHeight(graph) {
 const titleLines=wrap(graph.title,42,4).split('\n').length;
 const constraints=(graph.constraints||[]).join(' · ');
 return titleLines*28+(constraints?wrap(constraints,55,5).split('\n').length*21+26:12);
}
export async function layoutGraph(graph) { return compoundLayout(graph,nodeSize,captionFor,headerHeight(graph)); }
export function roundedWaypoints(points){
 // Fillet the routed polyline explicitly. Curve interpolation through square
 // corners overshoots their tangents, producing hooks and tiny reverse bends.
 const clean=[];
 for(const p of points){
  if(clean.length&&Math.hypot(p.x-clean.at(-1).x,p.y-clean.at(-1).y)<.001)continue;
  while(clean.length>1){
   const a=clean.at(-2),b=clean.at(-1);
   if(Math.abs((b.x-a.x)*(p.y-b.y)-(b.y-a.y)*(p.x-b.x))>.001 || (b.x-a.x)*(p.x-b.x)+(b.y-a.y)*(p.y-b.y)<0)break;
   clean.pop();
  }
  clean.push(p);
 }
 if(clean.length<3)return clean;
 const out=[clean[0]];
 for(let i=1;i<clean.length-1;i++){
  const a=clean[i-1],p=clean[i],b=clean[i+1];
  const before=Math.hypot(p.x-a.x,p.y-a.y),after=Math.hypot(b.x-p.x,b.y-p.y);
  // Reserve a full arrowhead-length approach to the destination.
  const r=Math.max(0,Math.min(14,before/2,after/2,i===clean.length-2?after-50:Infinity));
  if(r<.01){out.push(p);continue;}
  const entry={x:p.x+(a.x-p.x)*r/before,y:p.y+(a.y-p.y)*r/before};
  const exit={x:p.x+(b.x-p.x)*r/after,y:p.y+(b.y-p.y)*r/after};
  out.push(entry);
  // Dense quadratic samples have subpixel error at normal canvas zoom and
  // remain ordinary editable Excalidraw arrow points with live bindings.
  for(let step=1;step<=12;step++){
   const t=step/12,u=1-t;
   out.push({x:u*u*entry.x+2*u*t*p.x+t*t*exit.x,y:u*u*entry.y+2*u*t*p.y+t*t*exit.y});
  }
 }
 out.push(clean.at(-1));return out;
}
export function wireframeSkeleton(graph) {
 const result=[{id:'wireframe-title',type:'text',x:40,y:20,text:graph.title,fontFamily:1,fontSize:28,strokeColor:'#252525'}];
 const nodes=(graph.nodes||[]).map(n=>({...n,width:n.width||240,height:n.height||100,y:n.y+80}));
 // Paint screen and panel boundaries first, then their contained controls.
 for(const node of [...nodes].sort((a,b)=>b.width*b.height-a.width*a.height)){
  if(node.ui?.kind){result.push(...interfaceElements(node,{children:containedUI(node,nodes)}));continue;}
  const groupIds=[node.id+'-wireframe'];
  result.push({id:node.id,type:node.shape==='circle'||node.shape==='ellipse'?'ellipse':'rectangle',x:node.x,y:node.y,width:node.width,height:node.height,strokeColor:'#42474d',strokeWidth:1.6,backgroundColor:'#ffffff',fillStyle:'solid',roughness:.4,roundness:node.shape==='roundedRectangle'?{type:3}:null,groupIds,customData:{wireframeNodeID:node.id,title:node.title,service:node.service,responsibilities:node.detail}});
  const nearby=nodes.filter(n=>n.id!==node.id&&n.x>node.x&&n.x<node.x+node.width&&n.y<node.y+42&&n.y+n.height>node.y+10);
  const textWidth=nearby.length?Math.min(...nearby.map(n=>n.x-node.x-24)):node.width-24;
  const text=wrap(node.title+(node.service&&node.service!==node.title?' · '+node.service:''),Math.max(8,Math.floor(textWidth/12)),nearby.length?1:Math.max(1,Math.floor((node.height-16)/27)));
  result.push({id:node.id+'-content',type:'text',x:node.x+12,y:node.y+10,text,fontFamily:1,fontSize:22,strokeColor:'#30363d',groupIds,customData:{wireframeNodeID:node.id}});
 }
 for(const edge of graph.edges||[]){
  const a=nodes.find(n=>n.id===edge.source),b=nodes.find(n=>n.id===edge.target);if(!a||!b)continue;
  const right=b.x>=a.x+a.width,start={x:right?a.x+a.width:a.x+a.width/2,y:right?a.y+a.height/2:a.y+a.height},end={x:right?b.x:b.x+b.width/2,y:right?b.y+b.height/2:b.y};
  result.push({id:edge.id,type:'arrow',x:start.x,y:start.y,points:[[0,0],[end.x-start.x,end.y-start.y]],strokeColor:'#646c76',strokeWidth:1.6,roughness:0,endArrowhead:'arrow',start:{id:a.id},end:{id:b.id},customData:{codexEdgeID:edge.id}});
  if(edge.label)result.push({id:edge.id+'-label',type:'text',x:(start.x+end.x)/2,y:(start.y+end.y)/2-26,text:wrap(edge.label,24,2),fontFamily:1,fontSize:18,strokeColor:'#646c76'});
 }
 const bottom=Math.max(160,...nodes.map(n=>n.y+n.height))+36;
 for(const [i,note] of (graph.notes||[]).entries())result.push({id:'wireframe-note-'+i,type:'rectangle',x:40+i*300,y:bottom,width:280,height:140,backgroundColor:diagramStyle.note,strokeColor:'#646c76',fillStyle:'solid',roughness:.4,label:{text:wrap(note.text,25,5),fontFamily:1,fontSize:20},customData:{noteFor:note.nodeID}});
 return result;
}
export async function skeletonForGraph(graph) {
  if (!graph?.nodes?.length) return [];
  if(graph.presentation==='wireframe')return wireframeSkeleton(graph);
  const laid = await layoutGraph(graph), result = [];
  const grouped=!!graph.groups?.length,fontFamily=1;
  const common = {strokeColor:'#252525',strokeWidth:grouped?1.5:2.2,roughness:grouped?0:0.2,fillStyle:'solid'};
  const groupDepth=group=>{let depth=0,parent=group.parentID;while(parent){depth++;parent=laid.groups.find(g=>g.id===parent)?.parentID;}return depth;};
  for(const group of [...(laid.groups||[])].sort((a,b)=>groupDepth(a)-groupDepth(b))){
    result.push({...common,id:group.id,type:'rectangle',x:group.x,y:group.y,width:group.width,height:group.height,roundness:{type:3},backgroundColor:groupFill(group),roughness:0,strokeWidth:1.5,customData:{codexGroupID:group.id,parentID:group.parentID,title:group.title,color:group.color}});
    result.push({id:`${group.id}-heading`,type:'text',x:group.x+24,y:group.y+17,text:group.title,fontFamily,fontSize:25,strokeColor:'#252525',customData:{codexGroupID:group.id}});
  }
  for (const edge of laid.edges) {
    if (!edge.route) continue;
    const route = edge.route,points=roundedWaypoints(route.points),first=points[0],last=points.at(-1);
    result.push({...common,id:edge.id,type:'arrow',x:first.x,y:first.y,width:last.x-first.x,height:last.y-first.y,
      points:points.map(p=>[p.x-first.x,p.y-first.y]),endArrowhead:'arrow',roundness:null,roughness:0,
      start:{id:edge.source},end:{id:edge.target},customData:{codexEdgeID:edge.id}});
    if (edge.label) {
      const label=wrap(edge.label,22,2),box=route.label;
      if(box)result.push({id:`${edge.id}-label`,type:'text',x:box.x+box.width/2,y:box.y,text:label,fontFamily,fontSize:20,textAlign:'center',strokeColor:'#252525'});
    }
  }
  for (const node of laid.nodes) {
    const service=serviceFor(node),groupIds=[node.id+'-group'];
    const customData={codexNodeID:node.id,title:node.title,service:node.service,responsibilities:node.detail,parentID:node.parentID,color:node.color};
    if (service.cloud) {
      // Invisible bindable hit area, exactly the size of the service icon.
      // The cloud icon itself is the visual node; there is no visible blue box.
      result.push({id:node.id,type:'rectangle',x:node.x,y:node.y,width:node.width,height:node.height,strokeColor:'transparent',backgroundColor:'transparent',roughness:0,groupIds,customData});
      result.push({id:`${node.id}-icon`,type:'image',x:node.x,y:node.y,width:node.width,height:node.height,fileId:service.file.id,status:'saved',scale:[1,1],groupIds,customData});
      result.push({id:`${node.id}-title`,type:'text',x:node.x+node.width/2,y:node.y+node.height+12,autoResize:true,text:wrap(node.title,22,2),fontFamily,fontSize:24,textAlign:'center',strokeColor:'#252525',groupIds,customData});
      if (node.title.toLowerCase()!==service.name.toLowerCase()) result.push({id:`${node.id}-service`,type:'text',x:node.x+node.width/2,y:node.y+node.height+20+wrap(node.title,22,2).split('\n').length*30,autoResize:true,text:wrap(service.name,23,1),fontFamily,fontSize:18,textAlign:'center',strokeColor:'#666666',groupIds,customData});
    } else {
      const client = service.key==='client';
      const shape=node.shape==='circle'||node.shape==='ellipse'?'ellipse':node.shape==='diamond'?'diamond':node.shape==='rectangle'||node.shape==='roundedRectangle'?'rectangle':client?'ellipse':'rectangle';
      result.push({...common,id:node.id,type:shape,x:node.x,y:node.y,width:node.width,height:node.height,
        roundness:shape==='rectangle'&&node.shape!=='rectangle'?{type:3}:null,backgroundColor:nodeFill(node),groupIds,customData,
        label:{text:wrap(node.title,18,3),fontFamily,fontSize:grouped?20:24,textAlign:'center',verticalAlign:'middle'}});
      if (!client && node.title.toLowerCase()!==service.name.toLowerCase()) result.push({id:`${node.id}-service`,type:'text',x:node.x+12,y:node.y+node.height+16,text:wrap(service.name,26,2),fontFamily,fontSize:18,strokeColor:'#666666',groupIds,customData});
    }
  }

  const constraints=(graph.constraints||[]).slice(0,6),headerWidth=Math.max(560,Math.min(1100,laid.width));
  const header={...common,strokeColor:constraints.length?'#b8b8bd':'transparent',strokeStyle:'dashed',backgroundColor:'transparent',roundness:{type:3}};
  result.push({...header,id:'gemini-task',type:'rectangle',x:55,y:20,width:headerWidth,height:headerHeight(graph),groupIds:['task-header'],customData:{diagramFlows:(graph.flows||[]).map(flow=>({...flow,steps:flow.steps.map(step=>{const edge=graph.edges.find(e=>e.id===step.edgeID);return {...step,source:edge?.source,target:edge?.target};})}))}});
  const title=wrap(graph.title,42,4);
  result.push({id:'gemini-task-text',type:'text',x:75,y:30,text:title,fontFamily,fontSize:24,strokeColor:'#555555',groupIds:['task-header']});
  if(constraints.length)result.push({id:'gemini-constraints-text',type:'text',x:75,y:38+title.split('\n').length*28,text:wrap(constraints.join(' · '),55,5),fontFamily,fontSize:16,strokeColor:'#777777',groupIds:['task-header']});
  const noteY=Math.max(...laid.nodes.map(n=>n.y+n.height+(captionFor(n)?.height||0)),...(laid.groups||[]).map(g=>g.y+g.height))+45;
  for(const [index,note]of(graph.notes||[]).entries()){
   if(!laid.nodes.some(n=>n.id===note.nodeID))continue;
   const text=wrap(note.text,26,7),height=Math.max(70,text.split('\n').length*23+20);
   result.push({...common,id:`gemini-note-${index}`,type:'rectangle',x:55+index*285,y:noteY,width:270,height,backgroundColor:diagramStyle.note,strokeWidth:1.3,roughness:.5,label:{text,fontFamily,fontSize:18,textAlign:'center'},customData:{noteFor:note.nodeID}});
  }
  return result;
}
export function safeAppState(state) {
  return { viewBackgroundColor: state.viewBackgroundColor, scrollX: state.scrollX, scrollY: state.scrollY, zoom: state.zoom, gridSize: state.gridSize };
}
