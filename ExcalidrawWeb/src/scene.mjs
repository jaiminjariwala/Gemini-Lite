import {compoundLayout} from './layout.mjs';
import { serviceFiles } from './service-icons.mjs';

const W = 240, H = 144;
export function nodeSize(node) {
 if(serviceFor(node).cloud)return {width:112,height:112};
 if(node.shape==='circle')return {width:130,height:130};
 if(node.shape==='ellipse')return {width:190,height:80};
 if(node.shape==='diamond')return {width:210,height:145};
 return {width:W,height:H};
}
const colors={blue:'#a5d8ff',green:'#b2f2bb',yellow:'#ffec99',pink:'#ffc9c9',purple:'#d0bfff',orange:'#ffd8a8',neutral:'#f1f3f5'};
function captionFor(node){
 const service=serviceFor(node);
 if(service.cloud)return {text:node.title+' '+service.name,width:Math.max(220,node.title.length*13),height:90};
 if(service.key!=='client'&&node.title.toLowerCase()!==service.name.toLowerCase())return {text:service.name,width:Math.max(160,service.name.length*10),height:55};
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
  if(graph.groups?.length && !(graph.constraints||[]).length)return 45;
  const lines = (graph.constraints || []).slice(0,4).reduce((n,t)=>n+wrap(t,37,2).split('\n').length,1);
  return Math.max(180, lines * 29 + 45);
}
export async function layoutGraph(graph) { return compoundLayout(graph,nodeSize,captionFor,headerHeight(graph)); }
export async function skeletonForGraph(graph) {
  if (!graph?.nodes?.length) return [];
  const laid = await layoutGraph(graph), result = [];
  const grouped=!!graph.groups?.length,fontFamily=grouped?2:1;
  const common = {strokeColor:'#252525',strokeWidth:grouped?1.5:2.2,roughness:grouped?0:0.65,fillStyle:'solid'};
  const groupDepth=group=>{let depth=0,parent=group.parentID;while(parent){depth++;parent=laid.groups.find(g=>g.id===parent)?.parentID;}return depth;};
  for(const group of [...(laid.groups||[])].sort((a,b)=>groupDepth(a)-groupDepth(b))){
    result.push({...common,id:group.id,type:'rectangle',x:group.x,y:group.y,width:group.width,height:group.height,roundness:{type:3},backgroundColor:colors[group.color]||'#f1f3f5',roughness:0,strokeWidth:1.5,customData:{codexGroupID:group.id,parentID:group.parentID}});
    result.push({id:`${group.id}-heading`,type:'text',x:group.x+24,y:group.y+17,text:group.title,fontFamily,fontSize:25,strokeColor:'#252525',customData:{codexGroupID:group.id}});
  }
  for (const edge of laid.edges) {
    if (!edge.route) continue;
    const route = edge.route,points=route.points,first=points[0],last=points.at(-1);
    result.push({...common,id:edge.id,type:'arrow',x:first.x,y:first.y,width:last.x-first.x,height:last.y-first.y,
      points:points.map(p=>[p.x-first.x,p.y-first.y]),endArrowhead:'arrow',roundness:points.length>2?{type:2}:null,
      start:{id:edge.source},end:{id:edge.target},customData:{codexEdgeID:edge.id}});
    if (edge.label) {
      const label=wrap(edge.label,22,2),box=route.label;
      if(box)result.push({id:`${edge.id}-label`,type:'text',x:box.x+box.width/2,y:box.y,text:label,fontFamily,fontSize:20,textAlign:'center',strokeColor:'#252525'});
    }
  }
  for (const node of laid.nodes) {
    const service=serviceFor(node),groupIds=[node.id+'-group'];
    const customData={codexNodeID:node.id,title:node.title,service:node.service,responsibilities:node.detail,parentID:node.parentID};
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
        roundness:shape==='rectangle'&&node.shape!=='rectangle'?{type:3}:null,backgroundColor:colors[node.color]||'#a5d8ff',groupIds,customData,
        label:{text:wrap(node.title,18,3),fontFamily,fontSize:grouped?20:28,textAlign:'center',verticalAlign:'middle'}});
      if (!client && node.title.toLowerCase()!==service.name.toLowerCase()) result.push({id:`${node.id}-service`,type:'text',x:node.x+12,y:node.y+node.height+16,text:wrap(service.name,26,2),fontFamily,fontSize:18,strokeColor:'#666666',groupIds,customData});
    }
  }

  const header={...common,strokeColor:grouped?'transparent':'#666666',strokeStyle:grouped?'solid':'dashed',backgroundColor:'transparent',roundness:{type:3}};
  result.push({...header,id:'gemini-task',type:'rectangle',x:55,y:25,width:555,height:headerHeight(graph),groupIds:['task-header'],customData:{diagramFlows:(graph.flows||[]).map(flow=>({...flow,steps:flow.steps.map(step=>{const edge=graph.edges.find(e=>e.id===step.edgeID);return {...step,source:edge?.source,target:edge?.target};})}))}});
  result.push({id:'gemini-task-text',type:'text',x:80,y:grouped?25:60,text:(grouped?'':'Task: ')+wrap(graph.title,grouped?65:30,3),fontFamily,fontSize:27,strokeColor:'#666666',groupIds:['task-header']});
  const constraints=(graph.constraints||[]).slice(0,4);
  const constraintText=constraints.length?'Constraints:\n'+constraints.map(t=>'• '+wrap(t,37,2)).join('\n'):'Constraints:\nNot specified yet';
  if(constraints.length||!grouped){result.push({...header,id:'gemini-constraints',type:'rectangle',x:650,y:25,width:590,height:headerHeight(graph),groupIds:['constraints-header']});
  result.push({id:'gemini-constraints-text',type:'text',x:675,y:48,text:constraintText,fontFamily,fontSize:22,strokeColor:'#666666',groupIds:['constraints-header']});}
  let noteY = Math.max(...laid.nodes.map(n=>n.y+n.height))+170;
  for (const [index,note] of (graph.notes||[]).entries()) {
    const node=laid.nodes.find(n=>n.id===note.nodeID); if(!node)continue;
    result.push({...common,id:`gemini-note-${index}`,type:'rectangle',x:55+index*330,y:noteY,width:280,height:140,
      backgroundColor:'#f8c2d5',strokeWidth:1.8,roughness:1.1,
      label:{text:wrap(note.text,23,4),fontFamily,fontSize:22,textAlign:'center'},customData:{noteFor:note.nodeID}});
  }
  return result;
}
export function safeAppState(state) {
  return { viewBackgroundColor: state.viewBackgroundColor, scrollX: state.scrollX, scrollY: state.scrollY, zoom: state.zoom, gridSize: state.gridSize };
}
