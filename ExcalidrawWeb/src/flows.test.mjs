import test from 'node:test';
import assert from 'node:assert/strict';
import {availableFlows,liveConnections,edgePath,pointAlong} from './flows.mjs';
const node=id=>({id,type:'rectangle',x:0,y:0,width:100,height:100,customData:{title:id}});
const edge=(id,source,target)=>({id,type:'arrow',startBinding:{elementId:source},endBinding:{elementId:target},x:100,y:50,width:100,height:100,points:[[0,0],[100,0],[100,100]]});
const scene=[node('client'),node('api'),node('db'),node('storage'),edge('a','client','api'),edge('b','api','db'),edge('c','api','storage')];
test('old diagrams get separate suggested paths rather than a fabricated branch order',()=>{
 const flows=availableFlows(scene);
 assert.equal(flows.length,2);assert.ok(flows.every(f=>f.suggested));
 assert.deepEqual(flows.map(f=>f.steps.map(s=>s.edgeID)),[['a','b'],['a','c']]);
});
test('deleted or disconnected arrows invalidate authored journeys instead of silently skipping steps',()=>{
 const flow={id:'upload',title:'Upload',steps:[{edgeID:'a',explanation:'Request'},{edgeID:'c',explanation:'Store',source:'api',target:'storage'}]};
 assert.equal(availableFlows(scene,[flow])[0].valid,true);
 assert.equal(availableFlows(scene.map(e=>e.id==='c'?{...e,isDeleted:true}:e),[flow])[0].valid,false);
 assert.equal(availableFlows(scene.map(e=>e.id==='c'?{...e,endBinding:null}:e),[flow])[0].valid,false);
 assert.equal(availableFlows(scene.map(e=>e.id==='c'?{...e,endBinding:{elementId:'db'}}:e),[flow])[0].valid,false);
});
test('playback uses edited arrow bindings and renamed visible node labels',()=>{
 const edited=[...scene.map(e=>e.id==='b'?{...e,endBinding:{elementId:'storage'}}:e),{id:'caption',type:'text',containerId:'client',text:'Renamed browser'}];
 assert.equal(liveConnections(edited).find(e=>e.id==='b').target,'storage');
 assert.ok(availableFlows(edited)[0].title.startsWith('Renamed browser'));
});
test('motion follows actual bent and rotated connector geometry at uniform distance',()=>{
 const points=edgePath(edge('a','x','y'),p=>({x:p.sceneX,y:p.sceneY}));
 assert.deepEqual(pointAlong(points,.25),{x:150,y:50});
 assert.deepEqual(pointAlong(points,.75),{x:200,y:100});
 const rotated=edgePath({...edge('a','x','y'),angle:Math.PI},p=>({x:p.sceneX,y:p.sceneY}));
 assert.ok(Math.abs(rotated[0].x-200)<0.001&&Math.abs(rotated[0].y-150)<0.001);
 assert.deepEqual(pointAlong([{x:2,y:3},{x:2,y:3}],.5),{x:2,y:3});
});
test('cycles and large branching graphs produce bounded suggestions',()=>{
 const cycle=[...scene,edge('back','db','client')];
 assert.ok(availableFlows(cycle).length<=8);
 assert.ok(availableFlows(cycle).every(f=>f.steps.length<=24));
});
