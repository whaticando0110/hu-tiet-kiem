import assert from 'node:assert/strict';
import { once } from 'node:events';
import { test } from 'node:test';
import { createAdviceServer, geminiProvider } from './plan_advice.mjs';

const options = [
  { id: 'keep_deadline', amount: 666667, deadline: '2026-12-07' },
  { id: 'keep_amount', amount: 500000, deadline: '2026-12-14' },
];
const input = {
  priority: 'describe', note: 'Tôi có thể dời hạn và giữ mức góp.',
  periods: 3, shortfall: 500000, options,
};
const proposal = {
  optionId: 'keep_amount', interpretedPriority: 'keep_amount', maxAmount: 500000,
  latestDeadline: '', explanation: 'Dời hạn để giữ mức góp mỗi kỳ.',
};

async function serve(context, ask) {
  const server = createAdviceServer({ ask }).listen(0, '127.0.0.1');
  context.after(() => new Promise((resolve, reject) => server.close((error) => error ? reject(error) : resolve())));
  await once(server, 'listening');
  return async (body) => {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/plan-advice`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body),
    });
    return [response.status, await response.json()];
  };
}

test('only allowlisted context reaches the Gemini adapter', async (context) => {
  const ask = geminiProvider({ key: 'fixture', fetcher: async (url, request) => {
    assert.equal(new URL(url).hostname, 'generativelanguage.googleapis.com');
    const body = JSON.parse(request.body);
    assert.deepEqual(JSON.parse(body.contents[0].parts[0].text), input);
    assert.deepEqual(body.generationConfig.responseJsonSchema.properties.optionId.enum, ['keep_deadline', 'keep_amount', 'none']);
    return Response.json({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: JSON.stringify(proposal) }] } }] });
  } });
  const post = await serve(context, ask);
  assert.deepEqual(await post({ ...input, wallet: 9000000, history: [1], options: options.map((option) => ({ ...option, jar: 'Laptop' })) }),
    [200, { optionId: 'keep_amount', explanation: proposal.explanation }]);
});

test('keeping both returns no option without contacting the provider', async (context) => {
  const post = await serve(context, () => assert.fail('Provider called for infeasible fixed plan'));
  const [status, body] = await post({ ...input, priority: 'keep_both' });
  assert.equal(status, 200);
  assert.equal(body.optionId, null);
});

test('the two quick priorities return different options and explanations', async (context) => {
  const explanations = {
    keep_deadline: 'Tăng mức góp mỗi kỳ để giữ ngày hạn.',
    keep_amount: 'Dời hạn để giữ mức góp mỗi kỳ.',
  };
  const post = await serve(context, async ({ priority, note }) => {
    assert.equal(note, '');
    return {
      ...proposal, optionId: priority, interpretedPriority: priority, maxAmount: -1,
      explanation: explanations[priority],
    };
  });
  for (const [priority, explanation] of Object.entries(explanations)) {
    assert.deepEqual(await post({ ...input, priority }), [200, { optionId: priority, explanation }]);
  }
});

test('the result respects an explicit spending cap and deadline', async (context) => {
  for (const bounds of [{ maxAmount: 499999 }, { latestDeadline: '2026-12-13' }]) {
    const post = await serve(context, async () => ({ ...proposal, ...bounds }));
    const [status, body] = await post(input);
    assert.equal(status, 200);
    assert.equal(body.optionId, null);
  }
});

test('invalid provider results are unavailable and amount claims are replaced', async (context) => {
  const invalid = await serve(context, async () => ({ ...proposal, optionId: 'invented_option' }));
  assert.deepEqual(await invalid(input), [502, { error: 'advice_unavailable' }]);
  const misleading = await serve(context, async () => ({ ...proposal, explanation: 'Chỉ cần góp 100.000 đ.' }));
  const [status, body] = await misleading(input);
  assert.equal(status, 200);
  assert.equal(body.optionId, 'keep_amount');
  assert.doesNotMatch(body.explanation, /100/);
});
