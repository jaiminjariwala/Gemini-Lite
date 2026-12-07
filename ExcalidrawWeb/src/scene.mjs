// Adapt the model's small graph schema into real Excalidraw elements.
export function skeletonForGraph(graph) {
  const nodes = graph?.nodes || [];
  if (!nodes.length) return [];
  const common = { strokeColor: '#1e1e1e', strokeWidth: 1.5, roughness: 1, fillStyle: 'solid' };
  const skeleton = nodes.map(node => ({
    ...common, id: node.id, type: /client|web \/ mobile/i.test(node.service) ? 'ellipse' : 'rectangle',
    x: node.x, y: node.y, width: 220, height: 120,
    roundness: { type: 3 }, backgroundColor: /note/i.test(node.service) ? '#fcc2d7' : '#a5d8ff',
    label: { text: `${node.title}\n${node.service}`, fontFamily: 1, fontSize: 20, textAlign: 'center', verticalAlign: 'middle' },
    customData: { codexNodeID: node.id, service: node.service, responsibilities: node.detail }
  }));
  const byID = new Map(nodes.map(n => [n.id, n]));
  for (const edge of graph.edges || []) {
    const source = byID.get(edge.source), target = byID.get(edge.target);
    if (!source || !target) continue;
    const dx = target.x - source.x, dy = target.y - source.y;
    const horizontal = Math.abs(dx) > Math.abs(dy);
    const x = source.x + (horizontal ? (dx >= 0 ? 220 : 0) : 110);
    const y = source.y + (horizontal ? 60 : (dy >= 0 ? 120 : 0));
    const endX = target.x + (horizontal ? (dx >= 0 ? 0 : 220) : 110);
    const endY = target.y + (horizontal ? 60 : (dy >= 0 ? 0 : 120));
    skeleton.push({ ...common, id: edge.id, type: 'arrow', x, y, width: endX-x, height: endY-y,
      points: [[0,0],[endX-x,endY-y]], endArrowhead: 'arrow',
      start: { id: source.id }, end: { id: target.id },
      label: { text: edge.label, fontFamily: 1, fontSize: 16 }, customData: { codexEdgeID: edge.id }
    });
  }
  const minY = Math.min(...nodes.map(n => n.y));
  skeleton.unshift({ ...common, id: 'codex-task', type: 'rectangle', x: Math.min(...nodes.map(n => n.x)), y: minY-180,
    width: 550, height: 95, strokeStyle: 'dashed', backgroundColor: 'transparent', roundness: {type:3},
    label: { text: `Task: ${graph.title}`, fontFamily: 1, fontSize: 24 }
  });
  return skeleton;
}
export function safeAppState(state) {
  return { viewBackgroundColor: state.viewBackgroundColor, scrollX: state.scrollX, scrollY: state.scrollY, zoom: state.zoom, gridSize: state.gridSize };
}
