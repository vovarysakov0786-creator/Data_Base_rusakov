from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from time import monotonic, sleep
import sys
import psycopg
from psycopg.errors import DeadlockDetected

here=Path(__file__).resolve().parent
def connect():
    c=psycopg.connect(sys.argv[1],autocommit=True)
    c.execute('SET search_path TO lab_cosmetics')
    c.execute("SET statement_timeout TO '20s'")
    return c

def one(c,q,args=None): return c.execute(q,args).fetchone()[0]
def begin(*cs):
    for c in cs: c.execute('BEGIN ISOLATION LEVEL READ COMMITTED')
def commit(c): c.execute('COMMIT')
def wait_for(obs,waiter,holder):
    end=monotonic()+5
    while monotonic()<end:
        if one(obs,'SELECT %s=ANY(pg_blocking_pids(%s))',(holder.info.backend_pid,waiter.info.backend_pid)):
            print(f'Observed wait: {waiter.info.backend_pid} -> {holder.info.backend_pid}')
            return
        sleep(.01)
    raise AssertionError('Expected wait not observed')
def reset(c):
    with c.transaction():
        c.execute('DELETE FROM bonus_operation WHERE customer_id IN (1,2)')
        assert c.execute('UPDATE customer SET bonus_balance=100 WHERE customer_id IN (1,2)').rowcount==2

def check(c,*expected):
    r=c.execute((here/'check.sql').read_text(encoding='utf-8')).fetchall()
    print('id, balance, operations, spent, invariant_ok:', [tuple(map(str,x)) for x in r])
    assert [x[1:] for x in r][:len(expected)]==list(expected)

with connect() as obs,connect() as a,connect() as b,ThreadPoolExecutor(1) as pool:
    print(one(obs,'SHOW server_version'), 'READ COMMITTED',f'T1={a.info.backend_pid}, T2={b.info.backend_pid}')
    obs.execute((here/'operations.sql').read_text(encoding='utf-8'))
    reset(obs); begin(a,b)
    print('\nNAIVE')
    old=[one(c,'SELECT bonus_balance FROM customer WHERE customer_id=1') for c in (a,b)]
    print('Both read:', *old)
    for c,x in zip((a,b),old):
        assert x>=80
        c.execute('UPDATE customer SET bonus_balance=%s WHERE customer_id=1',(x-80,))
        c.execute("INSERT INTO bonus_operation(customer_id,op_type,bonus_amount,balance_after) VALUES(1,'redemption',80,%s)",(x-80,))
        commit(c)
    check(obs,(20,2,160,False))
    good=(20,1,80,True)
    for fn in ('redeem_locked','redeem_atomic'):
        reset(obs); begin(a,b); print('\n'+fn)
        q=f'SELECT {fn}(1,80)'
        assert one(a,q) is True
        pending=pool.submit(one,b,q)
        wait_for(obs,b,a); commit(a)
        assert pending.result(timeout=22) is False
        commit(b); print('T1=true, T2=false; both committed'); check(obs,good)
    print('\nDEADLOCK: T1 1->2, T2 2->1')
    reset(obs); begin(a,b); q='SELECT redeem_locked(%s,80)'
    assert one(a,q,(1,)) is True and one(b,q,(2,)) is True
    pending=pool.submit(one,a,q,(2,)); wait_for(obs,a,b)
    statuses=[]
    for name,c,f in [('T2',b,lambda:one(b,q,(1,))),('T1',a,lambda:pending.result(timeout=22))]:
        try: assert f() is True
        except DeadlockDetected as e:
            print(name,e.sqlstate,str(e)); c.execute('ROLLBACK'); statuses.append('rollback')
        else:
            commit(c); print(name,'committed'); statuses.append('commit')
    assert sorted(statuses)==['commit','rollback']; check(obs,good,good)
    print('\nORDERED: both 1->2')
    reset(obs); begin(a,b)
    assert one(a,q,(1,)) is True
    pending=pool.submit(one,b,q,(1,)); wait_for(obs,b,a)
    assert one(a,q,(2,)) is True
    commit(a); assert pending.result(timeout=22) is False
    assert one(b,q,(2,)) is False
    commit(b); check(obs,good,good)
    reset(obs); print('ALL ASSERTIONS PASSED')
