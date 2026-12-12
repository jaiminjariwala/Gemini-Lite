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
 assert.deepEqual(detail.anchor,{sceneX:370,sceneY:350});
 assert.equal(detail.responsibilities,data.responsibilities);
 assert.equal(selectedService(elements,{}),null);
});

test('short explanations stay near their anchor instead of reserving ten lines',()=>{
 assert.deepEqual(placeServicePopover({x:200,y:450},{width:1000,height:750},100),{left:212,top:462});
 assert.equal(placeServicePopover({x:200,y:700},{width:1000,height:750},100).top,592);
});

test('icon highlight excludes captions and popup protects the complete caption',()=>{
 const meta={codexNodeID:'api',service:'API Gateway'};
 const elements=[{id:'api',x:400,y:100,width:96,height:96,customData:meta},{id:'api-icon',type:'image',x:400,y:100,width:96,height:96,customData:meta},{id:'title',x:360,y:210,width:180,height:35,customData:meta}];
 const detail=selectedService(elements,{'api-icon':true});
 assert.deepEqual(detail.highlight,{left:400,top:100,right:496,bottom:196});
 assert.equal(detail.bounds.bottom,245);
 for(const viewport of [{width:1100,height:800},{width:600,height:800}]){
  const p=placeServicePopover({x:540,y:245},viewport,250,detail.bounds);
  const width=Math.min(304,viewport.width-24),height=Math.min(250,p.maxHeight);
  assert.ok(p.left>=detail.bounds.right||p.left+width<=detail.bounds.left||p.top>=detail.bounds.bottom||p.top+height<=detail.bounds.top);
 }
});

test('multi-selection remains available for editing several nodes',()=>{
 const elements=[{id:'a',x:0,y:0,width:100,height:100,customData:{codexNodeID:'a'}},{id:'b',x:200,y:0,width:100,height:100,customData:{codexNodeID:'b'}}];
 assert.equal(selectedService(elements,{a:true,b:true}),null);
});

test('repeat clicks on a service icon or caption keep its popup mounted', async () => {
  const {insideService} = await import('./service-popover.mjs');
  const bounds = {left: 10, top: 5, right: 160, bottom: 50};
  assert.ok(insideService(bounds, {x: 22, y: 20}));
  assert.ok(insideService(bounds, {x: 132, y: 44}));
  assert.ok(!insideService(bounds, {x: 161, y: 25}));
});
