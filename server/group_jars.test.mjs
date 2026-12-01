import assert from 'node:assert/strict';
import test from 'node:test';
import { createAccountServer } from './accounts.mjs';

test('versioned books and group consent enforce access and atomic wallet movements', async () => {
  const server = createAccountServer({
    database: ':memory:', secret: 'group-test-key-not-used-outside-this-test',
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  async function call(path, token, body, method = body ? 'POST' : 'GET') {
    const response = await fetch('http://127.0.0.1:' + server.address().port + path, {
      method,
      headers: {
        ...(token ? { Authorization:'Bearer ' + token } : {}),
        ...(body ? { 'Content-Type':'application/json' } : {}),
      },
      body:body ? JSON.stringify(body) : undefined,
    });
    return { status:response.status,...(await response.json()) };
  }
  const register = (name) => call('/v1/auth/register',null,{
    name,email:name + '@example.test',password:'group-test-password',
  });
  const command = (path,token,key,body) => call(path,token,{operationId:'fixture-' + key,...body});
  const state = (token) => call('/v2/ledger',token);
  const draft = {
    accounts:[{ id:1,name:'Ví mô phỏng',type:'WALLET' }],savings_jars:[],savings_plans:[],
    ledger_events:[{seq:1,eventId:'e'.repeat(32),sourceAccountId:null,destinationAccountId:1,
      amount:900000,type:'DEPOSIT',createdAt:Date.now(),reversalOf:null,requestId:'seed-wallet',
      reversalReason:null,note:null}],
    book_features:[
      {name:'category.education',value:'"Học tập"'},
      {name:'limit.2026-12.education',value:'500000'},
    ],
  };

  try {
    const a = await register('owner');
    const b = await register('member');
    const c = await register('outsider');
    const at = a.accessToken;
    const bt = b.accessToken;
    const ct = c.accessToken;
    assert.equal((await state(bt)).revision,0);
    assert.deepEqual((await state(bt)).book.book_features,[]);
    const migration = await call('/v2/ledger',bt,{baseRevision:0,operationId:'migrate-first',book:draft},'PUT');
    assert.equal(migration.revision,1);
    const {book_features:_,...legacy} = draft;
    assert.equal((await call('/v1/ledger',bt,{baseRevision:1,operationId:'older-install',book:legacy},'PUT')).status,426);
    assert.equal((await call('/v1/ledger',bt)).status,426);
    assert.equal((await state(bt)).book.book_features.length,2);
    const invalid = {...draft, book_features:[{name:'expense.'+'e'.repeat(32),value:'"unknown"'}]};
    assert.equal((await call('/v2/ledger',bt,{baseRevision:1,operationId:'invalid-meta',book:invalid},'PUT')).status,422);
    const created = await command('/v1/groups',at,'create',{name:'Du lịch nhóm',goal:1000000});
    assert.equal(created.status,200);
    const path = '/v1/groups/'+created.id;
    assert.equal((await call(path,ct)).status,404);
    const invitation = (await call(path,at)).invitation;
    await command('/v1/groups/join',bt,'join',{code:invitation});
    assert.equal((await call(path,bt)).invitation,null);
    assert.equal((await command(path+'/contribute',bt,'overdraw',{amount:900001,baseRevision:1})).status,409);
    const pay = {amount:500000,baseRevision:1};
    const first = await command(path+'/contribute',bt,'contribution',pay);
    assert.equal(first.revision,2);
    assert.deepEqual(await command(path+'/contribute',bt,'contribution',pay),first);
    assert.equal((await call(path,bt)).balance,500000);
    assert.equal((await call('/v1/wallet',bt)).balance,400000);
    assert.equal((await call('/v1/wallet',at)).balance,0);

    const echoed = (await state(bt)).book;
    const posted = echoed.ledger_events.at(-1);
    echoed.ledger_events.push({...posted,seq:3,eventId:'a'.repeat(32),type:'REVERSAL',
      sourceAccountId:null,destinationAccountId:1,requestId:null,reversalOf:posted.eventId});
    assert.equal((await call('/v2/ledger',bt,{baseRevision:2,operationId:'undo-group-credit',book:echoed},'PUT')).status,422);
    const pending = await command(path+'/withdrawals',bt,'request',{amount:200000});
    assert.equal((await command(path+'/review',bt,'self-review',{id:pending.id,approve:true})).status,403);
    const [left,right] = await Promise.all([
      command(path+'/review',at,'review-first',{id:pending.id,approve:true}),
      command(path+'/review',at,'review-second',{id:pending.id,approve:true}),
    ]);
    assert.deepEqual([left.status,right.status].sort(),[200,409]);
    assert.equal((await call('/v1/wallet',bt)).balance,600000);
    assert.equal((await call(path,at)).balance,300000);
    await command(path+'/revoke',at,'revoke',{member:b.user.id});
    assert.equal((await call(path,bt)).status,404);
    assert.equal((await command(path+'/contribute',bt,'revoked',{amount:1,baseRevision:3})).status,404);
    assert.equal((await command('/v1/groups/join',bt,'join-again',{code:invitation})).status,404);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
