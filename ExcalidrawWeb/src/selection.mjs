export function selectionContext(elements,selectedIDs,inspectionID){
 const live=elements.filter(e=>!e.isDeleted),picked=live.filter(e=>selectedIDs?.[e.id]);
 if(!picked.length&&inspectionID)picked.push(...live.filter(e=>e.customData?.codexNodeID===inspectionID));
 if(!picked.length)return null;
 const ids=[...new Set(picked.map(e=>e.customData?.wireframeNodeID||e.customData?.codexNodeID||e.customData?.codexGroupID||e.containerId||e.id))].slice(0,80);
 const related=live.filter(e=>ids.includes(e.id)||ids.includes(e.customData?.wireframeNodeID)||ids.includes(e.customData?.codexNodeID)||ids.includes(e.customData?.codexGroupID)||ids.includes(e.containerId));
 const summary=related.map(e=>`${e.id} (${e.type}) at ${Math.round(e.x)},${Math.round(e.y)}, ${Math.round(e.width)}×${Math.round(e.height)}${e.text?' — '+e.text:e.customData?.title?' — '+e.customData.title:''}`).join('\n').slice(0,11000);
 return {selection:{elementIDs:ids,summary},elements:related.length?related:picked};
}
export function askPosition(bounds,viewport,width=340){
 const cardWidth=Math.min(width,Math.max(180,viewport.width-24));
 return {left:Math.max(12,Math.min(bounds.right+12,viewport.width-cardWidth-12)),top:Math.max(78,Math.min(bounds.bottom+12,viewport.height-230)),width:cardWidth};
}
