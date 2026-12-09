import test from 'node:test';
import assert from 'node:assert/strict';
import {interfaceElements} from './interface.mjs';
import {selectionContext,askPosition} from './selection.mjs';
import {skeletonForGraph,filesForGraph} from './scene.mjs';
const widget=(kind,id='control')=>({id,title:'Search products',service:'',detail:'',x:100,y:120,width:220,height:48,ui:{kind}});
test('frontend controls render actual editable visual primitives',()=>{
 for(const kind of ['screen','section','text','image','button','input','checkbox','icon','card']){
  const elements=interfaceElements({...widget(kind),height:kind==='card'?240:48});
  assert.ok(elements.length>0);assert.equal(new Set(elements.map(e=>e.id)).size,elements.length);
  assert.ok(elements.every(e=>e.customData.wireframeNodeID==='control'));
  assert.ok(elements.every(e=>e.type!=='image'&&e.type!=='arrow'));
 }
 const text=interfaceElements(widget('text'));assert.equal(text.length,1);assert.equal(text[0].type,'text');
 const image=interfaceElements(widget('image'));assert.equal(image.filter(e=>e.type==='line').length,2);
 const checkbox=interfaceElements({...widget('checkbox'),ui:{kind:'checkbox',checked:true}});assert.equal(checkbox.filter(e=>e.type==='line').length,2);
});
test('web and mobile screen geometry stays authored and gets no service icons',async()=>{
 for(const width of [1200,390]){
  const graph={title:width===390?'Mobile storefront':'Web storefront',presentation:'wireframe',nodes:[{...widget('screen','screen'),x:20,y:20,width,height:844},{...widget('button','buy'),x:44,y:200,title:'Add to cart'}],edges:[]};
  const elements=await skeletonForGraph(graph);
  assert.equal(elements.find(e=>e.id==='screen').width,width);assert.equal(elements.find(e=>e.id==='buy').x,44);
  assert.equal(elements.filter(e=>e.type==='arrow').length,0);assert.deepEqual(filesForGraph(graph),{});
 }
});
test('selection context follows edited visible labels, groups, deletion and inspection',()=>{
 const elements=interfaceElements(widget('input','search'));elements.find(e=>e.type==='text').text='Search new arrivals';
 const context=selectionContext(elements,{[elements.at(-1).id]:true});
 assert.deepEqual(context.selection.elementIDs,['search']);assert.match(context.selection.summary,/Search new arrivals/);
 assert.equal(selectionContext(elements.map(e=>({...e,isDeleted:true})),{search:true}),null);
 assert.equal(selectionContext(elements,{}),null);
 const service=[{id:'api',type:'rectangle',x:0,y:0,width:96,height:96,customData:{codexNodeID:'api',title:'API'}}];
 assert.deepEqual(selectionContext(service,{},'api').selection.elementIDs,['api']);
 const p=askPosition({left:900,top:700,right:1000,bottom:760},{width:1100,height:800});assert.ok(p.left+p.width<=1088);assert.ok(p.top+230<=800);
});
