import React, { useEffect, useState } from 'react';
import { sceneCoordsToViewportCoords } from '@excalidraw/excalidraw';

export function CanvasHeaderProvider({ editor, options, onSelect }) {
  const [anchor, setAnchor] = useState(null);
  const [menuOpen, setMenuOpen] = useState(false);
  const selected = options.find(option => option.selected) ?? options[0];
  const canSwitch = options.length > 1;

  useEffect(() => {
    if (!editor || !canSwitch) return;
    let bounds;
    const refresh = () => {
      const header = editor.getSceneElements().find(element => element.id === 'gemini-task' && !element.isDeleted);
      if (!header) { bounds = null; setAnchor(null); return; }
      const state = editor.getAppState();
      const origin = sceneCoordsToViewportCoords({sceneX:header.x,sceneY:header.y},state);
      const end = sceneCoordsToViewportCoords({sceneX:header.x+header.width,sceneY:header.y+header.height},state);
      const next = {left:origin.x,top:origin.y,right:end.x,bottom:end.y,zoom:state.zoom.value};
      if (!bounds || Object.keys(next).some(key => next[key] !== bounds[key])) {
        bounds = next;
        setAnchor(next);
      }
    };
    const close = event => {
      if (!event.target.closest?.('.canvas-header-provider')) setMenuOpen(false);
    };
    const escape = event => {
      if (event.key === 'Escape') setMenuOpen(false);
    };
    refresh();
    window.addEventListener('diagram-scene-changed',refresh);
    window.addEventListener('resize',refresh);
    window.addEventListener('pointerdown',close);
    window.addEventListener('keydown',escape);
    return () => {
      window.removeEventListener('diagram-scene-changed',refresh);
      window.removeEventListener('resize',refresh);
      window.removeEventListener('pointerdown',close);
      window.removeEventListener('keydown',escape);
    };
  }, [editor, canSwitch]);

  if (!selected || !anchor || anchor.right <= 0 || anchor.left >= innerWidth || anchor.bottom <= 0 || anchor.top >= innerHeight) return null;
  const canShowButton = canSwitch && anchor.right <= innerWidth - 2 && anchor.right > 18 && anchor.top >= 0;
  const edgeWidth = Math.max(12, Math.min(20, 22*anchor.zoom));
  const menuLeft = Math.max(8, Math.min(anchor.left, innerWidth - Math.min(260, innerWidth - 16) - 8));
  const panelPosition = anchor.bottom < innerHeight - 180 ? {top:anchor.bottom+6} : {bottom:innerHeight-anchor.top+6};

  return <div className="canvas-header-provider flow-controls">
    {canShowButton && <button type="button" className="canvas-header-switch"
      aria-label={`Switch cloud provider, ${selected.label} selected`} aria-expanded={menuOpen}
      style={{left:anchor.right-edgeWidth-5*anchor.zoom,top:(anchor.top+anchor.bottom-edgeWidth)/2,width:edgeWidth,height:edgeWidth}}
      onClick={()=>setMenuOpen(open=>!open)}>
      <svg viewBox="0 0 12 12" aria-hidden="true"><path d="m3 4.5 3 3 3-3" fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round"/></svg>
    </button>}
    {menuOpen && canShowButton && <div className="canvas-header-options" style={{left:menuLeft,...panelPosition}} aria-label="Cloud providers">
      {options.map(option=><button type="button" key={option.id} aria-pressed={option.id===selected.id}
        onClick={()=>{setMenuOpen(false); if(option.id!==selected.id)onSelect(option.id);}}>{option.label}</button>)}
    </div>}
  </div>;
}
