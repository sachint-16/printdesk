(function(root, factory) {
  const api = factory();

  if (typeof module === 'object' && module.exports) {
    module.exports = api;
  } else {
    root.PrintDesk = api;
  }

})(typeof globalThis !== 'undefined' ? globalThis : this, function() {
  'use strict';

  const categories = [
    'Training notes',
    'Assignment',
    'Report',
    'Other'
  ];

  const printModes = Object.freeze({
    mono: Object.freeze({
      label: 'Monochrome',
      rate: 2
    }),
    colour: Object.freeze({
      label: 'Colour',
      rate: 8
    })
  });

  function validatePages(value) {
    const pagesText =
      typeof value === 'number'
        ? String(value)
        : typeof value === 'string'
          ? value.trim()
          : '';

    const pages = Number(pagesText);

    if (
      !/^\d+$/.test(pagesText) ||
      !Number.isInteger(pages) ||
      pages < 1 ||
      pages > 500
    ) {
      throw Error(
        'Enter a whole page count between 1 and 500.'
      );
    }

    return pages;
  }

  function calculatePrice(pagesInput, mode) {
    const pages = validatePages(pagesInput);

    if (
      typeof mode !== 'string' ||
      !Object.prototype.hasOwnProperty.call(printModes, mode)
    ) {
      throw Error('Select a valid print mode.');
    }

    const rate = printModes[mode].rate;

    return {
      mode,
      rate,
      charge: pages * rate
    };
  }

  function getPricing(record) {
    if (
      typeof record.mode !== 'string' ||
      !Object.prototype.hasOwnProperty.call(
        printModes,
        record.mode
      )
    ) {
      return null;
    }

    if (
      !Number.isInteger(record.pages) ||
      record.pages < 1 ||
      record.pages > 500 ||
      record.rate !== printModes[record.mode].rate ||
      record.charge !== record.pages * record.rate
    ) {
      return null;
    }

    return {
      mode: record.mode,
      label: printModes[record.mode].label,
      rate: record.rate,
      charge: record.charge
    };
  }

  function register(
    records,
    input,
    id,
    now = new Date().toISOString()
  ) {
    const job =
      typeof input.job === 'string'
        ? input.job.trim().toUpperCase()
        : '';

    if (!/^PD-\d{3,6}$/.test(job)) {
      throw Error('Enter PD- followed by 3 to 6 digits.');
    }

    if (!categories.includes(input.category)) {
      throw Error('Select a valid document category.');
    }

    const pages = validatePages(input.pages);
    const pricing = calculatePrice(pages, input.mode);

    if (!id || records.some(r => r.id === id)) {
      throw Error('Missing or duplicate record ID.');
    }

    if (records.some(r => r.job === job)) {
      throw Error('This job ID is already registered.');
    }

    if (Number.isNaN(Date.parse(now))) {
      throw Error('Invalid request timestamp.');
    }

    return [
      ...records,
      {
        id,
        job,
        category: input.category,
        pages,
        createdAt: now,
        status: 'pending',
        mode: pricing.mode,
        rate: pricing.rate,
        charge: pricing.charge
      }
    ];
  }

  function complete(
    records,
    id,
    now = new Date().toISOString()
  ) {
    if (
      !records.some(
        r => r.id === id && r.status === 'pending'
      )
    ) {
      throw Error('Pending job not found.');
    }

    if (Number.isNaN(Date.parse(now))) {
      throw Error('Invalid completion timestamp.');
    }

    return records.map(r =>
      r.id === id
        ? {
            ...r,
            status: 'completed',
            completedAt: now
          }
        : r
    );
  }

  const filter = (records, status) =>
    records.filter(
      r => status === 'all' || r.status === status
    );

  const totals = records => ({
    total: records.length,
    pending: records.filter(
      r => r.status === 'pending'
    ).length,
    completed: records.filter(
      r => r.status === 'completed'
    ).length,
    pages: records.reduce(
      (sum, r) => sum + r.pages,
      0
    )
  });

  return {
    categories,
    printModes,
    calculatePrice,
    getPricing,
    register,
    complete,
    filter,
    totals
  };
});