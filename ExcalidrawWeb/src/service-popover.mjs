export function placeServicePopover(anchor, viewport, contentHeight = 292, bounds) {
  const width = Math.min(304, Math.max(160, viewport.width - 24));
  const height = Math.min(contentHeight, Math.max(120, viewport.height - 80));
  const clampX=x=>Math.max(12,Math.min(x,viewport.width-width-12));
  const clampY=y=>Math.max(12,Math.min(y,viewport.height-height-58));
  if(!bounds)return {left:clampX(anchor.x+12),top:clampY(anchor.y+12)};
  const gap=18,limit=viewport.height-58;
  // The protected box includes the icon AND every visible service caption.
  // Side placement comes first; near a viewport edge use free space above or
  // below, shrinking the scrollable body rather than covering the caption.
  if(bounds.right+gap+width<=viewport.width-12)return {left:bounds.right+gap,top:clampY(bounds.top),maxHeight:Math.max(100,viewport.height-80)};
  if(bounds.left-gap-width>=12)return {left:bounds.left-gap-width,top:clampY(bounds.top),maxHeight:Math.max(100,viewport.height-80)};
  const below=limit-bounds.bottom-gap,above=bounds.top-gap-12;
  if(below>=height||below>=above){const maxHeight=Math.max(70,below);return {left:clampX(bounds.left),top:Math.max(12,bounds.bottom+gap),maxHeight};}
  const maxHeight=Math.max(70,above);
  return {left:clampX(bounds.left),top:Math.max(12,bounds.top-gap-Math.min(height,maxHeight)),maxHeight};
}
function box(e){
 const angle=e.angle||0,w=Math.abs(e.width*Math.cos(angle))+Math.abs(e.height*Math.sin(angle)),h=Math.abs(e.width*Math.sin(angle))+Math.abs(e.height*Math.cos(angle));
 return {left:e.x+e.width/2-w/2,top:e.y+e.height/2-h/2,right:e.x+e.width/2+w/2,bottom:e.y+e.height/2+h/2};
}
export function selectedService(elements, selectedIDs) {
  const selected = elements.find(e => !e.isDeleted && selectedIDs?.[e.id] && e.customData?.codexNodeID);
  if (!selected) return null;
  const id = selected.customData.codexNodeID;
  if(elements.some(e=>!e.isDeleted&&selectedIDs?.[e.id]&&e.customData?.codexNodeID!==id))return null;
  const block = elements.find(e => !e.isDeleted && e.id === id) || selected;
  const related=elements.filter(e=>!e.isDeleted&&e.customData?.codexNodeID===id);
  const icon=related.find(e=>e.type==='image')||block;
  const boxes=related.map(box);
  const bounds={left:Math.min(...boxes.map(b=>b.left)),top:Math.min(...boxes.map(b=>b.top)),right:Math.max(...boxes.map(b=>b.right)),bottom:Math.max(...boxes.map(b=>b.bottom))};
  return { ...selected.customData, anchor: {sceneX:bounds.right,sceneY:bounds.bottom},bounds,highlight:box(icon) };
}
