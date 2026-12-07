import dagre from '@dagrejs/dagre';
import { serviceFiles } from './service-icons.mjs';

const W = 240, H = 144;
export function nodeSize(node) { return serviceFor(node).cloud ? {width:112,height:112} : {width:W,height:H}; }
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
  const lines = (graph.constraints || []).slice(0,4).reduce((n,t)=>n+wrap(t,37,2).split('\n').length,1);
  return Math.max(180, lines * 29 + 45);
}
function directionalLayout(graph, direction) {
  const g = new dagre.graphlib.Graph({ multigraph: true });
  g.setGraph({ rankdir: direction, ranksep: 125, nodesep: 120, edgesep: 40, marginx: 55, marginy: headerHeight(graph)+115 });
  g.setDefaultEdgeLabel(() => ({}));
  for (const node of graph.nodes || []) g.setNode(node.id, {...nodeSize(node),height:nodeSize(node).height+90});
  for (const edge of graph.edges || []) {
    if (!g.hasNode(edge.source) || !g.hasNode(edge.target)) continue;
    g.setEdge(edge.source, edge.target, { width: Math.min(260, Math.max(110, edge.label.length * 13)), height: 65, labelpos: 'c' }, edge.id);
  }
  dagre.layout(g);
  return { nodes: (graph.nodes || []).map(node => ({ ...node, ...nodeSize(node), x: g.node(node.id).x - g.node(node.id).width / 2, y: g.node(node.id).y - g.node(node.id).height / 2 })), edges: (graph.edges || []).map(edge => ({ ...edge, route: g.edge({v:edge.source,w:edge.target,name:edge.id}) })) };
}
export function layoutGraph(graph) {
  const candidates=['TB','LR'].map(direction=>directionalLayout(graph,direction));
  const score=layout=>{
    if(!layout.nodes.length)return 0;
    const width=Math.max(...layout.nodes.map(n=>n.x+n.width))-Math.min(...layout.nodes.map(n=>n.x));
    const height=Math.max(...layout.nodes.map(n=>n.y+n.height+90))-Math.min(...layout.nodes.map(n=>n.y));
    return Math.max(width/1.15,height);
  };
  return candidates.reduce((best,next)=>score(next)<score(best)*0.9?next:best);
}
function orthogonal(points) {
  const routed = [points[0]];
  for (const next of points.slice(1)) {
    const previous = routed.at(-1);
    if (Math.abs(previous.x - next.x) > 1 && Math.abs(previous.y - next.y) > 1) routed.push({x: next.x, y: previous.y});
    routed.push(next);
  }
  return routed.filter((p,i,a) => i === 0 || Math.abs(p.x-a[i-1].x) > 0.1 || Math.abs(p.y-a[i-1].y) > 0.1);
}
export function skeletonForGraph(graph) {
  if (!graph?.nodes?.length) return [];
  const laid = layoutGraph(graph), result = [];
  const common = {strokeColor:'#252525',strokeWidth:2.2,roughness:0.65,fillStyle:'solid'};
  const occupiedLabels = [];
  function labelPosition(x,y,width,height) {
    const obstacles = [...laid.nodes.map(n=>({x:n.x-(serviceFor(n).cloud?60:8),y:n.y-8,width:n.width+(serviceFor(n).cloud?120:24),height:n.height+100})),...occupiedLabels];
    const intersects = a => obstacles.some(b=>a.x < b.x+b.width && a.x+a.width>b.x && a.y<b.y+b.height && a.y+a.height>b.y);
    for (const [dx,dy] of [[0,0],[35,0],[-35,0],[70,0],[-70,0],[0,-40],[0,40],[35,-40],[35,40]]) {
      const rect={x:x-width/2+dx,y:y-height/2+dy,width,height};
      if (!intersects(rect)) { occupiedLabels.push(rect); return rect; }
    }
    const rect={x:x-width/2,y:y-height/2,width,height};occupiedLabels.push(rect);return rect;
  }
  for (const edge of laid.edges) {
    if (!edge.route) continue;
    const route = edge.route;
    const endpoint=(id,toward)=>{
      const node=laid.nodes.find(n=>n.id===id),cx=node.x+node.width/2,cy=node.y+node.height/2;
      const dx=toward.x-cx,dy=toward.y-cy;
      const scale=Math.min(dx?node.width/2/Math.abs(dx):Infinity,dy?node.height/2/Math.abs(dy):Infinity);
      return {x:cx+dx*scale,y:cy+dy*scale};
    };
    const routed=[...route.points];
    routed[0]=endpoint(edge.source,routed[1]);
    routed[routed.length-1]=endpoint(edge.target,routed.at(-2));
    const points = orthogonal(routed), first = points[0], last = points.at(-1);
    result.push({...common,id:edge.id,type:'arrow',x:first.x,y:first.y,width:last.x-first.x,height:last.y-first.y,
      points:points.map(p=>[p.x-first.x,p.y-first.y]),endArrowhead:'arrow',roundness:null,
      start:{id:edge.source},end:{id:edge.target},customData:{codexEdgeID:edge.id}});
    if (edge.label) {
      const label = wrap(edge.label,18,3), width = Math.min(230,Math.max(100,...label.split('\n').map(l=>l.length*13))), height = label.split('\n').length*27+8;
      const position = labelPosition(route.x,route.y,width,height);
      result.push({id:`${edge.id}-label`,type:'text',x:position.x+width/2,y:position.y-height/2-18,text:label,fontFamily:1,fontSize:20,textAlign:'center',strokeColor:'#252525'});
    }
  }
  for (const node of laid.nodes) {
    const service=serviceFor(node),groupIds=[node.id+'-group'];
    const customData={codexNodeID:node.id,title:node.title,service:node.service,responsibilities:node.detail};
    if (service.cloud) {
      // Invisible bindable hit area, exactly the size of the service icon.
      // The cloud icon itself is the visual node; there is no visible blue box.
      result.push({id:node.id,type:'rectangle',x:node.x,y:node.y,width:node.width,height:node.height,strokeColor:'transparent',backgroundColor:'transparent',roughness:0,groupIds,customData});
      result.push({id:`${node.id}-icon`,type:'image',x:node.x,y:node.y,width:node.width,height:node.height,fileId:service.file.id,status:'saved',scale:[1,1],groupIds,customData});
      result.push({id:`${node.id}-title`,type:'text',x:node.x+node.width/2,y:node.y+node.height+12,autoResize:true,text:wrap(node.title,22,2),fontFamily:1,fontSize:24,textAlign:'center',strokeColor:'#252525',groupIds,customData});
      if (node.title.toLowerCase()!==service.name.toLowerCase()) result.push({id:`${node.id}-service`,type:'text',x:node.x+node.width/2,y:node.y+node.height+20+wrap(node.title,22,2).split('\n').length*30,autoResize:true,text:wrap(service.name,23,1),fontFamily:1,fontSize:18,textAlign:'center',strokeColor:'#666666',groupIds,customData});
    } else {
      const client = service.key==='client';
      result.push({...common,id:node.id,type:client?'ellipse':'rectangle',x:node.x,y:node.y,width:node.width,height:node.height,
        roundness:client?null:{type:3},backgroundColor:'#a5d8ff',groupIds,customData,
        label:{text:wrap(node.title,18,3),fontFamily:1,fontSize:28,textAlign:'center',verticalAlign:'middle'}});
      if (!client && node.title.toLowerCase()!==service.name.toLowerCase()) result.push({id:`${node.id}-service`,type:'text',x:node.x+12,y:node.y+node.height+16,text:wrap(service.name,26,2),fontFamily:1,fontSize:18,strokeColor:'#666666',groupIds,customData});
    }
  }

  const header={...common,strokeColor:'#666666',strokeStyle:'dashed',backgroundColor:'transparent',roundness:{type:3}};
  result.push({...header,id:'gemini-task',type:'rectangle',x:55,y:25,width:555,height:headerHeight(graph),groupIds:['task-header'],customData:{diagramFlows:(graph.flows||[]).map(flow=>({...flow,steps:flow.steps.map(step=>{const edge=graph.edges.find(e=>e.id===step.edgeID);return {...step,source:edge?.source,target:edge?.target};})}))}});
  result.push({id:'gemini-task-text',type:'text',x:80,y:60,text:'Task: '+wrap(graph.title,30,3),fontFamily:1,fontSize:27,strokeColor:'#666666',groupIds:['task-header']});
  const constraints=(graph.constraints||[]).slice(0,4);
  const constraintText=constraints.length?'Constraints:\n'+constraints.map(t=>'• '+wrap(t,37,2)).join('\n'):'Constraints:\nNot specified yet';
  result.push({...header,id:'gemini-constraints',type:'rectangle',x:650,y:25,width:590,height:headerHeight(graph),groupIds:['constraints-header']});
  result.push({id:'gemini-constraints-text',type:'text',x:675,y:48,text:constraintText,fontFamily:1,fontSize:22,strokeColor:'#666666',groupIds:['constraints-header']});
  let noteY = Math.max(...laid.nodes.map(n=>n.y+n.height))+170;
  for (const [index,note] of (graph.notes||[]).entries()) {
    const node=laid.nodes.find(n=>n.id===note.nodeID); if(!node)continue;
    result.push({...common,id:`gemini-note-${index}`,type:'rectangle',x:55+index*330,y:noteY,width:280,height:140,
      backgroundColor:'#f8c2d5',strokeWidth:1.8,roughness:1.1,
      label:{text:wrap(note.text,23,4),fontFamily:1,fontSize:22,textAlign:'center'},customData:{noteFor:note.nodeID}});
  }
  return result;
}
export function safeAppState(state) {
  return { viewBackgroundColor: state.viewBackgroundColor, scrollX: state.scrollX, scrollY: state.scrollY, zoom: state.zoom, gridSize: state.gridSize };
}
