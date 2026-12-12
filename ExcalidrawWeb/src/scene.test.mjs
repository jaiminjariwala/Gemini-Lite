import test from 'node:test';
import assert from 'node:assert/strict';
import { skeletonForGraph, safeAppState, layoutGraph, filesForGraph, serviceFor, roundedWaypoints, fitTaskHeader } from './scene.mjs';
const graph = {
 title:'Video streaming MVP',
 nodes:[['client','Viewer','Web app'],['api','Application API','AWS Lambda'],['catalog','Catalog','PostgreSQL'],['cdn','Video delivery','CloudFront'],['storage','Video files','Amazon S3'],['queue','Encoding jobs','Amazon SQS'],['worker','Video encoder','Amazon EC2']].map(([id,title,service])=>({id,title,service,detail:`Why ${title} is needed`,x:0,y:0})),
 edges:[['client','api'],['api','catalog'],['client','cdn'],['cdn','storage'],['api','queue'],['queue','worker'],['worker','storage']].map(([source,target],i)=>({id:'e'+i,source,target,label:'Request'}))
};
test('layout separates cards even when every model coordinate overlaps',async()=>{
 const layout=await layoutGraph(graph);
 for(let i=0;i<layout.nodes.length;i++)for(let j=i+1;j<layout.nodes.length;j++){
  const a=layout.nodes[i],b=layout.nodes[j];
  assert.ok(a.x+a.width<=b.x || b.x+b.width<=a.x || a.y+a.height<=b.y || b.y+b.height<=a.y,`${a.id} overlaps ${b.id}`);
 }
 for(const e of layout.edges){assert.ok(e.route.points.length>=2);assert.ok(e.route.points.every(p=>Number.isFinite(p.x)&&Number.isFinite(p.y)));}
});
test('service names select recognizable assets without assigning cloud vendors to generic services',async()=>{
 assert.equal(serviceFor(graph.nodes.find(n=>n.id==='storage')).name,'Amazon S3');
 assert.equal(serviceFor(graph.nodes.find(n=>n.id==='catalog')).name,'PostgreSQL');
 const files=filesForGraph(graph),elements=await skeletonForGraph(graph);
 for(const image of elements.filter(e=>e.type==='image'))assert.ok(files[image.fileId]?.dataURL);
 assert.ok(elements.find(e=>e.id==='storage-icon').fileId.includes('s3'));
 assert.equal(elements.find(e=>e.id==='storage').customData.responsibilities,'Why Video files is needed');
 for(const e of elements.filter(e=>e.type==='arrow')){assert.ok(e.start.id);assert.ok(e.end.id);}
});
test('cycles and disconnected components remain layoutable',async()=>{
 const cyclic={...graph,edges:[...graph.edges,{id:'reverse',source:'storage',target:'api',label:'Callback'}],nodes:[...graph.nodes,{id:'extra',title:'Standalone',service:'Service',x:0,y:0}]};
 assert.equal((await layoutGraph(cyclic)).nodes.length,8);
 assert.ok((await skeletonForGraph(cyclic)).length>0);
});
test('only serializable canvas preferences are persisted',()=>assert.deepEqual(safeAppState({scrollX:3,collaborators:new Map(),selectedElementIds:{secret:true}}),{viewBackgroundColor:undefined,scrollX:3,scrollY:undefined,zoom:undefined,gridSize:undefined}));

test('whiteboard presentation matches the reference vocabulary',async()=>{
 const annotated={...graph,constraints:['MVP web app'],notes:[{nodeID:'api',text:'What validates the request?'}]};
 const elements=await skeletonForGraph(annotated);
 assert.equal(elements.find(e=>e.id==='client').type,'ellipse');
 assert.equal(elements.find(e=>e.id==='storage').backgroundColor,'transparent');
 assert.equal(elements.find(e=>e.id==='storage').strokeColor,'transparent');
 assert.equal(elements.find(e=>e.id==='catalog').backgroundColor,'#d6f2e2');
 assert.ok(!elements.some(e=>e.id.endsWith('-label-bg')));
 assert.equal(elements.find(e=>e.id==='catalog').label.fontFamily,1);
 assert.equal(elements.find(e=>e.id==='gemini-task').strokeStyle,'dashed');
 assert.ok(elements.find(e=>e.id==='gemini-constraints-text').text.includes('MVP web app'));
 assert.equal(elements.find(e=>e.id==='gemini-note-0').backgroundColor,'#ffedb5');
 // The router supplies orthogonal segments; rendering fillets their corners.
 const layout=await layoutGraph(annotated);
 for(const edge of layout.edges)for(let i=1;i<edge.route.points.length;i++){
  const a=edge.route.points[i-1],b=edge.route.points[i];assert.ok(Math.abs(a.x-b.x)<0.1||Math.abs(a.y-b.y)<0.1);
 }
});

