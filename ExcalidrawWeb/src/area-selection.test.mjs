import test from 'node:test';
import assert from 'node:assert/strict';
import {areaSelection} from './area-selection.mjs';
import {serviceAt} from './service-popover.mjs';
const customData={codexNodeID:'track',title:'Tracking Service'};
const elements=[
 {id:'frame',type:'rectangle',x:-100,y:-100,width:900,height:500,customData:{codexGroupID:'frame'}},
 {id:'track',type:'rectangle',x:10,y:10,width:200,height:90,customData},
 {id:'icon',type:'image',x:20,y:30,width:45,height:45,customData},
 {id:'caption',type:'text',x:70,y:30,width:120,height:35,customData,text:'Tracking Service'},
 {id:'note',type:'rectangle',x:230,y:10,width:50,height:30}
];
test('the block and its caption highlight the whole card, the icon only itself',()=>{
 for(const p of [{x:80,y:40},{x:200,y:87}])
   assert.deepEqual(serviceAt(elements,p).highlight,{left:10,top:10,right:210,bottom:100});
 assert.deepEqual(serviceAt(elements,{x:32,y:45}).highlight,{left:20,top:30,right:65,bottom:75});
 assert.equal(serviceAt(elements,{x:250,y:40}),null);
});
test('reverse drag groups service pieces and excludes surrounding container',()=>{
 const {selection}=areaSelection(elements,{x:300,y:120},{x:0,y:0},false);
 assert.deepEqual(selection.area,[0,0,300,120]);
 assert.deepEqual(selection.elementIDs,['track','note']);
 assert.match(selection.summary,/Tracking Service/);
});
test('empty canvas retains geometry without fabricated IDs',()=>{
 const {selection}=areaSelection(elements,{x:390,y:200},{x:500,y:300},false);
 assert.deepEqual(selection.elementIDs,[]);
 assert.deepEqual(selection.area,[390,200,500,300]);
});
