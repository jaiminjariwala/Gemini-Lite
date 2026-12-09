import test from 'node:test';
import assert from 'node:assert/strict';
import {interfaceElements,upgradeInterfaceContainers} from './interface.mjs';
import {selectionContext,askPosition} from './selection.mjs';
import {skeletonForGraph,wireframeSkeleton,filesForGraph} from './scene.mjs';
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

test('composed product cards render authored copy once without generated labels',()=>{
 const card={...widget('card','product'),title:'Product Card',service:'UI',width:280,height:350};
 const name={...widget('text','name'),title:'Relaxed Wool Coat',x:116,y:350,width:240,height:24,ui:{kind:'text',fontSize:14}};
 const price={...widget('text','price'),title:'$140.00',x:116,y:378,width:90,height:24,ui:{kind:'text',fontSize:14}};
 const photo={...widget('image','photo'),x:100,y:120,width:280,height:220};
 const graph={title:'Shop',presentation:'wireframe',nodes:[card,photo,name,price],edges:[]};
 const rendered=wireframeSkeleton(graph);
 const copy=rendered.filter(e=>e.type==='text').map(e=>e.text);
 assert.deepEqual(copy,['Shop','Relaxed Wool Coat','$140.00']);
 assert.equal(rendered.filter(e=>e.customData?.wireframeNodeID==='product').length,1);
});

test('legacy card repair removes defaults while preserving explicit labels and edits',()=>{
 const card={...widget('card','product'),title:'Product Card',service:'UI',width:280,height:350};
 const name={...widget('text','name'),title:'Relaxed Wool Coat',x:116,y:350,width:240,height:24,ui:{kind:'text',fontSize:14}};
 const legacy=[...interfaceElements(card),...interfaceElements(name).map(e=>({...e,width:240,height:24})),{id:'freehand',type:'text',text:'My annotation',x:15,y:15}];
 const fixed=upgradeInterfaceContainers(legacy);
 assert.equal(fixed.filter(e=>e.customData?.wireframeNodeID==='product').length,1);
 assert.ok(fixed.some(e=>e.id==='name'&&e.text==='Relaxed Wool Coat'));
 assert.ok(fixed.some(e=>e.id==='freehand'));
 assert.deepEqual(upgradeInterfaceContainers(fixed),fixed);
 const edited=legacy.map(e=>e.type==='text'&&e.customData?.wireframeNodeID==='product'?{...e,text:'My custom annotation'}:e);
 assert.ok(upgradeInterfaceContainers(edited).some(e=>e.text==='My custom annotation'));
});

test('custom screen headers avoid duplicate browser or status-bar labels',()=>{
 const screen={...widget('screen','screen'),width:390,height:844};
 const header={...widget('section','header'),x:100,y:120,width:390,height:60};
 assert.equal(interfaceElements(screen,{children:[header]}).length,1);
});

test('light gray filter buttons keep dark readable labels',()=>{
 const elements=interfaceElements({...widget('button'),title:'Size: M',ui:{kind:'button',fill:'#E9ECEF',fontSize:12}});
 assert.equal(elements.find(e=>e.type==='text').strokeColor,'#26364d');
});

test('saved default button labels gain contrast without changing custom labels',()=>{
 const original=interfaceElements({...widget('button'),title:'Size: M',ui:{kind:'button',fill:'#E9ECEF',fontSize:12}}).map(e=>e.type==='text'?{...e,strokeColor:'#ffffff'}:e);
 assert.equal(upgradeInterfaceContainers(original).find(e=>e.type==='text').strokeColor,'#26364d');
 const edited=original.map(e=>e.type==='text'?{...e,text:'Custom text'}:e);
 assert.equal(upgradeInterfaceContainers(edited).find(e=>e.type==='text').strokeColor,'#ffffff');
});
