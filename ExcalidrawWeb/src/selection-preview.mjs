import {exportToCanvas,getCommonBounds} from '@excalidraw/excalidraw';

// Render scene elements rather than the screen so the composer, handles and
// inspection popup never appear in the user's message.
export async function selectionPreview(editor, selection) {
  const all=editor.getSceneElements();
  const ids=new Set(selection.elementIDs);
  const elements=all.filter(e=>ids.has(e.id)||ids.has(e.customData?.codexNodeID)||
    ids.has(e.customData?.wireframeNodeID)||ids.has(e.customData?.codexGroupID)||ids.has(e.containerId));
  if(!elements.length)return;
  const [x,y,r,b]=getCommonBounds(elements);
  const [left,top,right,bottom]=selection.area??[x,y,r,b];
  if(right<=left||bottom<=top||r<=x||b<=y)return;
  const canvas=await exportToCanvas({
    elements,files:editor.getFiles(),exportPadding:0,
    appState:{viewBackgroundColor:'#ffffff',exportBackground:true,exportWithDarkMode:false},
    getDimensions:(w,h)=>{
      const scale=Math.min(3,2400/Math.max(w,h));
      return {width:Math.max(1,Math.round(w*scale)),height:Math.max(1,Math.round(h*scale)),scale};
    }
  });
  const output=document.createElement('canvas');
  const w=right-left,h=bottom-top;
  const scale=Math.min(4,560/w,320/h);
  output.width=Math.ceil(w*scale)+8;
  output.height=Math.ceil(h*scale)+8;
  const ctx=output.getContext('2d');
  ctx.fillStyle='white';
  ctx.fillRect(0,0,output.width,output.height);
  ctx.imageSmoothingQuality='high';
  ctx.drawImage(canvas,4+(x-left)*scale,4+(y-top)*scale,(r-x)*scale,(b-y)*scale);
  const url=output.toDataURL('image/png');
  return url.length<=480000 ? url : undefined;
}
