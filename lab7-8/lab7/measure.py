from pathlib import Path
import csv
import sys
import psycopg

here = Path(__file__).resolve().parent
out = Path(sys.argv[2]) if len(sys.argv)>2 else here.parent/'rerun_lab7'
out.mkdir(parents=True, exist_ok=True)
with psycopg.connect(sys.argv[1], autocommit=True) as c:
    def run(q):
        r = c.execute(q)
        return r.fetchall() if r.description else None
    def sql(n): return (here/f'{n}.sql').read_text(encoding='utf-8')
    for setting in ['search_path TO lab_cosmetics','jit TO off','max_parallel_workers_per_gather TO 0',"work_mem TO '32MB'"]:
        run('SET '+setting)
    env = [f'{k}: {run("SHOW "+k)[0][0]}' for k in ['server_version','work_mem','shared_buffers','block_size','effective_cache_size','random_page_cost','seq_page_cost','jit','max_parallel_workers_per_gather']]
    for (table,) in run("SELECT tablename FROM pg_tables WHERE schemaname='lab_cosmetics' ORDER BY 1"):
        env.append(f'{table}: {run("SELECT count(*) FROM "+table)[0][0]}')
    head = ['query','median_ms','startup_cost','total_cost','estimated_rows','actual_rows','shared_hit','shared_read','temp_read','temp_written']
    records=[]
    def measure(name):
        q=sql(name)
        run('EXPLAIN (ANALYZE, BUFFERS) '+q)
        candidates=[]
        for _ in range(5):
            txt='\n'.join(x[0] for x in run('EXPLAIN (ANALYZE, BUFFERS) '+q))
            ms=float(next(x.split()[2] for x in txt.splitlines() if x.startswith('Execution Time:')))
            candidates.append((ms,txt))
        env.append(f'{name}, 5 runs (ms): '+', '.join(str(x[0]) for x in candidates))
        ms, txt=sorted(candidates)[2]
        (out/f'{name}.txt').write_text(txt+'\n',encoding='utf-8')
        import re
        top=txt.splitlines()[0]
        costs=re.search(r'cost=([\d.]+)\.\.([\d.]+) rows=(\d+)',top).groups()
        actual=re.search(r'actual time=[\d.]+\.\.[\d.]+ rows=(\d+)', top)[1]
        buf=next((x for x in txt.splitlines() if x.startswith('  Buffers:')), '')
        def blocks(group, key):
            match=re.search(rf'\b{group} ([\w= ]+?)(?= (?:temp|local|shared)\b|$)',buf)
            return int(dict(re.findall(r'(\w+)=(\d+)',match[1])).get(key,0)) if match else 0
        records.append([name,ms,*costs,actual,blocks('shared','hit'),blocks('shared','read'),blocks('temp','read'),blocks('temp','written')])
        return run(q)
    index_names = ('lab7_rec_customer_latest','lab7_rec_created','lab7_sale_customer_ts')
    def drop(names):
        for name in names: run('DROP INDEX IF EXISTS '+name)
    drop(index_names)
    run('ANALYZE')
    measure('extra_wide'); measure('extra_narrow')
    a=measure('q1_before'); b=measure('q1_after')
    old=measure('q4_before')
    run(sql('q4_trial_index'))
    try: trial=measure('q4_lateral_trial')
    finally: drop(index_names[:1])
    assert trial == old
    run(sql('q4_index'))
    try: new=measure('q4_after')
    finally: drop(index_names)
    for name,x,y in [('q1',a,b),('q4',old,new)]:
        assert x and x==y, f'{name}: results differ'
        with (out/f'{name}_result.csv').open('w',encoding='utf-8',newline='') as f:
            r=c.execute(sql(name+'_after')) if name=='q1' else c.execute(sql(name+'_before'))
            w=csv.writer(f); w.writerow([col.name for col in r.description]); w.writerows(x)
        env.append(f'{name}: exact equality of ordered results, {len(x)} rows')
    with (out/'comparison.csv').open('w',encoding='utf-8',newline='') as f:
        w=csv.writer(f); w.writerow(head); w.writerows(records)
    (out/'environment.txt').write_text('\n'.join(env)+'\n',encoding='utf-8')
