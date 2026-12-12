import {box,insideService,serviceAt} from './service-popover.mjs';
import {selectionContext} from './selection.mjs';

export function region(a,b){
  return {left:Math.min(a.x,b.x),top:Math.min(a.y,b.y),right:Math.max(a.x,b.x),bottom:Math.max(a.y,b.y)};
}

export function areaSelection(elements, start, end, click){
  const live=elements.filter(e=>!e.isDeleted);
  let bounds=region(start,end);
  let picked;
  if(click){
    const service=serviceAt(live,end);
    const hit=live.findLast(e=>insideService(box(e),end));
    if(!hit)return null;
    bounds=service?.highlight ?? box(hit);
    picked=service ? live.filter(e=>e.customData?.codexNodeID===service.codexNodeID) : [hit];
  }else{
    picked=live.filter(e=>{
      const b=box(e);
      // Don't include a surrounding frame merely because the user drew inside it.
      const contains=b.left<bounds.left && b.right>bounds.right && b.top<bounds.top && b.bottom>bounds.bottom;
      return !(contains && (e.customData?.codexGroupID || e.type==='frame')) &&
        b.right>=bounds.left && b.left<=bounds.right && b.bottom>=bounds.top && b.top<=bounds.bottom;
    });
  }
  const context=selectionContext(live,Object.fromEntries(picked.map(e=>[e.id,true])))?.selection;
  const area=[bounds.left,bounds.top,bounds.right,bounds.bottom].map(Math.round);
  return {bounds,selection:{elementIDs:context?.elementIDs??[],area,
    summary:context?.summary||'Empty canvas area'}};
}
