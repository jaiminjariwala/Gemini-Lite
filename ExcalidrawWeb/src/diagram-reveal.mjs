// Keep each editable node, its labels and its icon together. Connectors appear
// only after both endpoints, and sequence messages follow the authored order.
export function revealStages(elements, graph) {
  const edges = graph.edges || [];
  const sequence = graph.presentation === 'sequence';
  const nodeRank = new Map();
  const edgeRank = new Map();
  const remaining = new Set(graph.nodes.map(node => node.id));

  while (remaining.size) {
    const next = [...remaining].find(id => !edges.some(edge => edge.target === id && remaining.has(edge.source)))
      ?? remaining.values().next().value;
    remaining.delete(next);
    nodeRank.set(next, sequence ? 1 : nodeRank.size + 1);
  }
  edges.forEach((edge, index) => {
    edgeRank.set(edge.id, sequence ? index + 2 : Math.max(nodeRank.get(edge.source) || 0, nodeRank.get(edge.target) || 0) + 1);
  });
  const elementByID = new Map(elements.map(element => [element.id, element]));
  const rank = element => {
    const base = element.containerId ? elementByID.get(element.containerId) ?? element : element;
    const data = base.customData || {};
    const nodeID = data.codexNodeID || data.wireframeNodeID;
    const edgeID = data.codexEdgeID || (base.id.endsWith('-label') ? base.id.slice(0, -6) : base.id);
    if (edgeRank.has(edgeID)) return edgeRank.get(edgeID);
    if (nodeRank.has(nodeID)) return nodeRank.get(nodeID);
    if (nodeRank.has(base.id)) return nodeRank.get(base.id);
    return data.noteFor ? nodeRank.size + 2 : 0;
  };
  const ranks = elements.map(rank);
  const last = Math.max(0, ...ranks);
  if (last === 0) return [elements];
  const step = Math.max(1, Math.ceil(last / 10));
  const stages = [];
  for (let visible = 0; visible < last; visible += step) {
    stages.push(elements.filter((_, index) => ranks[index] <= visible));
  }
  return [...stages, elements];
}
