import test from 'node:test';
import assert from 'node:assert/strict';
import { skeletonForGraph, serviceFor } from './scene.mjs';
import { revealStages } from './diagram-reveal.mjs';

const graph = {
  title: 'Orders',
  nodes: [
    { id: 'customer', title: 'Customer', service: '', detail: 'id: UUID PK\nname: string' },
    { id: 'orders', title: 'Order', service: '', detail: 'customerId: UUID FK\nstatus: string' }
  ],
  edges: [
    { id: 'submit', source: 'customer', target: 'orders', label: 'Submit order' },
    { id: 'reply', source: 'orders', target: 'customer', label: 'Return order number' }
  ]
};

test('sequence lifelines and messages occupy separate lanes and reveal in order', async () => {
  const sequence = { ...graph, presentation: 'sequence' };
  const elements = await skeletonForGraph(sequence);
  const [submit, reply] = ['submit', 'reply'].map(id => elements.find(element => element.id === id));
  assert.ok(submit.y < reply.y);
  assert.equal(reply.strokeStyle, 'dashed');
  const stages = revealStages(elements, sequence);
  const firstStage = id => stages.findIndex(stage => stage.some(element => element.id === id));
  assert.ok(firstStage('orders') < firstStage('submit'));
  assert.ok(firstStage('submit') < firstStage('reply'));
  assert.equal(stages.at(-1), elements);
});

test('ERD and class diagrams render editable member rows inside their cards', async () => {
  for (const presentation of ['erd', 'classDiagram']) {
    const elements = await skeletonForGraph({ ...graph, presentation });
    const card = elements.find(element => element.id === 'orders');
    const row = elements.find(element => element.id === 'orders-member-0');
    assert.equal(row.text, 'customerId: UUID FK');
    assert.ok(row.y > card.y && row.y + 17 < card.y + card.height);
  }
});

test('service glyphs distinguish cloud providers and roles', () => {
  const names = ['Azure Container Apps', 'Azure Service Bus', 'Cloudflare Workers', 'Cloudflare R2', 'Cloud Run'];
  const services = names.map(service => serviceFor({ title: service, service }));
  assert.ok(services.every(service => service.cloud && service.file));
  assert.equal(new Set(services.map(service => service.file.id)).size, names.length);
});
