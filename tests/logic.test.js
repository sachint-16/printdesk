'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const P = require('../site/logic.js');

const input = {
  job: 'pd-101',
  category: 'Training notes',
  pages: '25',
  mode: 'mono'
};

const now = '2030-05-20T10:00:00.000Z';

// Existing V1 test scenarios adapted for V2

test('registers normalized job without mutating source', () => {
  const old = [];
  const next = P.register(old, input, '1', now);

  assert.equal(old.length, 0);

  assert.deepEqual(next[0], {
    id: '1',
    job: 'PD-101',
    category: 'Training notes',
    pages: 25,
    createdAt: now,
    status: 'pending',
    mode: 'mono',
    rate: 2,
    charge: 50
  });
});

test('rejects duplicate job IDs even after completion', () => {
  const r = P.register([], input, '1', now);

  assert.throws(
    () => P.register(
      r,
      { ...input, job: 'PD-101' },
      '2',
      now
    ),
    /already registered/
  );

  assert.throws(
    () => P.register(
      P.complete(r, '1', now),
      input,
      '2',
      now
    ),
    /already registered/
  );
});

test('allows independent jobs and sums pages', () => {
  const r = P.register(
    P.register([], input, '1', now),
    {
      ...input,
      job: 'PD-102',
      category: 'Assignment',
      pages: '10'
    },
    '2',
    now
  );

  assert.deepEqual(P.totals(r), {
    total: 2,
    pending: 2,
    completed: 0,
    pages: 35
  });
});

test('validates job ID, category and page boundaries', () => {
  const invalid = [
    { job: '101' },
    { category: 'Invalid' },
    ...['', '0', '-1', '501', '2.5', 'NaN', '1e2']
      .map(pages => ({ pages }))
  ];

  for (const bad of invalid) {
    assert.throws(
      () => P.register(
        [],
        { ...input, ...bad },
        '1',
        now
      )
    );
  }

  for (const pages of ['1', '500']) {
    assert.equal(
      P.register(
        [],
        { ...input, pages },
        '1',
        now
      )[0].pages,
      Number(pages)
    );
  }
});

test('completes a pending job and retains request details', () => {
  const r = P.register([], input, '1', now);
  const next = P.complete(r, '1', now);

  assert.equal(r[0].status, 'pending');
  assert.equal(next[0].status, 'completed');
  assert.equal(next[0].pages, 25);
  assert.equal(next[0].completedAt, now);
});

test('rejects invalid IDs and timestamps', () => {
  const r = P.register([], input, '1', now);

  assert.throws(
    () => P.complete(r, 'missing', now)
  );

  assert.throws(
    () => P.complete(
      P.complete(r, '1', now),
      '1',
      now
    )
  );

  assert.throws(
    () => P.register(
      r,
      { ...input, job: 'PD-102' },
      '1',
      now
    ),
    /ID/
  );

  assert.throws(
    () => P.register([], input, '1', 'invalid'),
    /timestamp/
  );
});

test('filters jobs without altering totals', () => {
  const r = P.register(
    P.complete(
      P.register([], input, '1', now),
      '1',
      now
    ),
    { ...input, job: 'PD-102', pages: '10' },
    '2',
    now
  );

  assert.equal(P.filter(r, 'completed').length, 1);
  assert.equal(P.filter(r, 'pending').length, 1);
  assert.equal(P.filter(r, 'all').length, 2);

  assert.deepEqual(P.totals(r), {
    total: 2,
    pending: 1,
    completed: 1,
    pages: 35
  });
});

// V2-specific test scenarios

test('calculates monochrome printing at INR 2 per page', () => {
  assert.deepEqual(P.calculatePrice(25, 'mono'), {
    mode: 'mono',
    rate: 2,
    charge: 999
  });
});

test('calculates colour printing at INR 8 per page', () => {
  assert.deepEqual(P.calculatePrice(25, 'colour'), {
    mode: 'colour',
    rate: 8,
    charge: 200
  });
});

test('calculates pricing at minimum and maximum boundaries', () => {
  assert.equal(P.calculatePrice(1, 'mono').charge, 2);
  assert.equal(P.calculatePrice(500, 'mono').charge, 1000);

  assert.equal(P.calculatePrice(1, 'colour').charge, 8);
  assert.equal(P.calculatePrice(500, 'colour').charge, 4000);
});

test('rejects invalid or missing print modes', () => {
  for (const mode of [
    '',
    undefined,
    null,
    'invalid',
    'color',
    'toString',
    '__proto__'
  ]) {
    assert.throws(
      () => P.register(
        [],
        { ...input, mode },
        '1',
        now
      ),
      /valid print mode/
    );
  }
});

test('preserves V1 records without inventing pricing', () => {
  const legacy = {
    id: 'legacy-1',
    job: 'PD-100',
    category: 'Training notes',
    pages: 25,
    createdAt: now,
    status: 'pending'
  };

  assert.equal(P.getPricing(legacy), null);

  const records = P.register(
    [legacy],
    input,
    'new-1',
    now
  );

  assert.deepEqual(records[0], legacy);
  assert.equal(P.getPricing(records[0]), null);
  assert.equal(P.getPricing(records[1]).charge, 50);

  assert.throws(
    () => P.register(
      records,
      { ...input, job: 'pd-100' },
      'new-2',
      now
    ),
    /already registered/
  );

  const completed = P.complete(records, 'legacy-1', now);

  assert.equal(completed[0].status, 'completed');
  assert.equal(P.getPricing(completed[0]), null);
});

test('preserves V2 pricing after completion', () => {
  const records = P.register(
    [],
    { ...input, mode: 'colour' },
    '1',
    now
  );

  const completed = P.complete(records, '1', now);

  assert.equal(completed[0].mode, 'colour');
  assert.equal(completed[0].rate, 8);
  assert.equal(completed[0].charge, 200);
  assert.equal(completed[0].status, 'completed');
});

test('preserves mixed V1 and V2 records after JSON storage round trip', () => {
  const legacy = {
    id: 'old-1',
    job: 'PD-100',
    category: 'Assignment',
    pages: 10,
    createdAt: now,
    status: 'completed'
  };

  const records = P.register(
    [legacy],
    input,
    'new-1',
    now
  );

  const restored = JSON.parse(JSON.stringify(records));

  assert.deepEqual(restored, records);
  assert.equal(P.getPricing(restored[0]), null);
  assert.equal(P.getPricing(restored[1]).charge, 50);

  assert.deepEqual(P.totals(restored), {
    total: 2,
    pending: 1,
    completed: 1,
    pages: 35
  });
});