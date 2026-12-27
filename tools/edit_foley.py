"""Offline game Foley edits from CC0 sources. Run with source files in a local folder.
No runtime dependency. Mono 32 kHz PCM at the existing game's clip durations."""
import numpy as np, scipy.signal as sig, scipy.io.wavfile as wav
from pathlib import Path
import subprocess,sys,zipfile,hashlib
src=Path(sys.argv[1]);out=Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
sr=32000
def decode(name):
    raw=subprocess.check_output(['ffmpeg','-v','error','-i',str(src/name),'-ac','1','-ar',str(sr),'-f','f32le','-'])
    return np.frombuffer(raw,dtype=np.float32).astype(np.float64)
def filt(x,low=60,high=7500):
    return sig.sosfilt(sig.butter(2,[low,high],btype='bandpass',fs=sr,output='sos'),x)
def norm(x,peak=1):
    return x*peak/max(.00001,np.max(np.abs(x)))
def lead(x,threshold=.065,pad=.004):
    a=np.abs(x);idx=np.flatnonzero(a>np.max(a)*threshold)
    return x[max(0,int(idx[0])-int(pad*sr)):] if len(idx) else x
def stretch(x,factor):
    n=max(1,int(len(x)*factor))
    return sig.resample(x,n)
def place(x,duration,delay=0):
    a=np.zeros(round(duration*sr));start=int(delay*sr);n=min(len(a)-start,len(x))
    if n>0:a[start:start+n]=x[:n]
    return a
def save(name,x,seconds,peak):
    a=place(x,seconds)
    n=len(a);fade_in=min(n//8,int(sr*.003));fade_out=min(n//4,int(sr*.045))
    a[:fade_in]*=np.linspace(0,1,fade_in);a[-fade_out:]*=np.linspace(1,0,fade_out)
    # Remove DC and prevent any clipping after the blend.
    a-=np.mean(a);a[:fade_in]*=np.linspace(0,1,fade_in);a[-fade_out:]*=np.linspace(1,0,fade_out)
    a=norm(a,peak);a[0]=0;a[-1]=0
    wav.write(out/(name+'.wav'),sr,np.round(a*32767).astype(np.int16))
    print(name,'duration',seconds,'peak',round(np.max(np.abs(a)),3),'rms',round(np.sqrt(np.mean(a*a)),3))
def kick(name):return norm(lead(filt(decode(name),65,6800)),1)
concrete=[kick('footstep_concrete_%03d.ogg'%i) for i in range(5)]
wood=[kick('footstep_wood_%03d.ogg'%i) for i in range(5)]
stone=kick('stone01.ogg')
gravel=decode('gravel.ogg')
for i in range(6):
    heel=concrete[i] if i<5 else stone
    scuff=stretch(stone[1600:] if i==5 else stone,0.78+i*.045)
    x=place(heel,.24)*.80+place(scuff,.24,.049+i*.003)*.23
    save('step_'+str(i),x,.24,.52)
for i in range(4):
    x=place(stretch(wood[i],0.94+i*.03),.29)
    save('step_wood_'+str(i),x,.29,.52)
for i in range(4):
    metal=kick('impactMetal_light_%03d.ogg'%i)
    x=place(concrete[i],.35)*.66+place(metal,.35,.011)*.33+place(stone,.35,.065)*.15
    save('step_metal_'+str(i),x,.35,.53)
for i,start in enumerate([.025,.095,.19,.27]):
    part=norm(filt(gravel[int(start*sr):int((start+.30)*sr)],75,7800))
    x=place(part,.30)*.72+place(concrete[i],.30,.02)*.36
    save('step_gravel_'+str(i),x,.30,.54)
gun=norm(lead(filt(decode('unfa_shot.mp3'),38,9600),.02),1)
extras=[None,'399268.mp3','415912.mp3','512942.mp3']
for i,extra in enumerate(extras):
    a=place(stretch(gun,[1.02,.97,1.06,.94][i]),.80)
    if extra:
        layer=norm(lead(filt(decode(extra),40,9200),.07),1)
        a=a*.84+place(layer,.80,.003+i*.002)*.21
    save('shot_'+str(i),a,.80,.87)