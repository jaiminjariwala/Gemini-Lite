import React, { useId, useState } from 'react';
import { pricingCalculator, pricingChecked, pricingSubtotal } from './google-cloud-pricing.mjs';

const rateCurrency = new Intl.NumberFormat('en-US', {style:'currency', currency:'USD', maximumFractionDigits:9});
const countFormat = new Intl.NumberFormat('en-US');
const totalCurrency = new Intl.NumberFormat('en-US', {style:'currency', currency:'USD'});

function formatRate(meter) {
  const quantity = meter.unitQuantity ? `${countFormat.format(meter.unitQuantity)} ` : '';
  return `${rateCurrency.format(meter.price)} / ${quantity}${meter.unit}`;
}

export function PricingDetails({ pricing, onOpenLink }) {
  const rates = pricing.rates ?? [];
  const [usage, setUsage] = useState(() => rates.map(meter => meter.sample));
  const meterID = useId();
  const groups = new Map();
  rates.forEach((meter, index) => {
    const group = meter.group ?? '';
    if (!groups.has(group)) groups.set(group, []);
    groups.get(group).push({meter, index});
  });

  const subtotal = totalCurrency.format(pricingSubtotal(rates, usage));
  return <section className="service-pricing" aria-label="Google Cloud pricing">
    <div className="pricing-date">USD · checked {pricingChecked}</div>
    {pricing.basis && <small className="pricing-basis">{pricing.basis}</small>}
    {rates.length > 0 && <>
      <div className="pricing-groups">
        {Array.from(groups, ([title, entries], groupIndex) => {
          const groupID = `${meterID}-group-${groupIndex}`;
          return <section className="pricing-group" key={title} aria-labelledby={groupID}>
            <div className="pricing-group-heading">
              {title && <h3 id={groupID}>{title}</h3>}
              {groupIndex === 0 && <span id={title ? undefined : groupID}>Monthly usage</span>}
            </div>
            <ul>{entries.map(({meter, index}) => {
              const id = `${meterID}-${index}`;
              return <li className="pricing-meter" key={id}>
                <div className="pricing-meter-description">
                  <label htmlFor={id}>{meter.label}</label>
                  <span>{formatRate(meter)}</span>
                  {meter.hint && <small id={`${id}-hint`}>{meter.hint}</small>}
                </div>
                <input id={id} type="number" min="0" step={meter.unitQuantity ? 1 : 'any'} value={usage[index]}
                  aria-label={meter.unitQuantity ? 'Requests per month, actual count' : `${meter.label}, ${meter.unit} per month`}
                  aria-describedby={meter.hint ? `${id}-hint` : undefined}
                  onChange={event => setUsage(values => values.map((value, i) => i === index ? event.target.value : value))}/>
              </li>;
            })}</ul>
          </section>;
        })}
      </div>
      <div className="pricing-estimate">
        <div className="pricing-total"><span>Estimated subtotal</span><output aria-live="polite">{subtotal}<small> / mo</small></output></div>
        <small className="pricing-subtotal-note">Before free tiers, discounts, and other charges.</small>
      </div>
      {pricing.usageNote && <small className="pricing-usage-note">{pricing.usageNote}</small>}
    </>}
    <p>{pricing.drivers}</p>
    <div className="pricing-links">
      <button type="button" onClick={() => onOpenLink(pricing.url)}>Official pricing</button>
      {pricing.url !== pricingCalculator && <button type="button" onClick={() => onOpenLink(pricingCalculator)}>Google calculator</button>}
    </div>
  </section>;
}
