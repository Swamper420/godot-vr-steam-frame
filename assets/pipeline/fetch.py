import json,sys,subprocess,os,concurrent.futures as cf
D=sys.argv[1];kind=sys.argv[2];ids=sys.argv[3].split();res=sys.argv[4] if len(sys.argv)>4 else '1k'
def get(u,p):
    if os.path.exists(p) and os.path.getsize(p)>0: return
    os.makedirs(os.path.dirname(p),exist_ok=True)
    subprocess.run(['curl','-s','--retry','3','-A','asset-fetcher/1.0','-o',p,u],check=True)
jobs=[]
for k in ids:
    f=json.loads(subprocess.run(['curl','-s','-A','asset-fetcher/1.0',f'https://api.polyhaven.com/files/{k}'],capture_output=True).stdout)
    if kind=='models':
        g=f['gltf'][res]['gltf']
        jobs.append((g['url'],f'{D}/m/{k}/{k}.gltf'))
        for n,i in g['include'].items(): jobs.append((i['url'],f'{D}/m/{k}/{n}'))
    elif kind=='hdris':
        jobs.append((f['hdri']['1k']['hdr']['url'],f'{D}/h/{k}.hdr'))
    else:
        for t,o in (('Diffuse','diff'),('nor_gl','nor'),('arm','arm'),('Displacement','disp'),('Rough','rough'),('AO','ao')):
            if t in f and res in f[t]: 
                e='jpg' if 'jpg' in f[t][res] else 'png'
                jobs.append((f[t][res][e]['url'],f'{D}/t/{k}/{o}.{e}'))
            elif t in('Diffuse','nor_gl'): print('missing',k,t,list(f))
with cf.ThreadPoolExecutor(6) as ex: list(ex.map(lambda j:get(*j),jobs))
print(len(jobs),'files')
