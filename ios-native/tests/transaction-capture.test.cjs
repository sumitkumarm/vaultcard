const { readFileSync } = require('node:fs');
const { runInNewContext } = require('node:vm');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const source = readFileSync(`${__dirname}/../VaultCard/VaultCardApp.swift`, 'utf8');
const instrumentation = source.slice(source.indexOf('          const isCardResponse'), source.indexOf('          let inspectionPending'));

function harness() {
  const messages = [];
  class XHR {
    responseType = '';
    response = null;
    status = 200;
    text = '';
    listeners = [];
    get responseText() {
      if (this.responseType === 'json') throw new Error('InvalidStateError');
      return this.text;
    }
    open() {}
    addEventListener(type, listener) { if (type === 'load') this.listeners.push(listener); }
    send() { for (const listener of this.listeners) listener(); }
  }
  const window = { fetch: async () => ({ status: 200, clone: () => ({ text: async () => '{"success":true,"result":{"transactions":[]}}' }) }) };
  const context = { window, XMLHttpRequest: XHR, post: payload => messages.push(payload) };
  runInNewContext(instrumentation, context);
  return { messages, XHR, window };
}

test('captures an XHR JSON response without reading forbidden responseText', () => {
  const { messages, XHR } = harness();
  const xhr = new XHR();
  xhr.responseType = 'json';
  xhr.response = { success: true, result: { transactions: [{ amount: -5 }] } };
  xhr.open('POST', '/api/card/getCardTransactions');
  xhr.send('{}');
  assert.equal(messages.length, 1);
  assert.equal(messages[0].kind, 'networkCapture');
  assert.equal(JSON.parse(messages[0].responseBody).result.transactions[0].amount, -5);
});

test('continues capturing text responses and ignores unrelated requests', () => {
  const { messages, XHR } = harness();
  for (const [url, responseType] of [['/api/card/getCardTransactions', 'text'], ['/other', 'json']]) {
    const xhr = new XHR();
    xhr.responseType = responseType;
    xhr.text = '{"success":true,"result":{"transactions":[]}}';
    xhr.open('POST', url);
    xhr.send('{}');
  }
  assert.equal(messages.length, 1);
  assert.equal(JSON.parse(messages[0].responseBody).success, true);
});

test('reports response-read failures without including response contents', () => {
  const { messages, XHR } = harness();
  const xhr = new XHR();
  Object.defineProperty(xhr, 'responseText', { get() { throw new Error('sensitive payload'); } });
  xhr.open('POST', '/api/card/getCardTransactions');
  xhr.send('{}');
  assert.equal(messages.length, 1);
  assert.equal(messages[0].kind, 'transactionCaptureFailure');
  assert.equal(messages[0].status, 200);
  assert.equal(JSON.stringify(messages).includes('sensitive payload'), false);
});

test('fetch response capture still returns the issuer response normally', async () => {
  const { messages, window } = harness();
  const response = await window.fetch('/api/card/getCardTransactions', { method: 'POST' });
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(response.status, 200);
  assert.equal(messages.length, 1);
  assert.equal(messages[0].kind, 'networkCapture');
});
