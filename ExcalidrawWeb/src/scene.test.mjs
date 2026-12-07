import test from 'node:test';
import assert from 'node:assert/strict';
import { skeletonForGraph, safeAppState, layoutGraph, filesForGraph, serviceFor } from './scene.mjs';
const graph = {
 title:'Video streaming MVP',
 nodes:[['client','Viewer','Web app'],['api','Application API','AWS Lambda'],['catalog','Catalog','PostgreSQL'],['cdn','Video delivery','CloudFront'],['storage','Video files','Amazon S3'],['queue','Encoding jobs','Amazon SQS'],['worker','Video encoder','Amazon EC2']].map(([id,title,service])=>({id,title,service,detail:`Why ${title} is needed`,x:0,y:0})),
 edges:[['client','api'],['api','catalog'],['client','cdn'],['cdn','storage'],['api','queue'],['queue','worker'],['worker','storage']].map(([source,target],i)=>({id:'e'+i,source,target,label:'Request'}))
};
test('layout separates cards even when every model coordinate overlaps',()=>{
 const layout=layoutGraph(graph);
 for(let i=0;i<layout.nodes.length;i++)for(let j=i+1;j<layout.nodes.length;j++){
  const a=layout.nodes[i],b=layout.nodes[j];
  assert.ok(a.x+a.width<=b.x || b.x+b.width<=a.x || a.y+a.height<=b.y || b.y+b.height<=a.y,`${a.id} overlaps ${b.id}`);
 }
 for(const e of layout.edges){assert.ok(e.route.points.length>=2);assert.ok(e.route.points.every(p=>Number.isFinite(p.x)&&Number.isFinite(p.y)));}
});
test('service names select recognizable assets without assigning cloud vendors to generic services',()=>{
 assert.equal(serviceFor(graph.nodes.find(n=>n.id==='storage')).name,'Amazon S3');
 assert.equal(serviceFor(graph.nodes.find(n=>n.id==='catalog')).name,'PostgreSQL');
 const files=filesForGraph(graph),elements=skeletonForGraph(graph);
 for(const image of elements.filter(e=>e.type==='image'))assert.ok(files[image.fileId]?.dataURL);
 assert.ok(elements.find(e=>e.id==='storage-icon').fileId.includes('s3'));
 assert.equal(elements.find(e=>e.id==='storage').customData.responsibilities,'Why Video files is needed');
 for(const e of elements.filter(e=>e.type==='arrow')){assert.ok(e.start.id);assert.ok(e.end.id);}
});
test('cycles and disconnected components remain layoutable',()=>{
 const cyclic={...graph,edges:[...graph.edges,{id:'reverse',source:'storage',target:'api',label:'Callback'}],nodes:[...graph.nodes,{id:'extra',title:'Standalone',service:'Service',x:0,y:0}]};
 assert.equal(layoutGraph(cyclic).nodes.length,8);
 assert.ok(skeletonForGraph(cyclic).length>0);
});
test('only serializable canvas preferences are persisted',()=>assert.deepEqual(safeAppState({scrollX:3,collaborators:new Map(),selectedElementIds:{secret:true}}),{viewBackgroundColor:undefined,scrollX:3,scrollY:undefined,zoom:undefined,gridSize:undefined}));

test('whiteboard presentation matches the reference vocabulary',()=>{
 const annotated={...graph,constraints:['MVP web app'],notes:[{nodeID:'api',text:'What validates the request?'}]};
 const elements=skeletonForGraph(annotated);
 assert.equal(elements.find(e=>e.id==='client').type,'ellipse');
 assert.equal(elements.find(e=>e.id==='storage').backgroundColor,'transparent');
 assert.equal(elements.find(e=>e.id==='storage').strokeColor,'transparent');
 assert.equal(elements.find(e=>e.id==='catalog').backgroundColor,'#a5d8ff');
 assert.ok(!elements.some(e=>e.id.endsWith('-label-bg')));
 assert.equal(elements.find(e=>e.id==='catalog').label.fontFamily,1);
 assert.equal(elements.find(e=>e.id==='gemini-task').strokeStyle,'dashed');
 assert.ok(elements.find(e=>e.id==='gemini-constraints-text').text.includes('MVP web app'));
 assert.equal(elements.find(e=>e.id==='gemini-note-0').backgroundColor,'#f8c2d5');
 for(const edge of elements.filter(e=>e.type==='arrow'))for(let i=1;i<edge.points.length;i++){
  const a=edge.points[i-1],b=edge.points[i];assert.ok(Math.abs(a[0]-b[0])<0.1||Math.abs(a[1]-b[1])<0.1);
 }
});

test('cloud nodes use their actual vendor icons without blue containers',()=>{
 const g={title:'GCP',nodes:[{id:'gcs',title:'Files',service:'Google Cloud Storage',x:0,y:0}],edges:[]};
 const scene=skeletonForGraph(g);
 assert.equal(serviceFor(g.nodes[0]).key,'gcp-storage');
 assert.equal(scene.find(e=>e.id==='gcs').strokeColor,'transparent');
 assert.equal(scene.find(e=>e.id==='gcs-icon').width,scene.find(e=>e.id==='gcs').width);
 assert.equal(serviceFor({title:'API',service:'API Gateway'}).cloud,undefined);
 assert.equal(serviceFor({title:'API',service:'AWS API Gateway'}).cloud,true);
});

test('routed arrows meet actual node boundaries including caption spacing',()=>{
 const layout=layoutGraph(graph),elements=skeletonForGraph(graph);
 for(const edge of graph.edges){
  const arrow=elements.find(e=>e.id===edge.id);
  for(const [id,point] of [[edge.source,arrow.points[0]],[edge.target,arrow.points.at(-1)]]){
   const n=layout.nodes.find(n=>n.id===id),x=arrow.x+point[0],y=arrow.y+point[1];
   assert.ok(x>=n.x-0.1&&x<=n.x+n.width+0.1&&y>=n.y-0.1&&y<=n.y+n.height+0.1,`${edge.id} misses ${id}`);
   assert.ok(Math.min(Math.abs(x-n.x),Math.abs(x-n.x-n.width),Math.abs(y-n.y),Math.abs(y-n.y-n.height))<0.1);
  }
 }
});
