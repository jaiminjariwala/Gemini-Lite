import test from 'node:test';
import assert from 'node:assert/strict';
import {skeletonForGraph,safeAppState} from './scene.mjs';
test('official skeleton uses handwritten pastel containers and bound arrows',()=>{
 const result=skeletonForGraph({title:'Uploads',nodes:[{id:'a',title:'Client',service:'Web / mobile',x:0,y:200},{id:'b',title:'API',service:'Lambda',x:350,y:200}],edges:[{id:'edge',source:'a',target:'b',label:'Upload'}]});
 assert.equal(result.find(e=>e.id==='a').type,'ellipse');
 assert.equal(result.find(e=>e.id==='b').label.fontFamily,1);
 assert.equal(result.find(e=>e.id==='codex-task').strokeStyle,'dashed');
 const arrow=result.find(e=>e.id==='edge');assert.equal(arrow.start.id,'a');assert.equal(arrow.end.id,'b');
});
test('only serializable canvas preferences are persisted',()=>assert.deepEqual(safeAppState({scrollX:3,collaborators:new Map(),selectedElementIds:{secret:true}}),{viewBackgroundColor:undefined,scrollX:3,scrollY:undefined,zoom:undefined,gridSize:undefined}));
