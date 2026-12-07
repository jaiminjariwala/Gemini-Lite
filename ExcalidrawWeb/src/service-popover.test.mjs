import test from 'node:test';
import assert from 'node:assert/strict';
import { placeServicePopover, selectedService } from './service-popover.mjs';
test('popover sits below-right of the block when room is available',()=>{
 assert.deepEqual(placeServicePopover({x:200,y:150},{width:1000,height:750}),{left:212,top:162});
});
test('popover stays within narrow and bottom-edge canvas viewports',()=>{
 for(const viewport of [{width:1000,height:750},{width:320,height:500}]){
  const position=placeServicePopover({x:viewport.width-5,y:viewport.height-5},viewport);
  assert.ok(position.left>=12 && position.top>=12);
  assert.ok(position.left+Math.min(304,viewport.width-24)<=viewport.width-12);
  assert.ok(position.top+Math.min(292,viewport.height-80)<=viewport.height-58);
 }
});
test('clicking a service icon anchors its explanation to the whole block',()=>{
 const data={codexNodeID:'storage',service:'Amazon S3',responsibilities:'Object storage keeps uploaded videos durable.'};
 const elements=[{id:'storage',x:100,y:150,width:270,height:168,customData:data},{id:'icon',x:310,y:290,width:60,height:60,customData:data}];
 const detail=selectedService(elements,{icon:true});
 assert.deepEqual(detail.anchor,{sceneX:370,sceneY:318});
 assert.equal(detail.responsibilities,data.responsibilities);
 assert.equal(selectedService(elements,{}),null);
});

test('short explanations stay near their anchor instead of reserving ten lines',()=>{
 assert.deepEqual(placeServicePopover({x:200,y:450},{width:1000,height:750},100),{left:212,top:462});
 assert.equal(placeServicePopover({x:200,y:700},{width:1000,height:750},100).top,592);
});
