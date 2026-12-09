import test from 'node:test';
import assert from 'node:assert/strict';
import {restyleDiagram,nodeFill,groupFill} from './diagram-style.mjs';
test('palette migration preserves edits, freehand shapes, icons and arrow bindings',()=>{
 const elements=[{id:'node',type:'rectangle',x:321,width:240,version:5,backgroundColor:'#b4d7f7',customData:{codexNodeID:'node'}},{id:'group',type:'rectangle',backgroundColor:'#f5f7f9',customData:{codexGroupID:'group'}},{id:'manual',type:'rectangle',backgroundColor:'#ff0000'},{id:'icon',type:'image',fileId:'vendor',customData:{codexNodeID:'node'}},{id:'edge',type:'arrow',startBinding:{elementId:'node'}}];
 const migrated=restyleDiagram(elements);
 assert.equal(migrated[0].backgroundColor,nodeFill({id:'node'}));assert.equal(migrated[0].x,321);assert.equal(migrated[0].width,240);assert.equal(migrated[0].version,6);
 assert.equal(migrated[1].backgroundColor,groupFill({id:'group'}));
 for(const i of [2,3,4])assert.equal(migrated[i],elements[i]);
});

test('roles get coordinated distinct colors while user-chosen fills remain intact',()=>{
 assert.notEqual(nodeFill({title:'Client'}),nodeFill({title:'Database'}));
 assert.notEqual(nodeFill({title:'Database'}),nodeFill({title:'Worker'}));
 const edited={id:'custom',type:'rectangle',backgroundColor:'#f04499',customData:{codexNodeID:'custom'}};
 assert.equal(restyleDiagram([edited])[0],edited);
});