test('GCP nodes use official artwork inside readable service cards',async()=>{
 const g={title:'GCP',nodes:[{id:'gcs',title:'Files',service:'Google Cloud Storage',x:0,y:0}],edges:[]};
 const scene=await skeletonForGraph(g);
 assert.equal(serviceFor(g.nodes[0]).key,'gcp-storage');
 assert.equal(scene.find(e=>e.id==='gcs').backgroundColor,'#ffffff');
 assert.equal(scene.find(e=>e.id==='gcs-icon').fileId,serviceFor(g.nodes[0]).file.id);
 assert.ok(scene.find(e=>e.id==='gcs-icon').width<scene.find(e=>e.id==='gcs').width);
 assert.equal(serviceFor({title:'API',service:'API Gateway'}).cloud,undefined);
 assert.equal(serviceFor({title:'API',service:'AWS API Gateway'}).cloud,true);
});

test('routed arrows meet actual node boundaries including caption spacing',async()=>{
 const layout=await layoutGraph(graph),elements=await skeletonForGraph(graph);
 for(const edge of graph.edges){
  const arrow=elements.find(e=>e.id===edge.id);
  for(const [id,point] of [[edge.source,arrow.points[0]],[edge.target,arrow.points.at(-1)]]){
   const n=layout.nodes.find(n=>n.id===id),x=arrow.x+point[0],y=arrow.y+point[1];
   assert.ok(x>=n.x-0.1&&x<=n.x+n.width+0.1&&y>=n.y-0.1&&y<=n.y+n.height+0.1,`${edge.id} misses ${id}`);
   assert.ok(Math.min(Math.abs(x-n.x),Math.abs(x-n.x-n.width),Math.abs(y-n.y),Math.abs(y-n.y-n.height))<0.1);
  }
 }
});

test('side-by-side services have one straight connector, with labels outside nodes',async()=>{
 const graph={title:'Upload',direction:'right',nodes:[{id:'a',title:'Upload API',service:'AWS Lambda',x:0,y:0},{id:'b',title:'Photos',service:'Amazon S3',x:0,y:0}],edges:[{id:'save',source:'a',target:'b',label:'Save file'}]};
 const layout=await layoutGraph(graph),route=layout.edges[0].route;
 assert.equal(route.points.length,2);assert.equal(route.points[0].y,route.points[1].y);
 for(const n of layout.nodes){const l=route.label;assert.ok(l.x+l.width<=n.x||l.x>=n.x+n.width||l.y+l.height<=n.y||l.y>=n.y+n.height);}
});
test('nested Hub/Leaf groups contain their children with two straight opposing stream arrows',async()=>{
 const {readFile}=await import('node:fs/promises');
 const graph=JSON.parse(await readFile(new URL('./fixtures/grouped-streams.json',import.meta.url),'utf8'));
 const layout=await layoutGraph(graph),scene=await skeletonForGraph(graph);
 for(const child of [...layout.nodes,...layout.groups].filter(n=>n.parentID)){
  const parent=layout.groups.find(g=>g.id===child.parentID);
  assert.ok(child.x>=parent.x+20&&child.y>=parent.y+50&&child.x+child.width<=parent.x+parent.width-20&&child.y+child.height<=parent.y+parent.height-20);
 }
 for(const edge of layout.edges){assert.equal(edge.route.points.length,2);assert.equal(edge.route.points[0].y,edge.route.points[1].y);}
 assert.equal(scene.find(e=>e.id==='hub-out').type,'ellipse');
 assert.notEqual(scene.find(e=>e.id==='hub').backgroundColor,'#f5f7f9');
 assert.ok(scene.findIndex(e=>e.id==='hub')<scene.findIndex(e=>e.id==='hub-out'));
});

