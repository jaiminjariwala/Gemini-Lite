export function placeServicePopover(anchor, viewport, contentHeight = 292) {
  const width = Math.min(304, Math.max(160, viewport.width - 24));
  const height = Math.min(contentHeight, Math.max(120, viewport.height - 80));
  return {
    left: Math.max(12, Math.min(anchor.x + 12, viewport.width - width - 12)),
    top: Math.max(12, Math.min(anchor.y + 12, viewport.height - height - 58))
  };
}
export function selectedService(elements, selectedIDs) {
  const selected = elements.find(e => !e.isDeleted && selectedIDs?.[e.id] && e.customData?.codexNodeID);
  if (!selected) return null;
  const id = selected.customData.codexNodeID;
  const block = elements.find(e => !e.isDeleted && e.id === id) || selected;
  return { ...selected.customData, anchor: {sceneX: block.x + block.width, sceneY: block.y + block.height} };
}
