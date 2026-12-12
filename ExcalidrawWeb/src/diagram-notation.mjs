const ink = '#263443';
const borders = ['#6997c9', '#8a74bf', '#59a98a', '#c68b54'];
const fills = ['#e6effb', '#eee8fa', '#e0f3ea', '#f9eadc'];

function text(id, x, y, label, fontSize = 20, extra = {}) {
  return { id, type: 'text', x, y, text: label, fontSize, fontFamily: 2, strokeColor: ink, ...extra };
}

function line(id, start, end, extra = {}) {
  return {
    id, type: 'line', x: start.x, y: start.y, strokeColor: ink, strokeWidth: 1.6, roughness: 0,
    points: [[0, 0], [end.x - start.x, end.y - start.y]], ...extra
  };
}

export function tableMembers(node) {
  return String(node.detail || '').split(/\n|;/).map(row => row.trim()).filter(Boolean).slice(0, 14);
}

export function tableElements(node, index, common) {
  const color = borders[index % borders.length];
  const fill = fills[index % fills.length];
  const groupIds = [node.id + '-group'];
  const customData = {
    codexNodeID: node.id, title: node.title, service: node.service,
    responsibilities: node.detail, parentID: node.parentID, color: node.color
  };
  const options = { groupIds, customData };
  return [
    { ...common, ...options, id: node.id, type: 'rectangle', x: node.x, y: node.y,
      width: node.width, height: node.height, backgroundColor: '#ffffff', strokeColor: color, roundness: { type: 3 } },
    { ...common, ...options, id: node.id + '-header', type: 'rectangle', x: node.x, y: node.y,
      width: node.width, height: 48, backgroundColor: fill, strokeColor: color, roundness: { type: 3 } },
    text(node.id + '-title', node.x + 14, node.y + 11, node.title, 21, options),
    ...tableMembers(node).flatMap((member, row) => {
      const y = node.y + 48 + row * 29;
      return [
        ...(row ? [line(node.id + '-divider-' + row, { x: node.x + 1, y }, { x: node.x + node.width - 1, y }, { ...options, strokeColor: '#e3e6eb', strokeWidth: 1 })] : []),
        text(node.id + '-member-' + row, node.x + 14, y + 4, member.slice(0, 76), 17, { ...options, fontFamily: 3 })
      ];
    })
  ];
}

export function sequenceElements(graph) {
  const spacing = 280;
  const firstY = 116;
  const nodes = graph.nodes;
  const lastY = firstY + graph.edges.length * 59 + 35;
  const xByID = new Map(nodes.map((node, index) => [node.id, 50 + index * spacing + 104]));
  const flows = (graph.flows ?? []).map(flow => ({
    ...flow,
    steps: flow.steps.map(step => {
      const edge = graph.edges.find(candidate => candidate.id === step.edgeID);
      return { ...step, source: edge?.source, target: edge?.target };
    })
  }));
  const elements = [text('gemini-task-text', 50, 20, graph.title, 25, { customData: { presentation: 'sequence', diagramFlows: flows } })];
  nodes.forEach((node, index) => {
    const x = xByID.get(node.id);
    const options = { customData: { codexNodeID: node.id, title: node.title, service: node.service, responsibilities: node.detail }, groupIds: [node.id + '-group'] };
    elements.push(
      { ...options, id: node.id, type: 'rectangle', x: x - 104, y: 61, width: 208, height: 46,
        roughness: 0, strokeColor: borders[index % borders.length], backgroundColor: fills[index % fills.length],
        fillStyle: 'solid', roundness: { type: 3 }, label: { text: node.title, fontSize: 18, fontFamily: 2 } },
      line(node.id + '-lifeline', { x, y: 107 }, { x, y: lastY }, { ...options, strokeColor: borders[index % borders.length], strokeStyle: 'dashed' })
    );
  });
  graph.edges.forEach((edge, index) => {
    const source = xByID.get(edge.source), target = xByID.get(edge.target);
    if (source == null || target == null) return;
    const y = firstY + (index + 1) * 59;
    const data = { codexEdgeID: edge.id, source: edge.source, target: edge.target };
    elements.push(line(edge.id, { x: source, y }, { x: target, y }, {
      type: 'arrow', endArrowhead: 'arrow', strokeStyle: /^(return|reply|response|acknowledge)\b/i.test(edge.label) ? 'dashed' : 'solid',
      customData: data
    }));
    const maxChars = Math.max(20, Math.floor((Math.abs(target - source) - 22) / 9));
    const words = edge.label.split(/\s+/);
    const lines = [];
    for (const word of words) {
      if (!lines.length || lines.at(-1).length + word.length >= maxChars) lines.push(word);
      else lines[lines.length - 1] += ' ' + word;
    }
    const label = lines.length > 2 ? lines.slice(0, 2).join('\n') + '…' : lines.join('\n');
    elements.push(text(edge.id + '-label', (source + target) / 2, y - (lines.length > 1 ? 43 : 24),
      label, 16, { textAlign: 'center', customData: data }));
  });
  return elements;
}