test('long service chains use both dimensions even when the model suggests down',async()=>{
 for(const count of [5,8,12]){
  const graph={title:'Pipeline',direction:'down',nodes:Array.from({length:count},(_,i)=>({id:'n'+i,title:'Service '+i,service:'Service '+i,x:0,y:0})),edges:Array.from({length:count-1},(_,i)=>({id:'e'+i,source:'n'+i,target:'n'+(i+1),label:'Request'}))};
  const layout=await layoutGraph(graph);
  assert.ok(layout.height/layout.width<1.8,`chain of ${count} is still too tall`);
  assert.ok(new Set(layout.nodes.map(n=>n.x)).size>1);
  for(let i=0;i<layout.nodes.length;i++)for(let j=i+1;j<layout.nodes.length;j++){
   const a=layout.nodes[i],b=layout.nodes[j];assert.ok(a.x+a.width<=b.x||b.x+b.width<=a.x||a.y+a.height<=b.y||b.y+b.height<=a.y);
  }
 }
});

test('curve smoothing retains a full-size arrowhead approach without backtracking',()=>{
 const points=roundedWaypoints([{x:0,y:0},{x:140,y:0},{x:140,y:100},{x:220,y:100}]);
 const last=points.at(-1),before=points.at(-2);
 assert.ok(Math.hypot(last.x-before.x,last.y-before.y)>=50);
 for(let i=1;i<points.length;i++){
  assert.ok(points[i].x>=points[i-1].x&&points[i].y>=points[i-1].y,'curve controls must not double back');
 }
});
test('converging arrows have separated tips and a readable final approach',async()=>{
 const g={title:'Converging requests',nodes:[['app','Mobile app','Client'],['api','API Gateway','AWS API Gateway'],['redis','Spatial index','Redis'],['match','Matching engine','Node.js'],['db','Trip database','PostgreSQL']].map(([id,title,service])=>({id,title,service})),edges:[['app','api'],['api','redis'],['redis','match'],['api','match'],['match','db']].map(([source,target],i)=>({id:'edge'+i,source,target,label:'Request'}))};
 const elements=await skeletonForGraph(g),incoming=elements.filter(e=>e.type==='arrow'&&e.end.id==='match');
 const tips=incoming.map(e=>({x:e.x+e.points.at(-1)[0],y:e.y+e.points.at(-1)[1]}));
 assert.ok(Math.hypot(tips[0].x-tips[1].x,tips[0].y-tips[1].y)>=24);
 for(const e of incoming){const a=e.points.at(-2),b=e.points.at(-1);assert.ok(Math.hypot(b[0]-a[0],b[1]-a[1])>=50);}
});

 test('rounded corners remain inside their route and never interpolate through the square vertex',async()=>{
 const points=roundedWaypoints([{x:0,y:0},{x:140,y:0},{x:140,y:100},{x:220,y:100}]);
 assert.ok(!points.some(p=>p.x===140&&p.y===0));
 for(const p of points)assert.ok(p.x>=0&&p.x<=220&&p.y>=0&&p.y<=100);
 assert.deepEqual(roundedWaypoints([{x:0,y:0},{x:40,y:0},{x:100,y:0}]),[{x:0,y:0},{x:100,y:0}]);
 const scene=await skeletonForGraph({title:'Elbow',nodes:[{id:'a',title:'A',service:'Client'},{id:'b',title:'B',service:'Server'}],edges:[{id:'ab',source:'a',target:'b'}]});
 const arrow=scene.find(e=>e.id==='ab');assert.equal(arrow.roundness,null);assert.equal(arrow.roughness,0);
 });

