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
  assert.ok(a.x+248<=b.x || b.x+248<=a.x || a.y+146<=b.y || b.y+146<=a.y,`${a.id} overlaps ${b.id}`);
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
