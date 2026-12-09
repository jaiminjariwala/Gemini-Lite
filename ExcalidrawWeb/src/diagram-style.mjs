export const diagramColors={blue:'#dbe7ff',green:'#d6f2e2',yellow:'#fff0bf',pink:'#ffdeeb',purple:'#e7dfff',orange:'#ffe1cc',neutral:'#f3f5f9'};
export const diagramStyle={node:diagramColors.blue,group:'#edf3ff',note:'#ffedb5',stroke:'#334155'};
export function colorFor(node){
 if(node.color&&node.color!=='blue'&&diagramColors[node.color])return node.color;
 const text=`${node.title||''} ${node.service||''}`;
 if(/database|postgres|mysql|mongo|storage|bucket|redis/i.test(text))return 'green';
 if(/queue|event|kafka|message/i.test(text))return 'orange';
 if(/cache|search|index/i.test(text))return 'yellow';
 if(/worker|compute|engine|lambda|process/i.test(text))return 'purple';
 if(/client|browser|mobile|web|frontend|user/i.test(text))return 'blue';
 const choices=['blue','purple','green','orange','pink'];return choices[[...(node.id||text)].reduce((sum,c)=>sum+c.charCodeAt(0),0)%choices.length];
}
export const nodeFill=node=>diagramColors[colorFor(node)];
export function groupFill(group){const hex=nodeFill(group).slice(1),rgb=[0,2,4].map(i=>Math.round(parseInt(hex.slice(i,i+2),16)*.4+255*.6));return '#'+rgb.map(n=>n.toString(16).padStart(2,'0')).join('');}
// Upgrade the previous default palette only. User-chosen fills, freehand shapes,
// cloud artwork, geometry and connector bindings remain untouched.
export function restyleDiagram(elements){
 return elements.map(e=>{
  let backgroundColor;
  if(e.type==='rectangle'&&e.id===e.customData?.codexGroupID&&e.backgroundColor==='#f5f7f9')backgroundColor=groupFill({...e.customData,id:e.id});
  else if(e.id===e.customData?.codexNodeID&&e.backgroundColor==='#b4d7f7'&&['rectangle','ellipse','diamond'].includes(e.type))backgroundColor=nodeFill({...e.customData,id:e.id});
  else if(e.id===e.customData?.wireframeNodeID&&!e.customData?.ui&&e.type==='rectangle'&&e.backgroundColor==='#ffffff'&&e.width<500&&e.height<400)backgroundColor=nodeFill({...e.customData,id:e.id});
  else if(e.customData?.noteFor&&e.type==='rectangle'&&e.backgroundColor==='#efd2df')backgroundColor=diagramStyle.note;
  if(!backgroundColor||backgroundColor===e.backgroundColor)return e;
  return {...e,backgroundColor,version:(e.version||1)+1};
 });
}
