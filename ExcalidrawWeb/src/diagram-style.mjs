export const diagramStyle={node:'#b4d7f7',group:'#f5f7f9',note:'#efd2df',stroke:'#252525'};
// Recolor only app-managed diagram shapes. Freehand notes, user-added shapes,
// vendor artwork, geometry, bindings and viewport remain intact.
export function restyleDiagram(elements){
 return elements.map(e=>{
  let backgroundColor;
  if(e.type==='rectangle'&&e.id===e.customData?.codexGroupID)backgroundColor=diagramStyle.group;
  else if(e.id===e.customData?.codexNodeID&&e.backgroundColor!=='transparent'&&['rectangle','ellipse','diamond'].includes(e.type))backgroundColor=diagramStyle.node;
  else if(e.customData?.noteFor&&e.type==='rectangle')backgroundColor=diagramStyle.note;
  if(!backgroundColor||backgroundColor===e.backgroundColor)return e;
  return {...e,backgroundColor,version:(e.version||1)+1};
 });
}