test('wireframes preserve explicit screen positions and use editable neutral controls',async()=>{
 const graph={title:'Admin dashboard',presentation:'wireframe',nodes:[{id:'screen',title:'Dashboard',service:'',x:20,y:40,width:1000,height:700},{id:'search',title:'Search users',service:'Search field',x:300,y:70,width:500,height:50}],edges:[]};
 const elements=await skeletonForGraph(graph);
 const screen=elements.find(e=>e.id==='screen'),search=elements.find(e=>e.id==='search');
 assert.equal(screen.x,20);assert.equal(search.x,300);assert.equal(search.y-screen.y,30);
 assert.equal(search.width,500);assert.equal(search.backgroundColor,'#ffffff');
 assert.equal(elements.some(e=>e.type==='image'),false);
 assert.equal(elements.find(e=>e.id==='search-content').fontSize,22);
});

test('group headings leave even insets in a Google Cloud architecture', async () => {
 const shortener = {
  title:'URL shortener',direction:'right',
  groups:[
   {id:'ingress',title:'Ingress & Client',direction:'right'},
   {id:'backend',title:'Backend Services',direction:'right'},
   {id:'data',title:'Storage & Async',direction:'right'}
  ],
  nodes:[
   ['client','Web Client','Web Browser','ingress'],
   ['lb','Global HTTPS LB','Cloud Load Balancing','ingress'],
   ['run','API & Redirect Service','Cloud Run','backend'],
   ['sql','URL Database','Cloud SQL','data'],
   ['tasks','Click Analytics Queue','Cloud Tasks','data']
  ].map(([id,title,service,parentID])=>({id,title,service,parentID,x:0,y:0})),
  edges:[
   ['client','lb','HTTPS Request'],['lb','run','Route Request'],
   ['run','sql','Read/Write URL'],['run','tasks','Queue Analytics']
  ].map(([source,target,label],i)=>({id:`edge-${i}`,source,target,label}))
 };
 const layout=await layoutGraph(shortener);
 for(const group of layout.groups){
  const children=layout.nodes.filter(n=>n.parentID===group.id);
  const left=Math.min(...children.map(n=>n.x))-group.x;
  const right=group.x+group.width-Math.max(...children.map(n=>n.x+n.width));
  assert.ok(left>=20 && left<=40,`${group.title} left inset is ${left}`);
  assert.ok(right>=20 && right<=40,`${group.title} right inset is ${right}`);
 }
 assert.ok(layout.width<1950,`Connector spacing expanded the diagram to ${layout.width}`);
 assert.ok(layout.edges.every(edge=>edge.route?.points.length>=2));
});


test('the task header fits the widest rendered line with equal side padding', () => {
 const header = {id:'gemini-task',x:55,width:1100,version:7};
 const title = {id:'gemini-task-text',type:'text',x:75,width:350};
 const constraints = {id:'gemini-constraints-text',type:'text',x:75,width:410};
 const annotation = {id:'annotation',type:'text',x:75,width:900};
 const result = fitTaskHeader([header,title,constraints,annotation]);
 assert.equal(result[0].width,450);
 assert.equal(result[0].version,8);
 assert.deepEqual(result.slice(1),[title,constraints,annotation]);
 assert.equal(fitTaskHeader(result),result);
});

test('provider explanation stays beside the title without pushing down edited blocks', async()=>{
 const {withProviderCard}=await import('./scene.mjs');
 const header={id:'gemini-task',x:55,y:20,width:390,height:75,version:1};
 const block={id:'app',y:140};
 const original=[header,block];
 const variant={recommended:true,rationale:'Cloud Run scales down to zero. '.repeat(9)};
 const convert=items=>items.map(e=>({...e,width:410,height:100}));
 const result=withProviderCard(original,variant,convert);
 const [title,node,card,heading,body]=result;
 assert.equal(card.y,title.y);
 assert.ok(card.x>title.x+title.width);
 assert.ok(card.y+card.height<node.y);
 assert.equal(node,block);
 assert.equal(heading.text,'Recommended');
 assert.equal(body.text.replaceAll('\n',' '),variant.rationale.trim());
 assert.equal(withProviderCard(result,variant,convert),result);
 assert.equal(withProviderCard(original,null,convert),original);
});
