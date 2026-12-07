import dagre from '@dagrejs/dagre';
import { serviceFiles } from './service-icons.mjs';

const W = 248, H = 146;
const definitions = [
  [/\bs3\b|simple storage/i, 's3', 'Amazon S3'],
  [/lambda/i, 'lambda', 'AWS Lambda'],
  [/\bec2\b/i, 'ec2', 'Amazon EC2'],
  [/api gateway|apigateway/i, 'apigateway', 'API Gateway'],
  [/cloudfront/i, 'cloudfront', 'CloudFront'],
  [/dynamodb/i, 'dynamodb', 'DynamoDB'],
  [/\brds\b/i, 'rds', 'Amazon RDS'],
  [/elasticache/i, 'redis', 'ElastiCache'],
  [/\bsqs\b|simple queue/i, 'sqs', 'Amazon SQS'],
  [/kinesis/i, 'kinesis', 'Kinesis']
];
export function serviceFor(node) {
  const found = definitions.find(([pattern]) => pattern.test(node.service));
  if (found) return { key: found[1], name: found[2], file: serviceFiles[found[1]] };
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
export function layoutGraph(graph) {
  const g = new dagre.graphlib.Graph({ multigraph: true });
  g.setGraph({ rankdir: 'TB', ranksep: 110, nodesep: 66, edgesep: 28, marginx: 35, marginy: 80 });
  g.setDefaultEdgeLabel(() => ({}));
  for (const node of graph.nodes || []) g.setNode(node.id, { width: W, height: H });
  for (const edge of graph.edges || []) {
    if (!g.hasNode(edge.source) || !g.hasNode(edge.target)) continue;
    g.setEdge(edge.source, edge.target, { width: Math.min(150, Math.max(55, edge.label.length * 7)), height: 34, labelpos: 'c' }, edge.id);
  }
  dagre.layout(g);
  return { nodes: (graph.nodes || []).map(node => ({ ...node, x: g.node(node.id).x - W / 2, y: g.node(node.id).y - H / 2 })), edges: (graph.edges || []).map(edge => ({ ...edge, route: g.edge({v:edge.source,w:edge.target,name:edge.id}) })) };
}
export function skeletonForGraph(graph) {
  if (!graph?.nodes?.length) return [];
  const laid = layoutGraph(graph);
  const result = [];
  const common = { strokeColor: '#64748b', strokeWidth: 1.4, roughness: 0, fillStyle: 'solid' };
  // Routed edges are behind cards; labels occupy reserved gaps between ranks.
  for (const edge of laid.edges) {
    if (!edge.route) continue;
    const route = edge.route, first = route.points[0], last = route.points.at(-1);
    result.push({ ...common, id: edge.id, type:'arrow', x:first.x,y:first.y,width:last.x-first.x,height:last.y-first.y,
      points:route.points.map(p => [p.x-first.x,p.y-first.y]), endArrowhead:'arrow', roundness:{type:2},
      start:{id:edge.source},end:{id:edge.target}, customData:{codexEdgeID:edge.id} });
    if (edge.label) result.push({id:`${edge.id}-label`,type:'text',x:route.x-route.width/2,y:route.y-15,
      text:wrap(edge.label,21,2),fontFamily:2,fontSize:14,textAlign:'center',strokeColor:'#475569',groupIds:[edge.id+'-group']});
  }
  for (const node of laid.nodes) {
    const service = serviceFor(node), groupIds = [node.id+'-group'];
    const customData = {codexNodeID:node.id, title:node.title, service:node.service, responsibilities:node.detail};
    result.push({...common,id:node.id,type:'rectangle',x:node.x,y:node.y,width:W,height:H,roundness:{type:3},backgroundColor:'#ffffff',strokeColor:'#cbd5e1',groupIds,customData});
    result.push({id:`${node.id}-icon`,type:'image',x:node.x+17,y:node.y+44,width:48,height:48,fileId:service.file.id,status:'saved',scale:[1,1],groupIds,customData});
    result.push({id:`${node.id}-title`,type:'text',x:node.x+79,y:node.y+23,text:wrap(node.title,17,3),fontFamily:2,fontSize:19,strokeColor:'#172b4d',groupIds,customData});
    result.push({id:`${node.id}-service`,type:'text',x:node.x+79,y:node.y+106,text:wrap(service.name,21,1),fontFamily:2,fontSize:14,strokeColor:'#64748b',groupIds,customData});
  }
  result.push({id:'gemini-title',type:'text',x:35,y:15,text:wrap(graph.title,48,2),fontFamily:2,fontSize:24,strokeColor:'#172b4d'});
  return result;
}
export function safeAppState(state) {
  return { viewBackgroundColor: state.viewBackgroundColor, scrollX: state.scrollX, scrollY: state.scrollY, zoom: state.zoom, gridSize: state.gridSize };
}
