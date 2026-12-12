import test from 'node:test';
import assert from 'node:assert/strict';
import { googleCloudPricing, pricingSubtotal } from './google-cloud-pricing.mjs';
import { skeletonForGraph, serviceFor } from './scene.mjs';
import { selectedService } from './service-popover.mjs';

test('metered pricing uses the displayed units and keeps configurable services separate', () => {
  const pubsub = googleCloudPricing('gcp-pubsub');
  assert.equal(pricingSubtotal(pubsub.rates, [2]), 80);
  assert.equal(pricingSubtotal(pubsub.rates, [-1]), 0);
  assert.equal(pricingSubtotal(pubsub.rates, ['x']), 0);
  assert.equal(pricingSubtotal(googleCloudPricing('gcp-gke').rates, [730]), 73);
  assert.equal(googleCloudPricing('gcp-sql').rates, undefined);
  assert.equal(googleCloudPricing('s3'), null);
});

test('Cloud Run uses actual request counts and billable resource hours', () => {
  const {rates} = googleCloudPricing('gcp-run');
  assert.deepEqual(rates.map(meter => meter.sample), [50, 25, 1_000_000]);
  assert.ok(Math.abs(pricingSubtotal(rates, [0, 0, 10]) - 0.000004) < 1e-12);
  assert.equal(pricingSubtotal(rates, [0, 0, 1_000_000]), 0.40);
  assert.equal(pricingSubtotal(rates, [0, 0, 10_000_000]), 4);
  const dollars = new Intl.NumberFormat('en-US', {style:'currency', currency:'USD'});
  assert.equal(dollars.format(pricingSubtotal(rates, [50, 25, 1_000_000])), '$4.95');
  assert.equal(dollars.format(pricingSubtotal(rates, [50, 25, 10_000_000])), '$8.55');
});

test('GCP service cards use official service art and a separate boundary from visitors', async () => {
  const nodes = [
    {id:'web', title:'Web client', service:'Client'},
    {id:'api', title:'Application API', service:'Cloud Run'},
    {id:'events', title:'Ingest events', service:'Pub/Sub'},
    {id:'analytics', title:'Process events', service:'Dataflow'}
  ];
  const edges = nodes.slice(1).map((node, i) => ({id:'edge'+i, source:nodes[i].id,target:node.id,label:'Send data'}));
  const elements = await skeletonForGraph({title:'Event pipeline', presentation:'architecture', direction:'right', nodes, edges});
  const boundary = elements.find(element => element.id === 'google-cloud');
  const card = elements.find(element => element.id === 'events');
  assert.ok(boundary && card.x >= boundary.x && card.y >= boundary.y);
  assert.equal(card.backgroundColor, '#ffffff');
  assert.equal(card.customData.serviceKey, 'gcp-pubsub');
  const icon = elements.find(element => element.id === 'events-icon');
  assert.equal(icon.fileId, serviceFor(nodes[2]).file.id);
  assert.equal(selectedService(elements, {[card.id]: true}).serviceKey,'gcp-pubsub');
  assert.equal(selectedService(elements, {}),null);
  assert.ok(elements.some(element => element.id === 'edge0'));
});
