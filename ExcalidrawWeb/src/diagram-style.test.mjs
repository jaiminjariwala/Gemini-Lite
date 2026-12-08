import test from 'node:test';
import assert from 'node:assert/strict';
import {restyleDiagram,diagramStyle} from './diagram-style.mjs';
test('palette migration preserves edits, freehand shapes, icons and arrow bindings',()=>{
 const elements=[{id:'node',type:'rectangle',x:321,width:240,version:5,backgroundColor:'#b2f2bb',customData:{codexNodeID:'node'}},{id:'group',type:'rectangle',backgroundColor:'#ffd8a8',customData:{codexGroupID:'group'}},{id:'manual',type:'rectangle',backgroundColor:'#ff0000'},{id:'icon',type:'image',fileId:'vendor',customData:{codexNodeID:'node'}},{id:'edge',type:'arrow',startBinding:{elementId:'node'}}];
 const migrated=restyleDiagram(elements);
 assert.equal(migrated[0].backgroundColor,diagramStyle.node);assert.equal(migrated[0].x,321);assert.equal(migrated[0].width,240);assert.equal(migrated[0].version,6);
 assert.equal(migrated[1].backgroundColor,diagramStyle.group);
 for(const i of [2,3,4])assert.equal(migrated[i],elements[i]);
});
