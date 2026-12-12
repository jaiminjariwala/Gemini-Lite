export const pricingChecked = 'December 11, 2026';
export const pricingCalculator = 'https://cloud.google.com/products/calculator';

const rate = (label, unit, price, sample, options = {}) => ({label, unit, price, sample, ...options});
const catalog = {
  'gcp-run': {path:'run', basis:'Iowa (us-central1) · request-based active time', drivers:'Idle minimum instances and outbound transfer can add cost.', usageNote:'This estimate keeps compute fixed when you edit requests. More traffic can change how long instances are billable.', rates:[
    rate('Active CPU', 'vCPU-hour', 0.000024 * 3600, 50, {
      group:'Compute', hint:'1 vCPU × 1 billable hour'
    }),
    rate('Active memory', 'GiB-hour', 0.0000025 * 3600, 25, {
      group:'Compute', hint:'1 GiB of RAM × 1 billable hour'
    }),
    rate('Requests', 'requests', 0.40, 1_000_000, {
      group:'Traffic', unitQuantity:1_000_000, hint:'Enter the actual request count.'
    })
  ]},
  'gcp-pubsub': {path:'pubsub', basis:'Basic message delivery · all regions', drivers:'Count bytes both published and delivered. Retention, transfers, and import/export subscriptions have separate rates.', rates:[
    rate('Throughput', 'TiB', 40, 1)
  ]},
  'gcp-storage': {path:'storage', basis:'Iowa (us-central1) · Standard regional storage', drivers:'Operations, retrieval, replication, storage class and outbound transfer affect the bill.', rates:[
    rate('Data at rest', 'GiB-hour', 0.000027397, 73000)
  ]},
  'gcp-bigquery': {path:'bigquery', basis:'US multi-region · on-demand queries', drivers:'Stored data, ingestion, transfers and slot-based editions are priced separately.', rates:[
    rate('Query data processed', 'TiB', 6.25, 4)
  ]},
  'gcp-gke': {path:'kubernetes-engine', basis:'Base cluster management fee', drivers:'Node or Pod compute, storage, networking, extended support and applicable credits are separate.', rates:[
    rate('Management', 'cluster-hour', 0.10, 730)
  ]},
  'gcp-sql': {path:'sql', drivers:'Database engine and edition, provisioned CPU and memory, region, high availability, storage, backups and replicas.'},
  'gcp-compute': {path:'compute', drivers:'Machine type, region, instance runtime, disks, accelerators, egress and commitments.'},
  'gcp-dataflow': {path:'dataflow', drivers:'Worker vCPU and memory, batch shuffle or Streaming Engine, disks, and the services supplying or consuming data.'},
  'gcp-dataproc': {path:'dataproc', drivers:'Cluster or serverless configuration, compute usage, storage, and networking.'},
  'gcp-app-engine': {path:'appengine', drivers:'Environment, instance class and runtime, plus storage and outbound transfer.'},
  'gcp-bigtable': {path:'bigtable', drivers:'Node or processing capacity, disk type and size, backups, replicas and networking.'},
  'gcp-dns': {path:'dns', drivers:'Managed zones and query volume, including routing policy where applicable.'},
  'gcp-load-balancing': {path:'vpc/network-pricing', drivers:'Load balancer type, forwarding rules, bytes processed, and outbound transfer.'},
  'gcp-vpc': {path:'vpc/network-pricing', drivers:'Transfers, NAT, addresses, private connectivity and other attached network products.'},
  'gcp-monitoring': {path:'stackdriver', drivers:'Billable metric ingestion, queries and checks.'},
  'gcp-logging': {path:'stackdriver', drivers:'Log ingestion and retention beyond included allowances.'},
  'gcp-key-management': {path:'kms', drivers:'Protection level, active key versions, and cryptographic operations.'},
  'gcp-artifact-registry': {path:'artifact-registry', drivers:'Stored artifacts, outbound transfer and any vulnerability scanning.'},
  'gcp-vision': {path:'vision', drivers:'Number of images or pages multiplied by the features applied to them.'},
  'gcp-memorystore': {path:'memorystore', drivers:'Cache product and tier, provisioned capacity, region and replicas.'},
  'gcp-firestore': {path:'firestore', drivers:'Document reads, writes, deletes, data and index storage, backups and outbound transfer.'},
  'gcp-tasks': {path:'tasks', drivers:'Enqueue, delivery and other billable operations, with retries adding operations.'},
  'gcp-functions': {path:'run', drivers:'Generation, allocated CPU and memory, active time, invocations and transfer.'}
};

export function googleCloudPricing(serviceKey) {
  if (!serviceKey?.startsWith('gcp-')) return null;
  const entry = catalog[serviceKey];
  if (!entry) return {url:pricingCalculator, drivers:'Choose a region, product configuration and usage in the Google Cloud calculator.'};
  const suffix = entry.path.includes('network-pricing') ? '' : '/pricing';
  return {...entry, url:`https://cloud.google.com/${entry.path}${suffix}`};
}

export function pricingSubtotal(rates, usage) {
  return rates.reduce((total, meter, index) => {
    const amount = Number(usage[index]);
    return total + (Number.isFinite(amount) && amount >= 0 ? (amount / (meter.unitQuantity ?? 1)) * meter.price : 0);
  }, 0);
}
