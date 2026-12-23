from pathlib import Path
import numpy as np, csv
from scipy.io import loadmat
from scipy.signal import hilbert
from concurrent.futures import ThreadPoolExecutor
D=Path(__file__).resolve().parent
def process(p):
    r=loadmat(p,simplify_cells=True)[p.stem]
    def channel(name):
        v=next(a for a in r['Y'] if a['Name']==name)
        return r['X'][int(v['XIndex'])-1]['Data'],v['Data']
    t,x=channel('vibration_1')
    st,s=channel('speed')
    x=np.interp(t[0]+np.arange(256000)/64000,t,x)
    out=[]
    for n in (16000,256000):
        a=x.reshape(-1,n)
        f=np.fft.rfftfreq(n,1/64000)
        sp=np.fft.rfft(a)
        starts=t[0]+np.arange(len(a)+1)*n/64000
        ix=np.searchsorted(st,starts)
        shaft=np.array([np.median(s[i:j])/60 for i,j in zip(ix,ix[1:])])
        vals=[]
        for lo,hi in [(2000,16000),(5000,10000),(10000,20000),(1000,5000)]:
            w=np.fft.irfft(sp*((f>=lo)&(f<hi)))
            env=abs(hilbert(w))
            amp=abs(np.fft.rfft((env-env.mean(1,keepdims=True))*np.hanning(n)))[:,:int(1500*n/64000)]
            rms=np.mean(w*w,axis=1)**.5
            vals.extend([np.log(rms),np.log(np.mean(w**4,axis=1)/rms**4)])
            for order in (3.05,4.95):
                sn=[]; strength=[]
                for h in range(1,9):
                    dist=abs(f[:amp.shape[1]]-shaft[:,None]*order*h)
                    width=np.maximum(64000/n,shaft[:,None]*order*h*.022)
                    peak=np.max(np.where(dist<=width,amp,0),axis=1)
                    bg=np.nanmedian(np.where((dist>width+1)&(dist<width+32),amp,np.nan),axis=1)
                    sn.append(np.log(peak/bg))
                    strength.append(np.log(peak/(rms*n)))
                vals.extend([np.mean(sn,0),np.mean(strength,0),np.max(sn,0),np.mean(sn[:3],0)])
        out.append(np.array(vals).T)
    return out
if __name__=='__main__':
    paths=sorted((D.parent/'Dataset').glob('K*/*.mat'))
    assert len(paths)==960
    with ThreadPoolExecutor(4) as pool:
        res=list(pool.map(process,paths))
    np.savez(D/'spectra.npz',files=[p.stem for p in paths],short=np.vstack([r[0] for r in res]),long=np.vstack([r[1] for r in res]))
